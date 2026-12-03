package com.codepulse.studio

import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.system.Os
import android.system.OsConstants
import android.util.Log
import io.flutter.plugin.common.EventChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedReader
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.InputStreamReader
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.text.DecimalFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipFile
import kotlin.math.log10
import kotlin.math.pow

/**
 * Termux / Linux Bootstrap Environment Manager for CodePulse Studio.
 *
 * Mirrors AntiGem's LocalEnvironmentManager design:
 * - Supports Verified AntiGem Rootfs (GitHub & Hugging Face mirrors with SHA-256 pinning),
 *   Official Termux Base Minimum (bootstrap-$arch.zip), Direct HTTPS URL, and Local ZIP import.
 * - Enforces canonical path containment (rejects ../ and out-of-root symlinks), restores Unix modes
 *   and SYMLINKS.txt links, generates shell/DNS/apt profiles, verifies execution, and supports
 *   native shell commands inside $PREFIX/bin/bash|dash|sh.
 */
class LocalEnvironmentEngine(private val context: Context) {

    companion object {
        private const val TAG = "LocalEnvEngine"
        private const val MIN_BOOTSTRAP_SIZE_BYTES = 10L * 1024L * 1024L
        private const val STORAGE_MARGIN_BYTES = 180L * 1024L * 1024L
        private const val UNPACK_RATIO = 3.2
        private const val MAX_LOGS = 400

        const val HARDCODED_ROOTFS_TAG = "rootfs-v2"
        const val ARM64_ROOTFS_ASSET = "bootrapz_2026-11-19.zip"
        const val X86_64_ROOTFS_ASSET = "bootrapz_x86_64_2026-11-20.zip"
        const val ARM64_ROOTFS_SIZE_BYTES = 400_054_861L
        const val X86_64_ROOTFS_SIZE_BYTES = 419_473_812L
        const val ARM64_ROOTFS_SHA256 =
            "1fbf9c908375184a8c33c1ea6defbe9f74291488efee74f2760a08604a6f354b"
        const val X86_64_ROOTFS_SHA256 =
            "efa5a6a098548444e7bc33e5e78bafa4389c27e923a4b9546c7ed5f119890e3b"

        const val HUGGINGFACE_ARM64_URL =
            "https://huggingface.co/datasets/santoshkurmi/rootfs-v2/resolve/main/bootrapz_2026-11-19.zip"
        const val GITHUB_ROOTFS_PAGE =
            "https://github.com/Santoshkurmi/antigem/releases/tag/rootfs-v2"
        const val HUGGINGFACE_ROOTFS_PAGE =
            "https://huggingface.co/datasets/santoshkurmi/rootfs-v2/tree/main"

        private val ROOTFS_FILES_PREFIX = Regex("^(?:.*?/)?files/(?=(?:usr|home)(?:/|$))")
        private val TEXT_EXTS = setOf(
            "sh", "bash", "zsh", "fish", "profile", "bashrc", "conf", "cfg", "ini",
            "pc", "la", "list", "sources", "py", "pl", "pm", "rb", "lua", "cmake",
            "json", "yaml", "yml", "toml", "desktop", "service", "mk", "env"
        )
        private val SKIP_RELOCATE_EXTS = setOf(
            "so", "a", "o", "apk", "jar", "zip", "aar", "whl", "dex", "jmod",
            "png", "jpg", "jpeg", "webp", "gz", "xz", "bz2", "zst", "deb", "db"
        )
    }

    private val appContext: Context = context.applicationContext
    private val mainHandler = Handler(Looper.getMainLooper())
    private val stateLock = Any()
    private val logs = ArrayDeque<String>(MAX_LOGS + 20)
    private val cancelRequested = AtomicBoolean(false)
    private val installRunning = AtomicBoolean(false)

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    @Volatile
    private var phase: String = "idle"

    @Volatile
    private var progressFraction: Double = 0.0

    @Volatile
    private var bytesDownloaded: Long = 0L

    @Volatile
    private var totalBytes: Long = 0L

    @Volatile
    private var speedText: String = ""

    @Volatile
    private var currentItem: String = ""

    @Volatile
    private var errorMessage: String? = null

    @Volatile
    private var activeThread: Thread? = null

    fun setEventSink(sink: EventChannel.EventSink?) {
        eventSink = sink
        if (sink != null) {
            emitSnapshot()
        }
    }

    fun getPrefixDir(): File = File(appContext.filesDir, "usr")
    fun getBinDir(): File = File(getPrefixDir(), "bin")
    fun getLibDir(): File = File(getPrefixDir(), "lib")
    fun getEtcDir(): File = File(getPrefixDir(), "etc")
    fun getTmpDir(): File = File(getPrefixDir(), "tmp")
    fun getHomeDir(): File = File(appContext.filesDir, "home")
    fun getProjectsDir(): File = File(getHomeDir(), "projects")

    fun getBootstrapArch(): String {
        val abis = Build.SUPPORTED_ABIS ?: emptyArray()
        for (abi in abis) {
            when {
                abi.startsWith("arm64") || abi.equals("aarch64", ignoreCase = true) -> return "aarch64"
                abi.startsWith("armeabi") || abi.equals("arm", ignoreCase = true) -> return "arm"
                abi.contains("x86_64") -> return "x86_64"
                abi.contains("x86") || abi.equals("i686", ignoreCase = true) -> return "i686"
            }
        }
        return "aarch64"
    }

    private fun isX86_64(): Boolean = getBootstrapArch() == "x86_64"

    private fun rootfsAsset(): String = if (isX86_64()) X86_64_ROOTFS_ASSET else ARM64_ROOTFS_ASSET
    private fun rootfsSize(): Long = if (isX86_64()) X86_64_ROOTFS_SIZE_BYTES else ARM64_ROOTFS_SIZE_BYTES
    private fun rootfsSha256(): String = if (isX86_64()) X86_64_ROOTFS_SHA256 else ARM64_ROOTFS_SHA256
    private fun githubRootfsUrl(): String =
        "https://github.com/Santoshkurmi/antigem/releases/download/$HARDCODED_ROOTFS_TAG/${rootfsAsset()}"

    fun isInstalled(): Boolean {
        val bin = getBinDir()
        val home = getHomeDir()
        val hasShell = listOf("sh", "dash", "bash", "busybox").any { File(bin, it).exists() }
        return bin.exists() && bin.isDirectory && hasShell && home.exists()
    }

    fun getClaudeWrapperFile(): File = File(getBinDir(), "claude")

