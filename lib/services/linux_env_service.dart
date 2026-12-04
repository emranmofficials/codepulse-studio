import 'dart:async';

import 'package:flutter/services.dart';

enum BootstrapSourceType {
  fullGithub(
    wireValue: 'full_github',
    title: 'Full Environment (GitHub)',
    subtitle:
        'Verified Full Linux rootfs-v2 (~350–400 MB) with SHA-256 verification',
    badge: 'Recommended',
    estimatedDownloadBytes: 400054861,
  ),
  fullHuggingFace(
    wireValue: 'full_huggingface',
    title: 'Full Environment (Hugging Face Mirror)',
    subtitle:
        'Identical SHA-256 verified rootfs-v2 archive hosted on Hugging Face',
    badge: 'ARM64 Mirror',
    estimatedDownloadBytes: 400054861,
  ),
  baseMinimum(
    wireValue: 'base_minimum',
    title: 'Termux Base Minimum',
    subtitle: 'Official termux/termux-packages bootstrap archive (~35 MB coreutils + apt)',
    badge: 'Lightweight',
    estimatedDownloadBytes: 36700160,
  ),
  directUrl(
    wireValue: 'direct_url',
    title: 'Direct HTTPS URL',
    subtitle:
        'Download a compatible rootfs or Termux bootstrap .zip over HTTPS',
    badge: 'Custom',
    estimatedDownloadBytes: 0,
  ),
  localZip(
    wireValue: 'local_zip',
    title: 'Import Local ZIP Archive',
    subtitle: 'Install from a previously downloaded rootfs or backup .zip file',
    badge: 'Offline',
    estimatedDownloadBytes: 0,
  );

  const BootstrapSourceType({
    required this.wireValue,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.estimatedDownloadBytes,
  });

  final String wireValue;
  final String title;
  final String subtitle;
  final String badge;
  final int estimatedDownloadBytes;
}

enum EnvInstallerPhase {
  idle,
  downloading,
  extracting,
  configuring,
  verifying,
  success,
  error,
  cancelled;

  static EnvInstallerPhase fromWire(String? raw) {
    return switch (raw) {
      'downloading' => EnvInstallerPhase.downloading,
      'extracting' => EnvInstallerPhase.extracting,
      'configuring' => EnvInstallerPhase.configuring,
      'verifying' => EnvInstallerPhase.verifying,
      'success' => EnvInstallerPhase.success,
      'error' => EnvInstallerPhase.error,
      'cancelled' => EnvInstallerPhase.cancelled,
      _ => EnvInstallerPhase.idle,
    };
  }

  bool get isActive =>
      this == EnvInstallerPhase.downloading ||
      this == EnvInstallerPhase.extracting ||
      this == EnvInstallerPhase.configuring ||
      this == EnvInstallerPhase.verifying;

  String get label => switch (this) {
    EnvInstallerPhase.idle => 'Idle',
    EnvInstallerPhase.downloading => 'Downloading',
    EnvInstallerPhase.extracting => 'Extracting',
    EnvInstallerPhase.configuring => 'Configuring',
    EnvInstallerPhase.verifying => 'Verifying',
    EnvInstallerPhase.success => 'Ready',
    EnvInstallerPhase.error => 'Failed',
    EnvInstallerPhase.cancelled => 'Cancelled',
  };
}

class DeviceHardwareInfo {
  const DeviceHardwareInfo({
    this.arch = 'aarch64',
    this.vaBits,
    this.hasAtomics,
    this.supportedAbis = const [],
    this.packageName = 'com.codepulse.studio',
    this.relocationMode = 'env_and_text_relocation',
    this.freeSpaceBytes = -1,
    this.freeSpaceFormatted = 'Unknown',
    this.huggingFaceAvailable = true,
    this.githubRootfsPage =
        'https://github.com/Santoshkurmi/antigem/releases/tag/rootfs-v2',
    this.huggingFaceRootfsPage =
        'https://huggingface.co/datasets/santoshkurmi/rootfs-v2/tree/main',
    this.expectedRootfsAsset = 'bootrapz_2026-11-19.zip',
    this.expectedRootfsSha256 =
        '1fbf9c908375184a8c33c1ea6defbe9f74291488efee74f2760a08604a6f354b',
    this.expectedRootfsSizeBytes = 400054861,
  });

