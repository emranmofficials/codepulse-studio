import 'package:flutter/services.dart';

class LocalEngineStatus {
  const LocalEngineStatus({
    this.bundled = false,
    this.binaryPath,
    this.running = false,
    this.port = 41925,
    this.headerName,
    this.startedAtMs,
    this.error,
    this.enabledAgents = const [],
    this.logs = const [],
  });

  final bool bundled;
  final String? binaryPath;
  final bool running;
  final int port;
  final String? headerName;
  final int? startedAtMs;
  final String? error;
  final List<String> enabledAgents;
  final List<String> logs;

  String get baseUrl => 'http://127.0.0.1:$port';

  factory LocalEngineStatus.fromMap(Map<Object?, Object?> map) {
    final rawLogs = map['logs'];
    final logs = rawLogs is List
        ? rawLogs.map((e) => e.toString()).toList()
        : const <String>[];
    final rawAgents = map['enabledAgents'];
    final agents = rawAgents is List
        ? rawAgents.map((e) => e.toString()).toList()
        : const <String>[];
    return LocalEngineStatus(
      bundled: (map['bundled'] as bool?) ?? false,
      binaryPath: map['binaryPath'] as String?,
      running: (map['running'] as bool?) ?? false,
      port: (map['port'] as num?)?.toInt() ?? 41925,
      headerName: map['headerName'] as String?,
      startedAtMs: (map['startedAtMs'] as num?)?.toInt(),
      error: map['error'] as String?,
      enabledAgents: agents,
      logs: logs,
    );
  }
}

/// Controls the bundled Android ARM64/x86_64 Go IDE Server (`libcodepulse_bridge.so`)
/// packaged directly inside CodePulse Studio's APK via `MethodChannel`.
class LocalEngineService {
  static const _channel = MethodChannel('com.codepulse.studio/engine');

  Future<LocalEngineStatus> getStatus() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'getEngineStatus',
      );
      if (raw == null) return const LocalEngineStatus();
      return LocalEngineStatus.fromMap(raw);
    } on MissingPluginException {
      return const LocalEngineStatus(
        error: 'Native Go Engine channel available on Android builds only.',
      );
    } catch (e) {
      return LocalEngineStatus(error: e.toString());
    }
  }

  Future<LocalEngineStatus> startEngine({
    int port = 41925,
    String? workspaceDir,
    bool enableHub = false,
    bool enableClaude = true,
    bool enableOpencode = true,
    bool enableCodex = true,
    bool restartIfRunning = false,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        restartIfRunning ? 'restartEngine' : 'startEngine',
        {
          'port': port,
          if (workspaceDir != null) 'workspaceDir': workspaceDir,
          'enableHub': enableHub,
          'enableClaude': enableClaude,
          'enableOpencode': enableOpencode,
          'enableCodex': enableCodex,
        },
      );
      if (raw == null) return const LocalEngineStatus();
      return LocalEngineStatus.fromMap(raw);
    } on MissingPluginException {
      return const LocalEngineStatus(
        error: 'Native Go Engine channel available on Android builds only.',
      );
    } catch (e) {
      return LocalEngineStatus(error: e.toString());
    }
  }

  Future<LocalEngineStatus> stopEngine() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>(
        'stopEngine',
      );
      if (raw == null) return const LocalEngineStatus();
      return LocalEngineStatus.fromMap(raw);
    } on MissingPluginException {
      return const LocalEngineStatus();
    } catch (e) {
      return LocalEngineStatus(error: e.toString());
    }
  }
}