    fun ensureClaudeWrapper() {
        runCatching {
            val prefixDir = getPrefixDir()
            val homeDir = getHomeDir()
            val binDir = getBinDir()
            if (!binDir.exists()) return
            val loaderName = if (isX86_64()) "ld-linux-x86-64.so.2" else "ld-linux-aarch64.so.1"
            val shimExport = if (isX86_64()) "export LD_AUDIT=\"\$GLIBC_LIB/libantigem_sigsys.so\"\n" else ""
            val bashOrSh = if (File(binDir, "bash").exists()) "${binDir.absolutePath}/bash" else "${binDir.absolutePath}/sh"
            val script = """
#!$bashOrSh
# Claude Code launcher written by CodePulse
VERSIONS_DIR="${homeDir.absolutePath}/.local/share/claude/versions"
GLIBC_LIB="${prefixDir.absolutePath}/glibc/lib"
LOADER="${'$'}GLIBC_LIB/$loaderName"
TARGET=""
if [ -d "${'$'}VERSIONS_DIR" ]; then
    for v in ${'$'}(ls -1 "${'$'}VERSIONS_DIR" 2>/dev/null | grep -E '^[0-9]+\.[0-9]+\.[0-9]+${'$'}' | sort -V -r); do
        if [ -f "${'$'}VERSIONS_DIR/${'$'}v" ] && [ -s "${'$'}VERSIONS_DIR/${'$'}v" ]; then
            TARGET="${'$'}VERSIONS_DIR/${'$'}v"
            break
        fi
    done
fi
if [ -z "${'$'}TARGET" ]; then
    for f in "${prefixDir.absolutePath}/lib/node_modules/@anthropic-ai/claude-code/bin/claude.exe" "${prefixDir.absolutePath}/lib/node_modules/@anthropic-ai/claude-code/bin/claude"; do
        if [ -f "${'$'}f" ]; then
            TARGET="${'$'}f"
            break
        fi
    done
fi
if [ -z "${'$'}TARGET" ]; then
    echo "Claude Code CLI is not installed. Install it in CodePulse -> CLI Agents Manager." >&2
    exit 127
fi
if [ ! -x "${'$'}LOADER" ]; then
    echo "The glibc runtime is missing (${'$'}LOADER). Reinstall Full Linux Rootfs in CodePulse." >&2
    exit 127
fi
unset LD_PRELOAD
${shimExport}exec "${'$'}LOADER" --library-path "${'$'}GLIBC_LIB" "${'$'}TARGET" "${'$'}@"
""".trimStart()
            val wrapper = getClaudeWrapperFile()
            if (!wrapper.exists() || isSymlink(wrapper) || wrapper.readText() != script) {
                if (isSymlink(wrapper)) wrapper.delete()
                wrapper.writeText(script)
                wrapper.setExecutable(true, false)
                wrapper.setReadable(true, false)
            }
            val localBin = File(homeDir, ".local/bin").apply { mkdirs() }
            val link = File(localBin, "claude")
            val targetMatches = runCatching { Os.readlink(link.absolutePath) == wrapper.absolutePath }.getOrDefault(false)
            if (!targetMatches) {
                deleteFileOrSymlink(link)
                Os.symlink(wrapper.absolutePath, link.absolutePath)
            }
        }
    }

    private fun installedShellName(): String? {
        val bin = getBinDir()
        for (candidate in listOf("bash", "zsh", "dash", "sh", "busybox")) {
            val f = File(bin, candidate)
            if (f.exists()) return candidate
        }
        return null
    }

    private fun detectInstalledTools(): Map<String, Boolean> {
        val bin = getBinDir()
        val tools = listOf("bash", "sh", "dash", "git", "node", "python3", "apt", "dpkg", "curl", "ssh")
        return tools.associateWith { name ->
            val f = File(bin, name)
            f.exists() || isSymlink(f)
        }
    }

    fun getHardwareInfoMap(): Map<String, Any?> {
        val arch = getBootstrapArch()
        val abis = Build.SUPPORTED_ABIS?.toList() ?: emptyList()

        var vaBits: Int? = null
        try {
            val maps = File("/proc/self/maps")
            if (maps.exists() && maps.canRead()) {
                var maxAddr = 0L
                var found = false
                maps.forEachLine { line ->
                    val range = line.substringBefore(' ')
                    val endAddr = range.substringAfter('-').toLongOrNull(16)
                    if (endAddr != null) {
                        found = true
                        if (endAddr > maxAddr) maxAddr = endAddr
                    }
                }
                if (found && maxAddr > 0) {
                    vaBits = if (maxAddr > (1L shl 39)) 48 else 39
                }
            }
        } catch (_: Exception) {
            vaBits = null
        }

        var hasAtomics: Boolean? = null
        try {
            val cpuinfo = File("/proc/cpuinfo")
            if (cpuinfo.exists() && cpuinfo.canRead()) {
                val content = cpuinfo.readText()
                if (content.isNotBlank()) {
                    hasAtomics = content.contains("atomics", ignoreCase = true)
                }
            }
        } catch (_: Exception) {
            hasAtomics = null
        }

        val freeBytes = freeStorageBytes()
        val pkgName = appContext.packageName
        val relocationMode = if (pkgName.length == 10) "exact_binary_patch" else "env_and_text_relocation"

        return mapOf(
            "arch" to arch,
            "vaBits" to vaBits,
            "hasAtomics" to hasAtomics,
            "supportedAbis" to abis,
            "packageName" to pkgName,
            "relocationMode" to relocationMode,
            "freeSpaceBytes" to freeBytes,
            "freeSpaceFormatted" to formatFileSize(freeBytes),
            "huggingFaceAvailable" to !isX86_64(),
            "githubRootfsPage" to GITHUB_ROOTFS_PAGE,
            "huggingFaceRootfsPage" to HUGGINGFACE_ROOTFS_PAGE,
            "expectedRootfsAsset" to rootfsAsset(),
            "expectedRootfsSha256" to rootfsSha256(),
            "expectedRootfsSizeBytes" to rootfsSize(),
        )
    }

    fun getStatusMap(): Map<String, Any?> {
        val installed = isInstalled()
        var totalUsage = 0L
        if (installed || getPrefixDir().exists() || getHomeDir().exists()) {
            totalUsage = calculateDirectorySize(getPrefixDir()) + calculateDirectorySize(getHomeDir())
        }
        val logsCopy = synchronized(stateLock) { logs.toList() }
        return mapOf(
            "installed" to installed,
            "running" to installRunning.get(),
            "prefixPath" to getPrefixDir().absolutePath,
            "homePath" to getHomeDir().absolutePath,
            "projectsPath" to getProjectsDir().absolutePath,
            "diskUsageBytes" to totalUsage,
            "diskUsageFormatted" to formatFileSize(totalUsage),
            "installedShell" to installedShellName(),
            "availableTools" to detectInstalledTools(),
            "phase" to phase,
            "progressFraction" to progressFraction,
            "bytesDownloaded" to bytesDownloaded,
            "totalBytes" to totalBytes,
            "speedText" to speedText,
            "currentItem" to currentItem,
            "errorMessage" to errorMessage,
            "logs" to logsCopy,
            "hardware" to getHardwareInfoMap(),
        )
    }

