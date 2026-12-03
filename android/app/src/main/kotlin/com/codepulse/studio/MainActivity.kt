package com.codepulse.studio

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.ServerSocket
import java.security.SecureRandom

class MainActivity : FlutterFragmentActivity() {

    private val updaterChannel = "com.codepulse.studio/updater"
    private val engineChannel = "com.codepulse.studio/engine"
    private val envChannel = "com.codepulse.studio/env"
    private val envEventsChannel = "com.codepulse.studio/env_events"

    private var envEngine: LocalEnvironmentEngine? = null

    private var bridgeProcess: Process? = null
    private var bridgePort: Int = 41925
    private var bridgeHeaderName: String? = null
    private var bridgeStartedAtMs: Long? = null
    private var bridgeError: String? = null
    private var bridgeEnabledAgents: List<String> = emptyList()
    private val bridgeLogs = ArrayDeque<String>(260)
    private val logLock = Any()

    private fun isProcessAlive(proc: Process?): Boolean {
        if (proc == null) return false
        return try {
            proc.exitValue()
            false
        } catch (_: IllegalThreadStateException) {
            true
        }
    }

    private fun appendEngineLog(line: String) {
        synchronized(logLock) {
            if (bridgeLogs.size >= 250) {
                bridgeLogs.removeFirst()
            }
            bridgeLogs.addLast(line)
        }
    }

    private fun snapshotLogs(): List<String> = synchronized(logLock) {
        bridgeLogs.toList()
    }

    private fun findBridgeBinary(): File? {
        val libDir = applicationInfo.nativeLibraryDir ?: return null
        val candidate = File(libDir, "libcodepulse_bridge.so")
        return if (candidate.exists()) candidate else null
    }

    private fun generateToken12(): String {
        val chars = "0123456789abcdefghijklmnopqrstuvwxyz"
        val rnd = SecureRandom()
        return buildString(12) {
            repeat(12) { append(chars[rnd.nextInt(chars.length)]) }
        }
    }

    private fun pickPort(preferred: Int): Int {
        return try {
            ServerSocket(preferred).use { it.localPort }
        } catch (_: Exception) {
            ServerSocket(0).use { it.localPort }
        }
    }

    private fun currentEngineStatus(): Map<String, Any?> {
        val bin = findBridgeBinary()
        val running = isProcessAlive(bridgeProcess)
        return mapOf(
            "bundled" to (bin != null),
            "binaryPath" to bin?.absolutePath,
            "running" to running,
            "port" to bridgePort,
            "headerName" to bridgeHeaderName,
            "startedAtMs" to bridgeStartedAtMs,
            "error" to bridgeError,
            "enabledAgents" to bridgeEnabledAgents,
            "logs" to snapshotLogs(),
        )
    }

    private fun stopBridgeProcess() {
        val proc = bridgeProcess
        bridgeProcess = null
        if (proc != null && isProcessAlive(proc)) {
            proc.destroy()
            Thread {
                try {
                    Thread.sleep(250)
                    if (isProcessAlive(proc)) {
                        proc.destroyForcibly()
                    }
                } catch (_: Exception) {}
            }.start()
        }
        bridgeStartedAtMs = null
        appendEngineLog("[supervisor] Go IDE Server stopped.")
    }

