import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/feature_models.dart';

/// Captures outgoing HTTP/API/MCP/Bridge calls with automatic credential masking
/// so developers can inspect traffic like AntiGem's Floating Network Inspector.
class NetworkInspectorService {
  NetworkInspectorService();

  static const _uuid = Uuid();
  static const int maxEntries = 200;

  bool enabled = true;
  final ValueNotifier<List<NetworkLogEntry>> entriesNotifier =
      ValueNotifier<List<NetworkLogEntry>>(const []);

  List<NetworkLogEntry> get entries => entriesNotifier.value;

  void setEnabled(bool value) {
    enabled = value;
  }

  void clear() {
    entriesNotifier.value = const [];
  }

  void record({
    required String source,
    required String method,
    required String url,
    int? statusCode,
    required int durationMs,
    Map<String, String> headers = const {},
    String requestBody = '',
    String responseBody = '',
    String? error,
  }) {
    if (!enabled) return;

    final redactedUrl = redactUrl(url);
    final redactedHeaders = redactHeaders(headers);
    final entry = NetworkLogEntry(
      id: _uuid.v4(),
      timestamp: DateTime.now(),
      source: source,
      method: method.toUpperCase(),
      url: redactedUrl,
      statusCode: statusCode,
      durationMs: durationMs,
      requestHeaders: redactedHeaders,
      requestPreview: _truncate(requestBody, 2400),
      responsePreview: _truncate(responseBody, 3200),
      error: error,
    );

    final next = [entry, ...entriesNotifier.value];
    entriesNotifier.value = next.length > maxEntries
        ? next.sublist(0, maxEntries)
        : next;
  }

  static String redactUrl(String rawUrl) {
    return rawUrl.replaceAllMapped(
      RegExp(
        r'([?&](?:key|api_key|token|access_token)=)[^&]+',
        caseSensitive: false,
      ),
      (m) => '${m.group(1)}***',
    );
  }

  static Map<String, String> redactHeaders(Map<String, String> headers) {
    final out = <String, String>{};
    headers.forEach((k, v) {
      final lower = k.toLowerCase();
      if (lower == 'authorization' ||
          lower == 'x-api-key' ||
          lower == 'x-goog-api-key' ||
          lower.contains('secret') ||
          lower.contains('token') ||
          (lower.startsWith('x-ag') && lower.endsWith('_9qx'))) {
        out[k] = v.length <= 8 ? '***' : '${v.substring(0, 6)}…***';
      } else {
        out[k] = v;
      }
    });
    return out;
  }

  static String _truncate(String s, int maxLen) {
    if (s.length <= maxLen) return s;
    return '${s.substring(0, maxLen)}\n… [${s.length - maxLen} chars truncated]';
  }
}