  final String arch;
  final int? vaBits;
  final bool? hasAtomics;
  final List<String> supportedAbis;
  final String packageName;
  final String relocationMode;
  final int freeSpaceBytes;
  final String freeSpaceFormatted;
  final bool huggingFaceAvailable;
  final String githubRootfsPage;
  final String huggingFaceRootfsPage;
  final String expectedRootfsAsset;
  final String expectedRootfsSha256;
  final int expectedRootfsSizeBytes;

  factory DeviceHardwareInfo.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const DeviceHardwareInfo();
    final rawAbis = map['supportedAbis'];
    final abis = rawAbis is List
        ? rawAbis.map((e) => e.toString()).toList()
        : const <String>[];
    return DeviceHardwareInfo(
      arch: (map['arch'] as String?) ?? 'aarch64',
      vaBits: (map['vaBits'] as num?)?.toInt(),
      hasAtomics: map['hasAtomics'] as bool?,
      supportedAbis: abis,
      packageName: (map['packageName'] as String?) ?? 'com.codepulse.studio',
      relocationMode:
          (map['relocationMode'] as String?) ?? 'env_and_text_relocation',
      freeSpaceBytes: (map['freeSpaceBytes'] as num?)?.toInt() ?? -1,
      freeSpaceFormatted: (map['freeSpaceFormatted'] as String?) ?? 'Unknown',
      huggingFaceAvailable: (map['huggingFaceAvailable'] as bool?) ?? true,
      githubRootfsPage:
          (map['githubRootfsPage'] as String?) ??
          'https://github.com/Santoshkurmi/antigem/releases/tag/rootfs-v2',
      huggingFaceRootfsPage:
          (map['huggingFaceRootfsPage'] as String?) ??
          'https://huggingface.co/datasets/santoshkurmi/rootfs-v2/tree/main',
      expectedRootfsAsset:
          (map['expectedRootfsAsset'] as String?) ?? 'bootrapz_2026-11-19.zip',
      expectedRootfsSha256:
          (map['expectedRootfsSha256'] as String?) ??
          '1fbf9c908375184a8c33c1ea6defbe9f74291488efee74f2760a08604a6f354b',
      expectedRootfsSizeBytes:
          (map['expectedRootfsSizeBytes'] as num?)?.toInt() ?? 400054861,
    );
  }
}

class LinuxEnvStatus {
  const LinuxEnvStatus({
    this.installed = false,
    this.running = false,
    this.prefixPath = '',
    this.homePath = '',
    this.projectsPath = '',
    this.diskUsageBytes = 0,
    this.diskUsageFormatted = '0 B',
    this.installedShell,
    this.availableTools = const {},
    this.phase = EnvInstallerPhase.idle,
    this.progressFraction = 0.0,
    this.bytesDownloaded = 0,
    this.totalBytes = 0,
    this.speedText = '',
    this.currentItem = '',
    this.errorMessage,
    this.logs = const [],
    this.hardware = const DeviceHardwareInfo(),
    this.channelUnavailable = false,
  });

  final bool installed;
  final bool running;
  final String prefixPath;
  final String homePath;
  final String projectsPath;
  final int diskUsageBytes;
  final String diskUsageFormatted;
  final String? installedShell;
  final Map<String, bool> availableTools;
  final EnvInstallerPhase phase;
  final double progressFraction;
  final int bytesDownloaded;
  final int totalBytes;
  final String speedText;
  final String currentItem;
  final String? errorMessage;
  final List<String> logs;
  final DeviceHardwareInfo hardware;
  final bool channelUnavailable;