    private fun emitSnapshot() {
        val sink = eventSink ?: return
        val snapshot = getStatusMap()
        mainHandler.post {
            try {
                sink.success(snapshot)
            } catch (_: Exception) {}
        }
    }

    private fun appendLog(message: String) {
        Log.d(TAG, message)
        val ts = SimpleDateFormat("HH:mm:ss", Locale.US).format(Date())
        synchronized(stateLock) {
            if (logs.size >= MAX_LOGS) {
                logs.removeFirst()
            }
            logs.addLast("[$ts] $message")
        }
        emitSnapshot()
    }

    fun clearLogs() {
        synchronized(stateLock) {
            logs.clear()
        }
        emitSnapshot()
    }

    fun cancelInstall() {
        if (!installRunning.get()) return
        cancelRequested.set(true)
        appendLog("Cancellation requested by user...")
        activeThread?.interrupt()
    }

    fun destroy() {
        cancelRequested.set(true)
        activeThread?.interrupt()
        eventSink = null
    }

    fun startInstall(
        sourceType: String,
        customUrl: String? = null,
        localPath: String? = null,
    ): Boolean {
        if (!installRunning.compareAndSet(false, true)) {
            appendLog("An installation is already in progress.")
            return false
        }
        cancelRequested.set(false)
        errorMessage = null
        synchronized(stateLock) { logs.clear() }
        updateState("downloading", 0.01, 0L, 0L, "Initializing...", sourceType)

        val worker = Thread {
            try {
                runInstallBlocking(sourceType, customUrl, localPath)
            } catch (e: InterruptedException) {
                failInstall("Installation cancelled.")
            } catch (e: Exception) {
                Log.e(TAG, "Install failed", e)
                failInstall(e.message ?: "Unexpected installation error")
            } finally {
                installRunning.set(false)
                activeThread = null
                emitSnapshot()
            }
        }.apply {
            name = "codepulse-env-installer"
            isDaemon = true
        }
        activeThread = worker
        worker.start()
        return true
    }

    private fun updateState(
        newPhase: String,
        fraction: Double,
        downloaded: Long,
        total: Long,
        speed: String,
        item: String,
    ) {
        phase = newPhase
        progressFraction = fraction.coerceIn(0.0, 1.0)
        bytesDownloaded = downloaded
        totalBytes = total
        speedText = speed
        currentItem = item
        emitSnapshot()
    }

    private fun failInstall(message: String) {
        errorMessage = message
        phase = if (cancelRequested.get()) "cancelled" else "error"
        appendLog("ERROR: $message")
        emitSnapshot()
    }