    override fun onDestroy() {
        envEngine?.destroy()
        stopBridgeProcess()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> {
                        try {
                            val info = packageManager.getPackageInfo(packageName, 0)
                            val versionCode = PackageInfoCompat.getLongVersionCode(info).toInt()
                            val versionName = info.versionName ?: "1.0.0"
                            result.success(
                                mapOf(
                                    "versionCode" to versionCode,
                                    "versionName" to versionName,
                                )
                            )
                        } catch (e: Exception) {
                            result.error("VERSION_ERROR", e.message, null)
                        }
                    }

                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.error("INVALID_PATH", "APK path is empty", null)
                            return@setMethodCallHandler
                        }
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !packageManager.canRequestPackageInstalls()
                            ) {
                                val manageIntent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(manageIntent)
                                result.success("needs_permission")
                                return@setMethodCallHandler
                            }

                            val apkFile = File(path)
                            val authority = "$packageName.fileprovider"
                            val apkUri = FileProvider.getUriForFile(this, authority, apkFile)
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(apkUri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success("launched")
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message, null)
                        }
                    }

                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, engineChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getEngineStatus" -> {
                        result.success(currentEngineStatus())
                    }

                    "startEngine", "restartEngine" -> {
                        try {
                            if (call.method == "restartEngine" && isProcessAlive(bridgeProcess)) {
                                stopBridgeProcess()
                                Thread.sleep(180)
                            }
                            if (isProcessAlive(bridgeProcess)) {
                                result.success(currentEngineStatus())
                                return@setMethodCallHandler
                            }

                            val bin = findBridgeBinary()
                            if (bin == null) {
                                bridgeError = "Native Go binary (libcodepulse_bridge.so) not found in ${applicationInfo.nativeLibraryDir}"
                                appendEngineLog("[supervisor] $bridgeError")
                                result.success(currentEngineStatus())
                                return@setMethodCallHandler
                            }

                            val preferredPort = call.argument<Int>("port") ?: 41925
                            val workspaceArg = call.argument<String>("workspaceDir")
                            val enableHub = call.argument<Boolean>("enableHub") ?: false
                            val enableClaude = call.argument<Boolean>("enableClaude") ?: true
                            val enableOpencode = call.argument<Boolean>("enableOpencode") ?: true
                            val enableCodex = call.argument<Boolean>("enableCodex") ?: true

                            val activeAgents = buildList {
                                if (enableHub) add("agy")
                                if (enableClaude) add("claude")
                                if (enableOpencode) add("opencode")
                                if (enableCodex) add("codex")
                            }
                            bridgeEnabledAgents = activeAgents

                            val port = pickPort(preferredPort)
                            val token = generateToken12()
                            val headerName = "x-ag${token}_9qx"

                            val bridgeHome = File(filesDir, "bridge_home").apply { mkdirs() }
                            val wsDir = if (!workspaceArg.isNullOrBlank()) {
                                File(workspaceArg).apply { mkdirs() }
                            } else {
                                File(filesDir, "codepulse_workspaces").apply { mkdirs() }
                            }

                            val envInstalled = envEngine?.isInstalled() == true
                            if (envInstalled) {
                                envEngine?.ensureClaudeWrapper()
                            }

                            synchronized(logLock) {
                                bridgeLogs.clear()
                            }
                            bridgeError = null
                            bridgePort = port
                            bridgeHeaderName = headerName
                            bridgeStartedAtMs = System.currentTimeMillis()

                            val cmd = buildList {
                                add(bin.absolutePath)
                                add("--bind"); add("127.0.0.1")
                                add("--port"); add(port.toString())
                                add("--token"); add(token)
                                if (!enableHub) add("--no-hub")
                                if (!enableClaude) add("--no-claude")
                                if (!enableOpencode) add("--no-opencode")
                                if (!enableCodex) add("--no-codex")
                                add("--no-proxy-headers")
                                add("--dir"); add(wsDir.absolutePath)
                                if (envInstalled) {
                                    val claudeWrapper = envEngine?.getClaudeWrapperFile()
                                    if (claudeWrapper != null) {
                                        add("--claude-bin"); add(claudeWrapper.absolutePath)
                                    }
                                }
                            }

                            val pb = ProcessBuilder(cmd).apply {
                                directory(wsDir)
                                redirectErrorStream(true)
                                val homeTarget = envEngine?.takeIf { it.isInstalled() }?.getHomeDir() ?: bridgeHome
                                val tmpTarget = envEngine?.takeIf { it.isInstalled() }?.getTmpDir() ?: cacheDir
                                environment()["HOME"] = homeTarget.absolutePath
                                environment()["TMPDIR"] = tmpTarget.absolutePath
                                environment()["WORKSPACE_DIR"] = wsDir.absolutePath
                                envEngine?.takeIf { it.isInstalled() }?.let { env ->
                                    val prefix = env.getPrefixDir().absolutePath
                                    val etc = env.getEtcDir()
                                    environment()["PREFIX"] = prefix
                                    environment()["LD_LIBRARY_PATH"] = env.getLibDir().absolutePath
                                    environment()["TERMUX_VERSION"] = "0.118.0"
                                    environment()["TERMUX_MAIN_PACKAGE_NAME"] = applicationContext.packageName
                                    environment()["PATH"] =
                                        "${env.getHomeDir().absolutePath}/.local/bin:${env.getBinDir().absolutePath}:${env.getBinDir().absolutePath}/applets:/system/bin:/system/xbin"
                                    val aptConf = File(etc, "apt/apt.conf.d/99-codepulse.conf")
                                    if (aptConf.exists()) environment()["APT_CONFIG"] = aptConf.absolutePath
                                    val certPem = File(etc, "tls/cert.pem")
                                    if (certPem.exists()) {
                                        environment()["SSL_CERT_FILE"] = certPem.absolutePath
                                        environment()["CURL_CA_BUNDLE"] = certPem.absolutePath
                                    }
                                }
                            }

                            appendEngineLog("[supervisor] Launching ${bin.name} on 127.0.0.1:$port")
                            val proc = pb.start()
                            bridgeProcess = proc

                            Thread {
                                try {
                                    BufferedReader(InputStreamReader(proc.inputStream)).use { reader ->
                                        var line: String?
                                        while (reader.readLine().also { line = it } != null) {
                                            appendEngineLog(line ?: "")
                                        }
                                    }
                                    val code = proc.waitFor()
                                    appendEngineLog("[supervisor] Process exited with code $code")
                                    if (code != 0 && bridgeProcess === proc) {
                                        bridgeError = "Engine exited with code $code"
                                    }
                                } catch (e: Exception) {
                                    appendEngineLog("[supervisor] Log reader error: ${e.message}")
                                }
                            }.apply {
                                isDaemon = true
                                start()
                            }

                            result.success(currentEngineStatus())
                        } catch (e: Exception) {
                            bridgeError = e.message ?: e.toString()
                            appendEngineLog("[supervisor] Start failed: $bridgeError")
                            result.success(currentEngineStatus())
                        }
                    }

                    "stopEngine" -> {
                        stopBridgeProcess()
                        result.success(currentEngineStatus())
                    }

                    else -> result.notImplemented()
                }
            }

        val environmentEngine = envEngine ?: LocalEnvironmentEngine(applicationContext).also {
            envEngine = it
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, envEventsChannel)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    environmentEngine.setEventSink(events)
                }

                override fun onCancel(arguments: Any?) {
                    environmentEngine.setEventSink(null)
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, envChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getEnvStatus" -> {
                        Thread {
                            val snapshot = environmentEngine.getStatusMap()
                            runOnUiThread { result.success(snapshot) }
                        }.start()
                    }

                    "startBootstrapInstall" -> {
                        val sourceType = call.argument<String>("sourceType") ?: "full_github"
                        val url = call.argument<String>("url")
                        val localPath = call.argument<String>("localPath")
                        val started = environmentEngine.startInstall(sourceType, url, localPath)
                        result.success(started)
                    }

                    "cancelBootstrapInstall" -> {
                        environmentEngine.cancelInstall()
                        result.success(true)
                    }

                    "resetEnvironment" -> {
                        val wipeHome = call.argument<Boolean>("wipeHome") ?: false
                        Thread {
                            val ok = environmentEngine.resetEnvironment(wipeHome)
                            val snapshot = environmentEngine.getStatusMap()
                            runOnUiThread {
                                result.success(mapOf("ok" to ok, "status" to snapshot))
                            }
                        }.start()
                    }

                    "executeNativeCommand" -> {
                        val command = call.argument<String>("command") ?: ""
                        val workingDir = call.argument<String>("workingDir")
                        val timeoutSeconds = (call.argument<Int>("timeoutSeconds") ?: 30).toLong()
                        Thread {
                            val execResult = environmentEngine.executeCommand(
                                command = command,
                                workingDir = workingDir,
                                timeoutSeconds = timeoutSeconds,
                            )
                            runOnUiThread { result.success(execResult) }
                        }.start()
                    }

                    "clearLogs" -> {
                        environmentEngine.clearLogs()
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