  factory LinuxEnvStatus.fromMap(Map<Object?, Object?> map) {
    final rawTools = map['availableTools'];
    final tools = <String, bool>{};
    if (rawTools is Map) {
      rawTools.forEach((k, v) {
        if (k != null) {
          tools[k.toString()] = v == true;
        }
      });
    }
    final rawLogs = map['logs'];
    final logs = rawLogs is List
        ? rawLogs.map((e) => e.toString()).toList()
        : const <String>[];
    final hwRaw = map['hardware'];
    return LinuxEnvStatus(
      installed: (map['installed'] as bool?) ?? false,
      running: (map['running'] as bool?) ?? false,
      prefixPath: (map['prefixPath'] as String?) ?? '',
      homePath: (map['homePath'] as String?) ?? '',
      projectsPath: (map['projectsPath'] as String?) ?? '',
      diskUsageBytes: (map['diskUsageBytes'] as num?)?.toInt() ?? 0,
      diskUsageFormatted: (map['diskUsageFormatted'] as String?) ?? '0 B',
      installedShell: map['installedShell'] as String?,
      availableTools: tools,
      phase: EnvInstallerPhase.fromWire(map['phase'] as String?),
      progressFraction: ((map['progressFraction'] as num?)?.toDouble() ?? 0.0)
          .clamp(0.0, 1.0),
      bytesDownloaded: (map['bytesDownloaded'] as num?)?.toInt() ?? 0,
      totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
      speedText: (map['speedText'] as String?) ?? '',
      currentItem: (map['currentItem'] as String?) ?? '',
      errorMessage: map['errorMessage'] as String?,
      logs: logs,
      hardware: hwRaw is Map<Object?, Object?>
          ? DeviceHardwareInfo.fromMap(hwRaw)
          : const DeviceHardwareInfo(),
    );
  }
}

class NativeShellResult {
  const NativeShellResult({
    required this.exitCode,
    required this.output,
    this.durationMs = 0,
    this.shellUsed = 'sh',
  });

  final int exitCode;
  final String output;
  final int durationMs;
  final String shellUsed;

  factory NativeShellResult.fromMap(Map<Object?, Object?> map) {
    return NativeShellResult(
      exitCode: (map['exitCode'] as num?)?.toInt() ?? 1,
      output: (map['output'] as String?) ?? '',
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      shellUsed: (map['shellUsed'] as String?) ?? 'sh',
    );
  }
}