    private fun runInstallBlocking(sourceType: String, customUrl: String?, localPath: String?) {
        val arch = getBootstrapArch()
        val prefixDir = getPrefixDir()
        val binDir = getBinDir()
        val libDir = getLibDir()
        val etcDir = getEtcDir()
        val tmpDir = getTmpDir()
        val homeDir = getHomeDir()
        val projectsDir = getProjectsDir()

        appendLog("Starting bootstrap install (arch=$arch, source=$sourceType)")
        tmpDir.mkdirs()
        homeDir.mkdirs()
        projectsDir.mkdirs()

        val oldEnvBytes = if (prefixDir.exists()) calculateDirectorySize(prefixDir) else 0L
        val expectedArchive = when (sourceType) {
            "full_github", "full_huggingface" -> rootfsSize()
            "base_minimum" -> 35L * 1024L * 1024L
            else -> 0L
        }

        if (expectedArchive > 0L) {
            val free = freeStorageBytes()
            val neededTotal = expectedArchive + (expectedArchive * UNPACK_RATIO).toLong() + STORAGE_MARGIN_BYTES
            if (free > 0 && free + oldEnvBytes < neededTotal) {
                failInstall(
                    "Insufficient storage: need ~${formatFileSize(neededTotal)}, available ${formatFileSize(free + oldEnvBytes)}"
                )
                return
            }
        }

        val tempZipFile = File(appContext.cacheDir, "bootstrap-$arch-download.zip")
        if (tempZipFile.exists()) tempZipFile.delete()

        var verifyExpectedSha: String? = null
        var downloadSucceeded = false

        when (sourceType) {
            "full_github", "full_huggingface" -> {
                val useHf = sourceType == "full_huggingface" && !isX86_64()
                val targetUrl = if (useHf) HUGGINGFACE_ARM64_URL else githubRootfsUrl()
                val label = if (useHf) "${ARM64_ROOTFS_ASSET} · Hugging Face" else "${rootfsAsset()} · GitHub"
                verifyExpectedSha = rootfsSha256()
                appendLog("Downloading verified rootfs: $label")
                appendLog("URL: $targetUrl")

                val gotSha = downloadFileWithSha256(
                    urlStr = targetUrl,
                    dest = tempZipFile,
                    expectedBytes = rootfsSize(),
                    itemLabel = label,
                )
                if (cancelRequested.get()) {
                    tempZipFile.delete()
                    failInstall("Download cancelled by user.")
                    return
                }
                if (gotSha == null) {
                    tempZipFile.delete()
                    failInstall("Download failed from $label")
                    return
                }
                if (!gotSha.equals(verifyExpectedSha, ignoreCase = true)) {
                    tempZipFile.delete()
                    failInstall("SHA-256 verification failed! Expected $verifyExpectedSha, got $gotSha")
                    return
                }
                appendLog("SHA-256 verified OK ($gotSha)")
                downloadSucceeded = true
            }

            "base_minimum" -> {
                updateState("downloading", 0.03, 0L, 35L * 1024L * 1024L, "Resolving release...", "bootstrap-$arch.zip")
                appendLog("Querying termux/termux-packages releases for bootstrap-$arch.zip...")
                val urls = resolveBaseBootstrapUrls(arch)
                appendLog("Resolved ${urls.size} candidate mirror URLs.")
                for ((idx, url) in urls.withIndex()) {
                    if (cancelRequested.get()) break
                    appendLog("Trying mirror [${idx + 1}/${urls.size}]: $url")
                    val gotSha = downloadFileWithSha256(
                        urlStr = url,
                        dest = tempZipFile,
                        expectedBytes = 35L * 1024L * 1024L,
                        itemLabel = "bootstrap-$arch.zip (mirror ${idx + 1})",
                    )
                    if (gotSha != null && tempZipFile.length() >= MIN_BOOTSTRAP_SIZE_BYTES && validateZip(tempZipFile)) {
                        appendLog("Downloaded Termux bootstrap (${formatFileSize(tempZipFile.length())})")
                        downloadSucceeded = true
                        break
                    }
                    tempZipFile.delete()
                }
                if (!downloadSucceeded && !cancelRequested.get()) {
                    failInstall("Could not download Termux bootstrap-$arch.zip from any mirror.")
                    return
                }
            }

            "direct_url" -> {
                val trimmed = customUrl?.trim().orEmpty()
                if (!trimmed.startsWith("https://", ignoreCase = true)) {
                    failInstall("Only https:// URLs are allowed for bootstrap archives.")
                    return
                }
                appendLog("Downloading custom archive: $trimmed")
                val gotSha = downloadFileWithSha256(
                    urlStr = trimmed,
                    dest = tempZipFile,
                    expectedBytes = 40L * 1024L * 1024L,
                    itemLabel = trimmed.substringAfterLast("/").ifBlank { "bootstrap.zip" },
                )
                if (cancelRequested.get()) {
                    tempZipFile.delete()
                    failInstall("Download cancelled by user.")
                    return
                }
                if (gotSha == null) {
                    tempZipFile.delete()
                    failInstall("Direct download failed.")
                    return
                }
                if (trimmed == githubRootfsUrl() || trimmed == HUGGINGFACE_ARM64_URL) {
                    val expected = rootfsSha256()
                    if (!gotSha.equals(expected, ignoreCase = true)) {
                        tempZipFile.delete()
                        failInstall("SHA-256 verification failed for official rootfs URL.")
                        return
                    }
                }
                downloadSucceeded = true
            }

            "local_zip" -> {
                val path = localPath?.trim().orEmpty()
                if (path.isBlank()) {
                    failInstall("No local ZIP archive selected.")
                    return
                }
                updateState("downloading", 0.15, 0L, 0L, "Copying archive...", File(path).name)
                appendLog("Importing local archive: $path")
                val ok = copyLocalArchive(path, tempZipFile)
                if (!ok) {
                    tempZipFile.delete()
                    failInstall("Failed to read local ZIP archive: $path")
                    return
                }
                downloadSucceeded = true
            }

            else -> {
                failInstall("Unknown bootstrap source type: $sourceType")
                return
            }
        }

        if (cancelRequested.get()) {
            tempZipFile.delete()
            failInstall("Installation cancelled.")
            return
        }

        if (!downloadSucceeded || !tempZipFile.exists() || tempZipFile.length() < MIN_BOOTSTRAP_SIZE_BYTES) {
            val sizeStr = formatFileSize(tempZipFile.length())
            tempZipFile.delete()
            failInstall("Archive missing or too small ($sizeStr < 10 MB).")
            return
        }

        if (!validateZip(tempZipFile)) {
            tempZipFile.delete()
            failInstall("File is not a valid ZIP archive.")
            return
        }

        // Handle optional outer wrapper ZIP containing bootstrap-*.zip at top level
        var archiveToExtract = tempZipFile
        var innerZip: File? = null
        try {
            ZipFile(tempZipFile).use { outerZip ->
                val entries = outerZip.entries()
                while (entries.hasMoreElements()) {
                    val entry = entries.nextElement()
                    if (entry.name.endsWith(".zip") && !entry.name.contains('/')) {
                        val innerFile = File(appContext.cacheDir, "inner_bootstrap.zip")
                        outerZip.getInputStream(entry).use { ins ->
                            FileOutputStream(innerFile).use { outs -> ins.copyTo(outs) }
                        }
                        innerZip = innerFile
                        break
                    }
                }
            }
        } catch (_: Exception) {}

        if (innerZip != null && innerZip!!.exists() && innerZip!!.length() > MIN_BOOTSTRAP_SIZE_BYTES) {
            tempZipFile.delete()
            archiveToExtract = innerZip!!
        }

        // Check unpacked storage space
        val unpackedBytes = runCatching {
            ZipFile(archiveToExtract).use { z ->
                var sum = 0L
                val e = z.entries()
                while (e.hasMoreElements()) {
                    val s = e.nextElement().size
                    if (s > 0) sum += s
                }
                sum
            }
        }.getOrDefault(0L)
        val neededUnpack = if (unpackedBytes > 0) unpackedBytes else (archiveToExtract.length() * UNPACK_RATIO).toLong()
        val freeNow = freeStorageBytes()
        if (freeNow > 0 && freeNow + oldEnvBytes < neededUnpack + STORAGE_MARGIN_BYTES) {
            archiveToExtract.delete()
            failInstall(
                "Not enough storage to unpack: need ${formatFileSize(neededUnpack)}, available ${formatFileSize(freeNow + oldEnvBytes)}"
            )
            return
        }

        // Step 2: Clean old prefix & extract
        appendLog("Resetting previous PREFIX (${prefixDir.absolutePath}) for clean extraction...")
        updateState("extracting", 0.02, 0L, 0L, "Preparing prefix...", "usr/")
        if (prefixDir.exists()) {
            prefixDir.deleteRecursively()
        }
        prefixDir.mkdirs()
        binDir.mkdirs()
        libDir.mkdirs()
        etcDir.mkdirs()
        tmpDir.mkdirs()

        val unixModes = readZipUnixModes(archiveToExtract)
        val roots = listOfNotNull(
            runCatching { prefixDir.canonicalFile }.getOrNull(),
            runCatching { homeDir.canonicalFile }.getOrNull(),
        )
        val symlinksFromTxt = mutableListOf<Pair<String, String>>()

        ZipFile(archiveToExtract).use { zip ->
            val allEntries = zip.entries().toList()
            val totalEntries = allEntries.size.coerceAtLeast(1)
            appendLog("Extracting $totalEntries archive entries into ${prefixDir.absolutePath}...")

            for ((idx, entry) in allEntries.withIndex()) {
                if (cancelRequested.get()) {
                    archiveToExtract.delete()
                    failInstall("Extraction cancelled.")
                    return
                }
                val rawName = entry.name
                if (rawName == "SYMLINKS.txt" || rawName.endsWith("/SYMLINKS.txt")) {
                    runCatching {
                        zip.getInputStream(entry).bufferedReader(Charsets.UTF_8).useLines { lines ->
                            lines.forEach { line ->
                                val t = line.trim()
                                if (t.isNotEmpty()) {
                                    val parts = t.split("←")
                                    if (parts.size == 2) {
                                        symlinksFromTxt.add(parts[0].trim() to parts[1].trim())
                                    }
                                }
                            }
                        }
                    }
                    continue
                }

                val cleanPath = rawName.removePrefix("./")
                val targetFile = rootfsTarget(cleanPath, prefixDir, homeDir)
                    ?.takeIf { writableTarget(it, roots, entry.isDirectory) }

                if (targetFile != null) {
                    val unixMode = unixModes[rawName] ?: 0
                    if ((unixMode and 0xF000) == 0xA000) {
                        targetFile.parentFile?.let { p ->
                            if (!p.exists()) {
                                p.mkdirs()
                                runCatching { Os.chmod(p.absolutePath, 493) }
                            }
                        }
                        deleteFileOrSymlink(targetFile)
                        val linkTarget = zip.getInputStream(entry).use { it.readBytes().toString(Charsets.UTF_8) }
                        if (linkTarget.isNotBlank()) {
                            runCatching { Os.symlink(linkTarget, targetFile.absolutePath) }
                        }
                    } else if (entry.isDirectory) {
                        targetFile.mkdirs()
                        val dirMode = if (unixMode != 0) unixMode else 493
                        runCatching { Os.chmod(targetFile.absolutePath, dirMode) }
                    } else {
                        targetFile.parentFile?.let { p ->
                            if (!p.exists()) {
                                p.mkdirs()
                                runCatching { Os.chmod(p.absolutePath, 493) }
                            }
                        }
                        deleteFileOrSymlink(targetFile)
                        zip.getInputStream(entry).use { ins ->
                            FileOutputStream(targetFile).use { fos -> ins.copyTo(fos) }
                        }
                        if (unixMode != 0) {
                            runCatching { Os.chmod(targetFile.absolutePath, unixMode) }
                        } else {
                            val inExecDir = targetFile.parentFile?.name in listOf("bin", "libexec", "applets", "sbin")
                            val inExecPath = targetFile.absolutePath.contains("/bin/") || targetFile.absolutePath.contains("/libexec/")
                            if (inExecDir || inExecPath || !targetFile.name.contains('.')) {
                                targetFile.setExecutable(true, false)
                            }
                            targetFile.setReadable(true, false)
                            targetFile.setWritable(true, true)
                        }
                    }
                }

                if (idx % 40 == 0 || idx + 1 == totalEntries) {
                    val frac = ((idx + 1).toDouble() / totalEntries.toDouble()).coerceIn(0.02, 0.96)
                    updateState(
                        "extracting",
                        frac,
                        idx.toLong() + 1,
                        totalEntries.toLong(),
                        "${idx + 1}/$totalEntries files",
                        rawName.substringAfterLast('/'),
                    )
                }
            }
        }

        if (symlinksFromTxt.isNotEmpty()) {
            appendLog("Creating ${symlinksFromTxt.size} symlinks from SYMLINKS.txt...")
            for ((target, linkRelPath) in symlinksFromTxt) {
                val cleanRel = linkRelPath.removePrefix("./")
                val linkFile = rootfsTarget(cleanRel, prefixDir, homeDir)
                    ?.takeIf { writableTarget(it, roots, false) }
                if (linkFile != null) {
                    linkFile.parentFile?.let { p ->
                        if (!p.exists()) {
                            p.mkdirs()
                            runCatching { Os.chmod(p.absolutePath, 493) }
                        }
                    }
                    deleteFileOrSymlink(linkFile)
                    runCatching { Os.symlink(target, linkFile.absolutePath) }
                }
            }
        }

        archiveToExtract.delete()

        // Step 3: Text & symlink relocation + environment config
        updateState("configuring", 0.85, 0L, 0L, "Relocating configs...", "etc/profile & .bashrc")
        val relocatedCount = relocateScriptsAndSymlinks(prefixDir)
        appendLog("Relocated $relocatedCount scripts/configs/symlinks for ${appContext.packageName}")

        configureEnvironmentFiles(prefixDir, binDir, etcDir, homeDir, projectsDir)

        // Step 4: Verification
        updateState("verifying", 0.94, 0L, 0L, "Verifying shell...", "echo CODEPULSE_ENV_OK")
        val installedBytes = calculateDirectorySize(prefixDir)
        appendLog("Installed rootfs size: ${formatFileSize(installedBytes)} ($installedBytes bytes)")
        if (installedBytes < 5L * 1024L * 1024L) {
            failInstall("Verification failed: unpacked size too small (${formatFileSize(installedBytes)})")
            return
        }

        val check = executeCommand(
            command = "echo 'CODEPULSE_ENV_OK' && pwd && (which bash || which dash || which sh)",
            workingDir = homeDir.absolutePath,
            timeoutSeconds = 20,
        )
        val out = (check["output"] as? String).orEmpty().trim()
        appendLog("Verification output: $out")
        if (!out.contains("CODEPULSE_ENV_OK")) {
            failInstall("Shell verification failed: $out")
            return
        }

        updateState(
            "success",
            1.0,
            installedBytes,
            installedBytes,
            "Ready",
            installedShellName() ?: "sh",
        )
        appendLog("Linux/Termux environment verified & ready!")
    }

