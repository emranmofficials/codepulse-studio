import 'dart:convert';

import 'package:http/http.dart' as http;

import 'network_inspector.dart';

class BridgeHealthResult {
  const BridgeHealthResult({
    required this.ok,
    required this.message,
    this.serverVersion,
    this.homeDir,
    this.gitAvailable,
    this.rawJson,
  });

  final bool ok;
  final String message;
  final String? serverVersion;
  final String? homeDir;
  final bool? gitAvailable;
  final Map<String, Object?>? rawJson;
}

/// HTTP client for both CodePulse Studio's built-in Go IDE Engine
/// (`127.0.0.1:<port>` with framed `x-ag..._9qx` token header) and external SSH-tunneled servers.
class BridgeClient {
  BridgeClient({http.Client? httpClient, NetworkInspectorService? inspector})
    : _http = httpClient ?? http.Client(),
      _inspector = inspector;

  final http.Client _http;
  final NetworkInspectorService? _inspector;

  String _cleanBase(String baseUrl) =>
      baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  static Map<String, String> buildHeaders({
    String? apiKey,
    String? customHeaderName,
  }) => {
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    if (customHeaderName != null && customHeaderName.trim().isNotEmpty)
      customHeaderName.trim(): '1',
    if (apiKey != null && apiKey.trim().isNotEmpty)
      'Authorization': 'Bearer ${apiKey.trim()}',
  };

  Future<BridgeHealthResult> checkHealth({
    required String baseUrl,
    String? apiKey,
    String? customHeaderName,
  }) async {
    final base = _cleanBase(baseUrl);
    if (base.isEmpty) {
      return const BridgeHealthResult(
        ok: false,
        message: 'Server URL is empty',
      );
    }

    final healthUri = Uri.parse('$base/api/health');
    final sw = Stopwatch()..start();
    try {
      final headers = buildHeaders(
        apiKey: apiKey,
        customHeaderName: customHeaderName,
      );
      final res = await _http
          .get(healthUri, headers: headers)
          .timeout(const Duration(seconds: 8));
      sw.stop();

      _inspector?.record(
        source: 'ENGINE',
        method: 'GET',
        url: healthUri.toString(),
        statusCode: res.statusCode,
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        responseBody: res.body,
      );

      if (res.statusCode < 200 || res.statusCode >= 300) {
        return BridgeHealthResult(
          ok: false,
          message: 'HTTP ${res.statusCode}: ${res.body}',
        );
      }

      Map<String, Object?>? parsed;
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map) {
          parsed = Map<String, Object?>.from(decoded);
        }
      } catch (_) {}

      String? version = parsed?['version']?.toString();
      String? homeDir = parsed?['home']?.toString();
      bool? gitAvailable;
      try {
        final infoUri = Uri.parse('$base/api/server/info');
        final infoSw = Stopwatch()..start();
        final infoRes = await _http
            .get(infoUri, headers: headers)
            .timeout(const Duration(seconds: 5));
        infoSw.stop();
        _inspector?.record(
          source: 'ENGINE',
          method: 'GET',
          url: infoUri.toString(),
          statusCode: infoRes.statusCode,
          durationMs: infoSw.elapsedMilliseconds,
          headers: headers,
          responseBody: infoRes.body,
        );
        if (infoRes.statusCode >= 200 && infoRes.statusCode < 300) {
          final infoMap = jsonDecode(infoRes.body);
          if (infoMap is Map) {
            version ??= infoMap['version']?.toString();
            homeDir ??=
                infoMap['homeDir']?.toString() ??
                infoMap['home_dir']?.toString();
            if (infoMap['git'] is bool) gitAvailable = infoMap['git'] as bool;
            parsed = {...?parsed, 'server_info': infoMap};
          }
        }
      } catch (_) {}

      return BridgeHealthResult(
        ok: true,
        message: version != null
            ? 'Go IDE Server online (v$version)'
            : 'Go IDE Server online (HTTP ${res.statusCode})',
        serverVersion: version,
        homeDir: homeDir,
        gitAvailable: gitAvailable,
        rawJson: parsed,
      );
    } catch (e) {
      sw.stop();
      _inspector?.record(
        source: 'ENGINE',
        method: 'GET',
        url: healthUri.toString(),
        durationMs: sw.elapsedMilliseconds,
        error: e.toString(),
      );
      return BridgeHealthResult(ok: false, message: 'Connection failed: $e');
    }
  }

  Future<Map<String, Object?>> getJson({
    required String baseUrl,
    required String path,
    String? apiKey,
    String? customHeaderName,
  }) async {
    final base = _cleanBase(baseUrl);
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$base$cleanPath');
    final headers = buildHeaders(
      apiKey: apiKey,
      customHeaderName: customHeaderName,
    );
    final sw = Stopwatch()..start();
    try {
      final res = await _http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 12));
      sw.stop();
      _inspector?.record(
        source: 'ENGINE',
        method: 'GET',
        url: uri.toString(),
        statusCode: res.statusCode,
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        responseBody: res.body,
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: ${res.body}');
      }
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        return Map<String, Object?>.from(decoded);
      }
      return {'data': decoded};
    } catch (e) {
      sw.stop();
      _inspector?.record(
        source: 'ENGINE',
        method: 'GET',
        url: uri.toString(),
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        error: e.toString(),
      );
      rethrow;
    }
  }

  Future<Map<String, Object?>> postJson({
    required String baseUrl,
    required String path,
    required Map<String, Object?> body,
    String? apiKey,
    String? customHeaderName,
  }) async {
    final base = _cleanBase(baseUrl);
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$base$cleanPath');
    final headers = buildHeaders(
      apiKey: apiKey,
      customHeaderName: customHeaderName,
    );
    final payload = jsonEncode(body);
    final sw = Stopwatch()..start();
    try {
      final res = await _http
          .post(uri, headers: headers, body: payload)
          .timeout(const Duration(seconds: 15));
      sw.stop();
      _inspector?.record(
        source: 'ENGINE',
        method: 'POST',
        url: uri.toString(),
        statusCode: res.statusCode,
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        requestBody: payload,
        responseBody: res.body,
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: ${res.body}');
      }
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        return Map<String, Object?>.from(decoded);
      }
      return {'data': decoded};
    } catch (e) {
      sw.stop();
      _inspector?.record(
        source: 'ENGINE',
        method: 'POST',
        url: uri.toString(),
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        requestBody: payload,
        error: e.toString(),
      );
      rethrow;
    }
  }

  static String buildSshTunnelCommand({
    required String sshUser,
    required String sshHost,
    int sshPort = 22,
    int localPort = 41925,
    int remotePort = 41925,
  }) {
    final userHost = sshUser.trim().isEmpty
        ? sshHost.trim()
        : '${sshUser.trim()}@${sshHost.trim()}';
    final portFlag = sshPort == 22 ? '' : ' -p $sshPort';
    return 'ssh -N -L $localPort:127.0.0.1:$remotePort$portFlag $userHost';
  }
}