/// Manages CodePulse Studio's Android Termux / Linux Bootstrap Environment.
class LinuxEnvService {
  static const _channel = MethodChannel('com.codepulse.studio/env');
  static const _events = EventChannel('com.codepulse.studio/env_events');

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    var val = bytes.toDouble();
    var unitIdx = 0;
    while (val >= 1024 && unitIdx < units.length - 1) {
      val /= 1024;
      unitIdx++;
    }
    final decimals = unitIdx == 0 ? 0 : 1;
    return '${val.toStringAsFixed(decimals)} ${units[unitIdx]}';
  }

  /// Estimates total required free space (archive + ~3.2x unpacked + 180 MB margin).
  static int estimateRequiredBytes(int archiveBytes) {
    if (archiveBytes <= 0) return 0;
    const margin = 180 * 1024 * 1024;
    return archiveBytes + (archiveBytes * 3.2).round() + margin;
  }

  /// Validates custom bootstrap URL (strict HTTPS-only for security).
  static String? validateDirectUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'Enter an HTTPS bootstrap archive URL.';
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasAuthority) {
      return 'Invalid URL format.';
    }
    if (uri.scheme.toLowerCase() != 'https') {
      return 'Only https:// URLs are allowed to protect rootfs integrity.';
    }
    return null;
  }

  Stream<LinuxEnvStatus> watchEvents() {
    try {
      return _events
          .receiveBroadcastStream()
          .map((event) {
            if (event is Map<Object?, Object?>) {
              return LinuxEnvStatus.fromMap(event);
            }
            return const LinuxEnvStatus();
          })
          .handleError((_) {});
    } on MissingPluginException {
      return const Stream<LinuxEnvStatus>.empty();
    }
  }

  Future<LinuxEnvStatus> getStatus() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getEnvStatus',
      );
      if (raw == null) return const LinuxEnvStatus();
      return LinuxEnvStatus.fromMap(raw);
    } on MissingPluginException {
      return const LinuxEnvStatus(
        channelUnavailable: true,
        errorMessage:
            'Native Linux/Termux bootstrap manager requires Android runtime.',
      );
    } catch (e) {
      return LinuxEnvStatus(errorMessage: e.toString());
    }
  }

  Future<bool> startInstall({
    required BootstrapSourceType sourceType,
    String? customUrl,
    String? localPath,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('startBootstrapInstall', {
        'sourceType': sourceType.wireValue,
        if (customUrl != null) 'url': customUrl.trim(),
        if (localPath != null) 'localPath': localPath.trim(),
      });
      return res ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> cancelInstall() async {
    try {
      await _channel.invokeMethod<bool>('cancelBootstrapInstall');
    } on MissingPluginException {
      // ignore on non-Android hosts
    }
  }

  Future<LinuxEnvStatus?> resetEnvironment({required bool wipeHome}) async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'resetEnvironment',
        {'wipeHome': wipeHome},
      );
      final statusMap = raw?['status'];
      if (statusMap is Map<Object?, Object?>) {
        return LinuxEnvStatus.fromMap(statusMap);
      }
      return await getStatus();
    } on MissingPluginException {
      return null;
    }
  }

  Future<NativeShellResult> executeCommand({
    required String command,
    String? workingDir,
    int timeoutSeconds = 30,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'executeNativeCommand',
        {
          'command': command,
          if (workingDir != null) 'workingDir': workingDir,
          'timeoutSeconds': timeoutSeconds,
        },
      );
      if (raw == null) {
        return const NativeShellResult(exitCode: 1, output: 'No response');
      }
      return NativeShellResult.fromMap(raw);
    } on MissingPluginException {
      return const NativeShellResult(
        exitCode: 127,
        output:
            'Native Linux shell execution is available on Android builds only.',
      );
    } catch (e) {
      return NativeShellResult(exitCode: 1, output: e.toString());
    }
  }

  Future<void> clearLogs() async {
    try {
      await _channel.invokeMethod<bool>('clearLogs');
    } on MissingPluginException {
      // ignore
    }
  }
}

/// Evaluates whether the startup Bootstrap Gate should intercept navigation.
class StartupGatePolicy {
  const StartupGatePolicy._();

  static const int minRecommendedFullBytes = 1860 * 1024 * 1024;
  static const int minRecommendedBaseBytes = 320 * 1024 * 1024;

  static bool shouldShowBootstrapGate({
    required bool settingsLoaded,
    required bool envLoaded,
    required bool envInstalled,
    required bool envInstallActive,
    required bool bootstrapGateDeferred,
  }) {
    if (!settingsLoaded || !envLoaded) return false;
    if (envInstalled || envInstallActive) return false;
    return !bootstrapGateDeferred;
  }

  static bool hasEnoughSpaceFor({
    required int freeSpaceBytes,
    required BootstrapSourceType? source,
  }) {
    if (freeSpaceBytes <= 0 || source == null) return true;
    return switch (source) {
      BootstrapSourceType.fullGithub || BootstrapSourceType.fullHuggingFace =>
        freeSpaceBytes >= minRecommendedFullBytes,
      BootstrapSourceType.baseMinimum =>
        freeSpaceBytes >= minRecommendedBaseBytes,
      BootstrapSourceType.directUrl || BootstrapSourceType.localZip => true,
    };
  }
}