    private fun downloadFileWithSha256(
        urlStr: String,
        dest: File,
        expectedBytes: Long,
        itemLabel: String,
    ): String? {
        var currentUrl = urlStr
        var redirects = 0
        var conn: HttpURLConnection? = null
        try {
            while (redirects < 6) {
                if (cancelRequested.get()) return null
                conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 30_000
                    readTimeout = 180_000
                    instanceFollowRedirects = false
                    setRequestProperty(
                        "User-Agent",
                        "CodePulseStudio-BootstrapInstaller/1.0 (${Build.SUPPORTED_ABIS.firstOrNull() ?: "arm64"})",
                    )
                }
                val code = conn.responseCode
                if (code in 300..399) {
                    val location = conn.getHeaderField("Location") ?: break
                    conn.disconnect()
                    val resolved = URL(URL(currentUrl), location)
                    if (!resolved.protocol.equals("https", ignoreCase = true) &&
                        !resolved.protocol.equals("http", ignoreCase = true)
                    ) {
                        return null
                    }
                    currentUrl = resolved.toString()
                    redirects++
                    continue
                }
                if (code !in 200..299) {
                    appendLog("HTTP $code from $currentUrl")
                    conn.disconnect()
                    return null
                }

                val contentLength = conn.contentLengthLong
                val total = if (contentLength > 0) contentLength else expectedBytes
                val digest = MessageDigest.getInstance("SHA-256")
                val buffer = ByteArray(64 * 1024)
                var totalRead = 0L
                val startMs = System.currentTimeMillis()
                var lastUiMs = 0L

                BufferedInputStream(conn.inputStream).use { input ->
                    FileOutputStream(dest).use { output ->
                        while (true) {
                            if (cancelRequested.get()) {
                                return null
                            }
                            val read = input.read(buffer)
                            if (read == -1) break
                            output.write(buffer, 0, read)
                            digest.update(buffer, 0, read)
                            totalRead += read

                            val now = System.currentTimeMillis()
                            if (now - lastUiMs >= 140) {
                                val elapsedSec = ((now - startMs) / 1000.0).coerceAtLeast(0.1)
                                val bps = (totalRead / elapsedSec).toLong()
                                val frac = if (total > 0) (totalRead.toDouble() / total.toDouble()).coerceIn(0.02, 0.99) else 0.3
                                updateState(
                                    "downloading",
                                    frac,
                                    totalRead,
                                    total,
                                    "${formatFileSize(bps)}/s",
                                    itemLabel,
                                )
                                lastUiMs = now
                            }
                        }
                    }
                }
                updateState("downloading", 1.0, totalRead, totalRead, "Verifying...", itemLabel)
                return digest.digest().joinToString("") { "%02x".format(it) }
            }
            appendLog("Too many redirects downloading $urlStr")
            return null
        } catch (e: Exception) {
            appendLog("Download exception: ${e.message}")
            return null
        } finally {
            conn?.disconnect()
        }
    }

    private fun resolveBaseBootstrapUrls(arch: String): List<String> {
        val urls = mutableListOf<String>()
        fun queryApi(apiUrl: String, isArray: Boolean) {
            runCatching {
                val conn = (URL(apiUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 15_000
                    readTimeout = 20_000
                    setRequestProperty("User-Agent", "CodePulseStudio-BootstrapInstaller/1.0")
                    setRequestProperty("Accept", "application/vnd.github.v3+json")
                }
                try {
                    if (conn.responseCode in 200..299) {
                        val text = conn.inputStream.bufferedReader().use { it.readText() }
                        if (isArray) {
                            val releases = JSONArray(text)
                            for (r in 0 until releases.length()) {
                                collectMatchingAsset(releases.getJSONObject(r), arch, urls)
                            }
                        } else {
                            collectMatchingAsset(JSONObject(text), arch, urls)
                        }
                    }
                } finally {
                    conn.disconnect()
                }
            }
        }

        queryApi("https://api.github.com/repos/termux/termux-packages/releases/latest", false)
        if (urls.isEmpty()) {
            queryApi("https://api.github.com/repos/termux/termux-packages/releases?per_page=5", true)
        }

        val fallbackTags = listOf(
            "bootstrap-2026.08.30-r1+apt.android-7",
            "bootstrap-2026.08.23-r1+apt.android-7",
            "bootstrap-2026.08.16-r1+apt.android-7",
            "bootstrap-2026.08.09-r1+apt.android-7",
            "bootstrap-2026.08.02-r1+apt.android-7",
        )
        for (tag in fallbackTags) {
            val encodedTag = tag.replace("+", "%2B")
            val url = "https://github.com/termux/termux-packages/releases/download/$encodedTag/bootstrap-$arch.zip"
            if (!urls.contains(url)) urls.add(url)
        }
        return urls
    }

    private fun collectMatchingAsset(releaseObj: JSONObject, arch: String, out: MutableList<String>) {
        val assets = releaseObj.optJSONArray("assets") ?: return
        for (i in 0 until assets.length()) {
            val asset = assets.optJSONObject(i) ?: continue
            val name = asset.optString("name", "")
            val url = asset.optString("browser_download_url", "")
            if (name == "bootstrap-$arch.zip" && url.isNotBlank() && !out.contains(url)) {
                out.add(url)
            }
        }
    }

    private fun copyLocalArchive(pathOrUri: String, dest: File): Boolean {
        return runCatching {
            val input: InputStream? = if (pathOrUri.startsWith("content://")) {
                appContext.contentResolver.openInputStream(Uri.parse(pathOrUri))
            } else {
                FileInputStream(File(pathOrUri))
            }
            if (input == null) return false
            input.use { ins ->
                FileOutputStream(dest).use { outs ->
                    val buf = ByteArray(64 * 1024)
                    var read: Int
                    while (ins.read(buf).also { read = it } != -1) {
                        if (cancelRequested.get()) return false
                        outs.write(buf, 0, read)
                    }
                }
            }
            true
        }.getOrDefault(false)
    }

    private fun validateZip(file: File): Boolean {
        return runCatching {
            ZipFile(file).use { z -> z.size() > 0 }
        }.getOrDefault(false)
    }

    private fun rootfsTarget(entryPath: String, prefixDir: File, homeDir: File): File? {
        var p = entryPath.removePrefix("./").trimStart('/')
        if (!p.startsWith("usr/") && !p.startsWith("home/") && p != "usr" && p != "home") {
            p = p.replaceFirst(ROOTFS_FILES_PREFIX, "")
        }
        p = p.trimEnd('/')
        if (p.split('/').any { it == ".." }) return null
        return when {
            p.isEmpty() || p == "usr" || p == "home" -> null
            p.startsWith("home/") -> File(homeDir, p.removePrefix("home/"))
            p.startsWith("usr/") -> File(prefixDir, p.removePrefix("usr/"))
            else -> File(prefixDir, p)
        }
    }

    private fun writableTarget(target: File, roots: List<File>, isDirectory: Boolean): Boolean {
        val parent = runCatching { target.parentFile?.canonicalFile }.getOrNull() ?: return false
        val inside = roots.any { r -> parent == r || parent.path.startsWith(r.path + File.separator) }
        if (!inside) return false
        if (isDirectory && isSymlink(target)) {
            val resolved = runCatching { target.canonicalFile }.getOrNull()
            val targetInside = resolved != null && roots.any { r ->
                resolved == r || resolved.path.startsWith(r.path + File.separator)
            }
            if (!targetInside) {
                runCatching { target.delete() }
            }
        }
        return true
    }

    private fun deleteFileOrSymlink(file: File) {
        if (file.exists() || isSymlink(file)) {
            file.setWritable(true, true)
            runCatching { file.delete() }
        }
    }

    private fun isSymlink(file: File): Boolean {
        return try {
            val mode = Os.lstat(file.absolutePath).st_mode
            OsConstants.S_ISLNK(mode)
        } catch (_: Exception) {
            false
        }
    }

    private fun readZipUnixModes(zipFile: File): Map<String, Int> {
        val modes = HashMap<String, Int>(2048)
        runCatching {
            RandomAccessFile(zipFile, "r").use { raf ->
                val len = raf.length()
                val tailLen = minOf(len, 65_557L).toInt()
                val tail = ByteArray(tailLen)
                raf.seek(len - tailLen)
                raf.readFully(tail)
                var eocdPos = -1
                for (i in tailLen - 22 downTo 0) {
                    if (tail[i] == 0x50.toByte() && tail[i + 1] == 0x4B.toByte() &&
                        tail[i + 2] == 0x05.toByte() && tail[i + 3] == 0x06.toByte()
                    ) {
                        eocdPos = i
                        break
                    }
                }
                if (eocdPos < 0) return modes
                val cdOffset = u32(tail, eocdPos + 16)
                val cdSize = u32(tail, eocdPos + 12)
                if (cdSize <= 0 || cdSize > 32L * 1024L * 1024L) return modes
                val cd = ByteArray(cdSize.toInt())
                raf.seek(cdOffset)
                raf.readFully(cd)
                var pos = 0
                while (pos + 46 <= cd.size) {
                    if (cd[pos] != 0x50.toByte() || cd[pos + 1] != 0x4B.toByte() ||
                        cd[pos + 2] != 0x01.toByte() || cd[pos + 3] != 0x02.toByte()
                    ) {
                        break
                    }
                    val madeBy = u16(cd, pos + 4) ushr 8
                    val nameLen = u16(cd, pos + 28)
                    val extraLen = u16(cd, pos + 30)
                    val commentLen = u16(cd, pos + 32)
                    val extAttrs = u32(cd, pos + 38)
                    if (pos + 46 + nameLen > cd.size) break
                    val name = String(cd, pos + 46, nameLen, Charsets.UTF_8)
                    if (madeBy == 3) {
                        val mode = ((extAttrs ushr 16) and 0xFFFFL).toInt()
                        if (mode != 0) modes[name] = mode
                    }
                    pos += 46 + nameLen + extraLen + commentLen
                }
            }
        }
        return modes
    }

    private fun u16(b: ByteArray, o: Int): Int =
        (b[o].toInt() and 0xFF) or ((b[o + 1].toInt() and 0xFF) shl 8)

    private fun u32(b: ByteArray, o: Int): Long =
        (b[o].toLong() and 0xFF) or
            ((b[o + 1].toLong() and 0xFF) shl 8) or
            ((b[o + 2].toLong() and 0xFF) shl 16) or
            ((b[o + 3].toLong() and 0xFF) shl 24)

    /**
     * Relocates scripts, configs, and symlinks containing /data/data/com.termux/files or
     * /data/data/ai.antigem/files (or /data/user/0/...) to this app's filesDir.
     */
    private fun relocateScriptsAndSymlinks(prefixDir: File): Int {
        val targetFilesPath = appContext.filesDir.absolutePath
        val oldPrefixes = listOf(
            "/data/data/com.termux/files",
            "/data/user/0/com.termux/files",
            "/data/data/ai.antigem/files",
            "/data/user/0/ai.antigem/files",
        )
        var changed = 0
        val stack = ArrayDeque<File>().apply { add(prefixDir) }
        while (stack.isNotEmpty()) {
            val dir = stack.removeLast()
            val children = dir.listFiles() ?: continue
            for (f in children) {
                val mode = try { Os.lstat(f.absolutePath).st_mode } catch (_: Exception) { continue }
                when {
                    OsConstants.S_ISLNK(mode) -> {
                        val target = try { Os.readlink(f.absolutePath) } catch (_: Exception) { continue }
                        var updated = target
                        for (old in oldPrefixes) {
                            updated = updated.replace(old, targetFilesPath)
                        }
                        if (updated != target) {
                            runCatching {
                                f.delete()
                                Os.symlink(updated, f.absolutePath)
                                changed++
                            }
                        }
                    }
                    OsConstants.S_ISDIR(mode) -> stack.add(f)
                    OsConstants.S_ISREG(mode) -> {
                        val ext = f.extension.lowercase(Locale.US)
                        if (ext in SKIP_RELOCATE_EXTS || f.length() > 1024L * 1024L || f.length() == 0L) {
                            continue
                        }
                        val maybeText = ext in TEXT_EXTS ||
                            f.parentFile?.name in listOf("bin", "etc", "profile.d", "apt", "sources.list.d")
                        if (!maybeText) continue

                        runCatching {
                            val bytes = f.readBytes()
                            val isShebang = bytes.size >= 2 && bytes[0] == '#'.code.toByte() && bytes[1] == '!'.code.toByte()
                            val isPlainText = isShebang || ext in TEXT_EXTS
                            if (!isPlainText) return@runCatching
                            // Skip ELF binaries
                            if (bytes.size >= 4 && bytes[0] == 0x7F.toByte() && bytes[1] == 'E'.code.toByte() &&
                                bytes[2] == 'L'.code.toByte() && bytes[3] == 'F'.code.toByte()
                            ) {
                                return@runCatching
                            }
                            var text = bytes.toString(Charsets.UTF_8)
                            var modified = false
                            for (old in oldPrefixes) {
                                if (text.contains(old)) {
                                    text = text.replace(old, targetFilesPath)
                                    modified = true
                                }
                            }
                            if (modified) {
                                f.writeText(text)
                                runCatching { Os.chmod(f.absolutePath, mode and 511) }
                                changed++
                            }
                        }
                    }
                }
            }
        }
        return changed
    }

    private fun configureEnvironmentFiles(
        prefixDir: File,
        binDir: File,
        etcDir: File,
        homeDir: File,
        projectsDir: File,
    ) {
        val shFile = File(binDir, "sh")
        val bashFile = File(binDir, "bash")
        val dashFile = File(binDir, "dash")
        if (!shFile.exists()) {
            if (bashFile.exists()) {
                runCatching { Os.symlink("bash", shFile.absolutePath) }
            } else if (dashFile.exists()) {
                runCatching { Os.symlink("dash", shFile.absolutePath) }
            }
        }

        val bashrc = File(homeDir, ".bashrc")
        if (!bashrc.exists()) {
            bashrc.writeText(
                """# CodePulse Local Linux Environment
export PREFIX="${prefixDir.absolutePath}"
export HOME="${homeDir.absolutePath}"
export PATH="${homeDir.absolutePath}/.local/bin:${binDir.absolutePath}:${binDir.absolutePath}/applets:/system/bin:/system/xbin"
export LD_LIBRARY_PATH="${prefixDir.absolutePath}/lib"
export TMPDIR="${prefixDir.absolutePath}/tmp"
export TERM="xterm-256color"
export COLORTERM="truecolor"
export LANG="en_US.UTF-8"

alias ll='ls -la'
alias la='ls -A'
alias proj='cd ${projectsDir.absolutePath}'
""".trimIndent(),
            )
            runCatching { Os.chmod(bashrc.absolutePath, 420) }
        }

        val profile = File(homeDir, ".profile")
        if (!profile.exists()) {
            profile.writeText("if [ -f \"${bashrc.absolutePath}\" ]; then . \"${bashrc.absolutePath}\"; fi\n")
            runCatching { Os.chmod(profile.absolutePath, 420) }
        }

        val etcResolv = File(etcDir, "resolv.conf")
        if (!etcResolv.exists()) {
            etcResolv.writeText("nameserver 8.8.8.8\nnameserver 8.8.4.4\nnameserver 1.1.1.1\n")
        }
        val etcHosts = File(etcDir, "hosts")
        if (!etcHosts.exists()) {
            etcHosts.writeText("127.0.0.1 localhost\n::1 localhost\n")
        }

        val aptConfD = File(etcDir, "apt/apt.conf.d").apply { mkdirs() }
        val aptConf = File(aptConfD, "99-codepulse.conf")
        val certPem = File(etcDir, "tls/cert.pem")
        val caLine = if (certPem.exists()) "Acquire::https::CAInfo \"${certPem.absolutePath}\";\n" else ""
        aptConf.writeText(
            """Dir::State "${prefixDir.absolutePath}/var/lib/apt";
Dir::State::status "${prefixDir.absolutePath}/var/lib/dpkg/status";
Dir::Cache "${prefixDir.absolutePath}/var/cache/apt";
Dir::Etc "${etcDir.absolutePath}/apt";
Dir::Log "${prefixDir.absolutePath}/var/log/apt";
$caLine""".trimIndent(),
        )

        val readme = File(projectsDir, "README.md")
        if (!readme.exists()) {
            readme.writeText("# CodePulse Workspace\nLinux rootfs tools & projects directory.\n")
        }
    }

    fun executeCommand(
        command: String,
        workingDir: String? = null,
        timeoutSeconds: Long = 30L,
    ): Map<String, Any?> {
        val startMs = System.currentTimeMillis()
        val prefixDir = getPrefixDir()
        val binDir = getBinDir()
        val libDir = getLibDir()
        val etcDir = getEtcDir()
        val homeDir = getHomeDir()
        val tmpDir = getTmpDir()

        prefixDir.mkdirs()
        homeDir.mkdirs()
        tmpDir.mkdirs()

        val shellBinary = listOf("bash", "dash", "sh")
            .map { File(binDir, it) }
            .firstOrNull { it.exists() }
            ?.absolutePath ?: "/system/bin/sh"

        val resolvedDir = when {
            !workingDir.isNullOrBlank() && File(workingDir).exists() -> File(workingDir)
            homeDir.exists() -> homeDir
            else -> appContext.filesDir
        }

        val pb = ProcessBuilder(shellBinary, "-c", command).apply {
            directory(resolvedDir)
            redirectErrorStream(true)
            val env = environment()
            env["PREFIX"] = prefixDir.absolutePath
            env["HOME"] = homeDir.absolutePath
            env["TMPDIR"] = tmpDir.absolutePath
            env["PATH"] = "${homeDir.absolutePath}/.local/bin:${binDir.absolutePath}:${binDir.absolutePath}/applets:/system/bin:/system/xbin"
            env["LD_LIBRARY_PATH"] = libDir.absolutePath
            env["TERM"] = "xterm-256color"
            env["COLORTERM"] = "truecolor"
            env["TERMUX_VERSION"] = "0.118.0"
            env["TERMUX_MAIN_PACKAGE_NAME"] = appContext.packageName
            env["LANG"] = "en_US.UTF-8"
            val aptConf = File(etcDir, "apt/apt.conf.d/99-codepulse.conf")
            if (aptConf.exists()) env["APT_CONFIG"] = aptConf.absolutePath
            val certPem = File(etcDir, "tls/cert.pem")
            if (certPem.exists()) {
                env["SSL_CERT_FILE"] = certPem.absolutePath
                env["CURL_CA_BUNDLE"] = certPem.absolutePath
            }
        }

        return try {
            val process = pb.start()
            val out = StringBuilder()
            val readerThread = Thread {
                runCatching {
                    BufferedReader(InputStreamReader(process.inputStream, Charsets.UTF_8)).use { br ->
                        var line: String?
                        while (br.readLine().also { line = it } != null) {
                            out.appendLine(line)
                        }
                    }
                }
            }.apply { start() }

            val finished = process.waitFor(timeoutSeconds, TimeUnit.SECONDS)
            if (!finished) {
                process.destroyForcibly()
                readerThread.join(300)
                out.appendLine("[Timed out after ${timeoutSeconds}s]")
                return mapOf(
                    "exitCode" to 124,
                    "output" to out.toString().trim(),
                    "durationMs" to (System.currentTimeMillis() - startMs),
                    "shellUsed" to File(shellBinary).name,
                )
            }
            readerThread.join(1000)
            mapOf(
                "exitCode" to process.exitValue(),
                "output" to out.toString().trim(),
                "durationMs" to (System.currentTimeMillis() - startMs),
                "shellUsed" to File(shellBinary).name,
            )
        } catch (e: Exception) {
            mapOf(
                "exitCode" to 1,
                "output" to "Execution failed: ${e.message ?: e.toString()}",
                "durationMs" to (System.currentTimeMillis() - startMs),
                "shellUsed" to File(shellBinary).name,
            )
        }
    }

    fun resetEnvironment(wipeHome: Boolean): Boolean {
        if (installRunning.get()) {
            cancelInstall()
        }
        return runCatching {
            val prefix = getPrefixDir()
            if (prefix.exists()) prefix.deleteRecursively()
            if (wipeHome) {
                val home = getHomeDir()
                if (home.exists()) home.deleteRecursively()
            }
            phase = "idle"
            progressFraction = 0.0
            bytesDownloaded = 0L
            totalBytes = 0L
            speedText = ""
            currentItem = ""
            errorMessage = null
            appendLog(
                if (wipeHome) "Wiped PREFIX (${prefix.absolutePath}) and HOME."
                else "Reset PREFIX (${prefix.absolutePath}), preserved HOME.",
            )
            true
        }.getOrDefault(false)
    }

    private fun freeStorageBytes(): Long =
        runCatching { StatFs(appContext.filesDir.absolutePath).availableBytes }
            .recoverCatching { StatFs(Environment.getDataDirectory().absolutePath).availableBytes }
            .getOrDefault(-1L)

    private fun calculateDirectorySize(dir: File): Long {
        if (!dir.exists()) return 0L
        var size = 0L
        val stack = ArrayDeque<File>().apply { add(dir) }
        while (stack.isNotEmpty()) {
            val cur = stack.removeLast()
            val files = cur.listFiles() ?: continue
            for (f in files) {
                if (isSymlink(f)) continue
                if (f.isDirectory) stack.add(f) else size += f.length()
            }
        }
        return size
    }

    private fun formatFileSize(bytes: Long): String {
        if (bytes <= 0L) return "0 B"
        val units = arrayOf("B", "KB", "MB", "GB")
        val group = (log10(bytes.toDouble()) / log10(1024.0)).toInt().coerceIn(0, units.size - 1)
        val df = DecimalFormat("#,##0.#")
        return "${df.format(bytes / 1024.0.pow(group.toDouble()))} ${units[group]}"
    }
}
