import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/provider_models.dart';
import 'network_inspector.dart';

/// MCP (Model Context Protocol) client supporting Streamable HTTP SSE
/// and Legacy HTTP + SSE discovery & tool invocation.
class McpClient {
  McpClient({
    http.Client? httpClient,
    NetworkInspectorService? inspector,
  })  : _http = httpClient ?? http.Client(),
        _inspector = inspector;

  final http.Client _http;
  final NetworkInspectorService? _inspector;

  Future<List<McpToolDef>> discoverTools({
    required McpServerConfig server,
    String? bearerToken,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
      if (bearerToken != null && bearerToken.trim().isNotEmpty)
        'Authorization': 'Bearer ${bearerToken.trim()}',
    };

    // 1. JSON-RPC initialize
    await _postJsonRpc(
      endpointUrl: server.endpointUrl,
      headers: headers,
      method: 'initialize',
      params: {
        'protocolVersion': '2024-11-05',
        'capabilities': <String, Object?>{},
        'clientInfo': {'name': 'CodePulse Studio', 'version': '1.0.0'},
      },
      id: 1,
    );

    // 2. JSON-RPC tools/list
    final listRes = await _postJsonRpc(
      endpointUrl: server.endpointUrl,
      headers: headers,
      method: 'tools/list',
      params: <String, Object?>{},
      id: 2,
    );

    final result = listRes['result'];
    if (result is! Map || result['tools'] is! List) {
      return const [];
    }
    final toolsList = result['tools'] as List<dynamic>;
    return toolsList
        .whereType<Map>()
        .map((t) => McpToolDef.fromJson(Map<String, Object?>.from(t)))
        .where((t) => t.name.isNotEmpty)
        .toList();
  }

  Future<String> callTool({
    required McpServerConfig server,
    required String toolName,
    required Map<String, Object?> arguments,
    String? bearerToken,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
      if (bearerToken != null && bearerToken.trim().isNotEmpty)
        'Authorization': 'Bearer ${bearerToken.trim()}',
    };

    final res = await _postJsonRpc(
      endpointUrl: server.endpointUrl,
      headers: headers,
      method: 'tools/call',
      params: {
        'name': toolName,
        'arguments': arguments,
      },
      id: DateTime.now().millisecondsSinceEpoch,
    );

    if (res['error'] != null) {
      return 'MCP Error: ${jsonEncode(res['error'])}';
    }
    final result = res['result'];
    if (result is Map && result['content'] is List) {
      final parts = (result['content'] as List)
          .whereType<Map>()
          .map((c) => c['text']?.toString() ?? jsonEncode(c))
          .join('\n');
      return parts.isEmpty ? jsonEncode(result) : parts;
    }
    return jsonEncode(result ?? res);
  }

  Future<Map<String, Object?>> _postJsonRpc({
    required String endpointUrl,
    required Map<String, String> headers,
    required String method,
    required Map<String, Object?> params,
    required int id,
  }) async {
    final uri = Uri.parse(endpointUrl.trim());
    final body = jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params,
    });

    final sw = Stopwatch()..start();
    try {
      final response = await _http
          .post(uri, headers: headers, body: body)
          .timeout(const Duration(seconds: 20));
      sw.stop();
      _inspector?.record(
        source: 'MCP',
        method: 'POST',
        url: uri.toString(),
        statusCode: response.statusCode,
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        requestBody: body,
        responseBody: response.body,
      );

      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('MCP HTTP ${response.statusCode}: ${response.body}');
      }

      final raw = response.body.trim();
      if (raw.startsWith('{')) {
        return Map<String, Object?>.from(jsonDecode(raw) as Map);
      }

      // Parse SSE response payload (`data: {...}`)
      for (final line in raw.split('\n')) {
        final trimmed = line.trim();
        if (trimmed.startsWith('data:')) {
          final jsonPart = trimmed.substring(5).trim();
          if (jsonPart.startsWith('{')) {
            return Map<String, Object?>.from(jsonDecode(jsonPart) as Map);
          }
        }
      }
      throw Exception('Unparseable MCP response');
    } catch (e) {
      sw.stop();
      _inspector?.record(
        source: 'MCP',
        method: 'POST',
        url: uri.toString(),
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        requestBody: body,
        error: e.toString(),
      );
      rethrow;
    }
  }
}
