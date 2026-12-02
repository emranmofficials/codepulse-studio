import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/agent_models.dart';
import '../models/provider_models.dart';

class LlmToolCall {
  const LlmToolCall({
    required this.id,
    required this.name,
    required this.rawArguments,
  });

  final String id;
  final String name;
  final String rawArguments;
}

class LlmResponse {
  const LlmResponse({
    required this.content,
    this.thinking = '',
    this.toolCalls = const [],
    this.finishReason = 'stop',
    this.promptTokens = 0,
    this.completionTokens = 0,
  });

  final String content;
  final String thinking;
  final List<LlmToolCall> toolCalls;
  final String finishReason;
  final int promptTokens;
  final int completionTokens;
}

class LlmStreamDelta {
  const LlmStreamDelta({
    this.textDelta = '',
    this.thinkingDelta = '',
    this.activeToolName,
    this.toolArgsSoFar = '',
  });

  final String textDelta;
  final String thinkingDelta;
  final String? activeToolName;
  final String toolArgsSoFar;
}

/// Unified LLM HTTP/SSE client supporting OpenAI Chat Completions,
/// Google Gemini API, and Anthropic Messages API.
class LlmClient {
  LlmClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;

  Future<({bool ok, String message})> testConnection({
    required AiProviderConfig provider,
    String? apiKey,
  }) async {
    try {
      final models = await discoverModels(provider: provider, apiKey: apiKey);
      if (models.isNotEmpty) {
        return (
          ok: true,
          message: 'Connected (${models.length} models available)',
        );
      }
      return (ok: true, message: 'Endpoint reachable');
    } catch (e) {
      return (ok: false, message: e.toString());
    }
  }

  Future<List<String>> discoverModels({
    required AiProviderConfig provider,
    String? apiKey,
  }) async {
    final base = provider.baseUrl.replaceAll(RegExp(r'/+$'), '');

    if (provider.apiFormat == ApiFormat.gemini) {
      final uri = Uri.parse(
        '$base/models${apiKey != null && apiKey.isNotEmpty ? '?key=$apiKey' : ''}',
      );
      final res = await _http.get(uri).timeout(const Duration(seconds: 20));
      if (res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: ${res.body}');
      }
      final map = jsonDecode(res.body) as Map<String, dynamic>;
      final list = (map['models'] as List<dynamic>?) ?? const [];
      return list
          .whereType<Map>()
          .map((m) => (m['name'] as String? ?? '').replaceFirst('models/', ''))
          .where((id) => id.isNotEmpty)
          .toList();
    }

    if (provider.apiFormat == ApiFormat.anthropic) {
      final uri = Uri.parse('$base/models');
      final headers = _buildHeaders(provider, apiKey, extra: {
        'anthropic-version': '2023-06-01',
      });
      final res = await _http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 20));
      if (res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: ${res.body}');
      }
      final map = jsonDecode(res.body) as Map<String, dynamic>;
      final data = (map['data'] as List<dynamic>?) ?? const [];
      return data
          .whereType<Map>()
          .map((m) => (m['id'] as String?) ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
    }

    // OpenAI-compatible /models
    final uri = Uri.parse('$base/models');
    final headers = _buildHeaders(provider, apiKey);
    final res = await _http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }
    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final data = (map['data'] as List<dynamic>?) ?? const [];
    final ids = data
        .whereType<Map>()
        .map((m) => (m['id'] as String?) ?? '')
        .where((id) => id.isNotEmpty)
        .toList();
    ids.sort();
    return ids;
  }

  Future<LlmResponse> generate({
    required AiProviderConfig provider,
    required String? apiKey,
    required String systemPrompt,
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    void Function(LlmStreamDelta delta)? onDelta,
    bool Function()? isCancelled,
  }) async {
    switch (provider.apiFormat) {
      case ApiFormat.gemini:
        return _callGemini(
          provider: provider,
          apiKey: apiKey,
          systemPrompt: systemPrompt,
          messages: messages,
          tools: tools,
          onDelta: onDelta,
        );
      case ApiFormat.anthropic:
        return _callAnthropic(
          provider: provider,
          apiKey: apiKey,
          systemPrompt: systemPrompt,
          messages: messages,
          tools: tools,
          onDelta: onDelta,
        );
      case ApiFormat.openAiChat:
        return _callOpenAi(
          provider: provider,
          apiKey: apiKey,
          systemPrompt: systemPrompt,
          messages: messages,
          tools: tools,
          onDelta: onDelta,
          isCancelled: isCancelled,
        );
    }
  }

  Future<LlmResponse> _callOpenAi({
    required AiProviderConfig provider,
    required String? apiKey,
    required String systemPrompt,
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    void Function(LlmStreamDelta delta)? onDelta,
    bool Function()? isCancelled,
  }) async {
    final base = provider.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/chat/completions');
    final model = provider.selectedModel.isNotEmpty
        ? provider.selectedModel
        : (provider.allModels.isNotEmpty ? provider.allModels.first : 'gpt-4o-mini');

    final payload = <String, Object?>{
      'model': model,
      'stream': provider.supportsStreaming,
      'messages': [
        {'role': 'system', 'content': systemPrompt},
        ...messages,
      ],
      if (provider.supportsToolCalling && tools.isNotEmpty) 'tools': tools,
      if (provider.supportsToolCalling && tools.isNotEmpty) 'tool_choice': 'auto',
    };

    final headers = _buildHeaders(provider, apiKey);

    if (!provider.supportsStreaming) {
      final res = await _http
          .post(uri, headers: headers, body: jsonEncode(payload))
          .timeout(const Duration(seconds: 120));
      if (res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: ${res.body}');
      }
      final map = jsonDecode(res.body) as Map<String, dynamic>;
      final choice = (map['choices'] as List).first as Map<String, dynamic>;
      final msg = choice['message'] as Map<String, dynamic>;
      final usage = map['usage'] as Map<String, dynamic>?;
      final rawToolCalls = (msg['tool_calls'] as List<dynamic>?) ?? const [];
      return LlmResponse(
        content: (msg['content'] as String?) ?? '',
        thinking: (msg['reasoning_content'] as String?) ?? '',
        finishReason: (choice['finish_reason'] as String?) ?? 'stop',
        promptTokens: (usage?['prompt_tokens'] as num?)?.toInt() ?? 0,
        completionTokens: (usage?['completion_tokens'] as num?)?.toInt() ?? 0,
        toolCalls: rawToolCalls.whereType<Map>().map((tc) {
          final fn = Map<String, dynamic>.from(tc['function'] as Map);
          return LlmToolCall(
            id: (tc['id'] as String?) ?? 'call_${DateTime.now().microsecondsSinceEpoch}',
            name: (fn['name'] as String?) ?? '',
            rawArguments: (fn['arguments'] as String?) ?? '{}',
          );
        }).toList(),
      );
    }

    final req = http.Request('POST', uri);
    req.headers.addAll(headers);
    req.body = jsonEncode(payload);

    final streamed = await _http.send(req).timeout(const Duration(seconds: 90));
    if (streamed.statusCode >= 300) {
      final errBody = await streamed.stream.bytesToString();
      throw Exception('HTTP ${streamed.statusCode}: $errBody');
    }

    final contentBuf = StringBuffer();
    final thinkingBuf = StringBuffer();
    final toolBuffers = <int, ({String id, String name, StringBuffer args})>{};
    var finishReason = 'stop';
    var promptTokens = 0;
    var completionTokens = 0;

    final lineStream = streamed.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    await for (final line in lineStream) {
      if (isCancelled != null && isCancelled()) {
        throw Exception('Cancelled by user');
      }
      final trimmed = line.trim();
      if (!trimmed.startsWith('data:')) continue;
      final data = trimmed.substring(5).trim();
      if (data == '[DONE]') break;
      if (data.isEmpty) continue;

      Map<String, dynamic> chunk;
      try {
        chunk = jsonDecode(data) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }

      final usage = chunk['usage'] as Map<String, dynamic>?;
      if (usage != null) {
        promptTokens = (usage['prompt_tokens'] as num?)?.toInt() ?? promptTokens;
        completionTokens =
            (usage['completion_tokens'] as num?)?.toInt() ?? completionTokens;
      }

      final choices = chunk['choices'] as List<dynamic>?;
      if (choices == null || choices.isEmpty) continue;
      final first = choices.first as Map<String, dynamic>;
      if (first['finish_reason'] is String) {
        finishReason = first['finish_reason'] as String;
      }

      final delta = first['delta'] as Map<String, dynamic>?;
      if (delta == null) continue;

      final textPart = (delta['content'] as String?) ?? '';
      final reasonPart = (delta['reasoning_content'] as String?) ?? '';

      if (textPart.isNotEmpty) contentBuf.write(textPart);
      if (reasonPart.isNotEmpty) thinkingBuf.write(reasonPart);

      String? activeToolName;
      var activeToolArgs = '';

      final toolDeltas = delta['tool_calls'] as List<dynamic>?;
      if (toolDeltas != null) {
        for (final td in toolDeltas.whereType<Map>()) {
          final idx = (td['index'] as num?)?.toInt() ?? 0;
          final existing = toolBuffers[idx] ??
              (
                id: (td['id'] as String?) ?? 'call_$idx',
                name: '',
                args: StringBuffer(),
              );
          final fn = td['function'] as Map?;
          final newName = (fn?['name'] as String?) ?? existing.name;
          final argChunk = (fn?['arguments'] as String?) ?? '';
          existing.args.write(argChunk);
          toolBuffers[idx] = (
            id: (td['id'] as String?) ?? existing.id,
            name: newName.isNotEmpty ? newName : existing.name,
            args: existing.args,
          );
          activeToolName = toolBuffers[idx]!.name;
          activeToolArgs = toolBuffers[idx]!.args.toString();
        }
      }

      if (textPart.isNotEmpty ||
          reasonPart.isNotEmpty ||
          activeToolName != null) {
        onDelta?.call(
          LlmStreamDelta(
            textDelta: textPart,
            thinkingDelta: reasonPart,
            activeToolName: activeToolName,
            toolArgsSoFar: activeToolArgs,
          ),
        );
      }
    }

    final sortedKeys = toolBuffers.keys.toList()..sort();
    final calls = sortedKeys.map((k) {
      final entry = toolBuffers[k]!;
      return LlmToolCall(
        id: entry.id,
        name: entry.name,
        rawArguments: entry.args.toString(),
      );
    }).toList();

    return LlmResponse(
      content: contentBuf.toString(),
      thinking: thinkingBuf.toString(),
      toolCalls: calls,
      finishReason: finishReason,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
    );
  }

  Future<LlmResponse> _callGemini({
    required AiProviderConfig provider,
    required String? apiKey,
    required String systemPrompt,
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    void Function(LlmStreamDelta delta)? onDelta,
  }) async {
    final base = provider.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final model = provider.selectedModel.isNotEmpty
        ? provider.selectedModel
        : 'gemini-2.5-flash';
    final keyParam = apiKey != null && apiKey.isNotEmpty ? '?key=$apiKey' : '';
    final uri = Uri.parse('$base/models/$model:generateContent$keyParam');

    final contents = <Map<String, Object?>>[];
    for (final msg in messages) {
      final role = msg['role'] == 'assistant' ? 'model' : 'user';
      final rawContent = msg['content'];
      final parts = <Map<String, Object?>>[];
      if (rawContent is String && rawContent.isNotEmpty) {
        parts.add({'text': rawContent});
      } else if (rawContent is List) {
        for (final item in rawContent.whereType<Map>()) {
          if (item['type'] == 'text') {
            parts.add({'text': item['text']});
          } else if (item['type'] == 'image_url') {
            final url = (item['image_url'] as Map)['url'] as String? ?? '';
            final match = RegExp(r'^data:([^;]+);base64,(.+)$').firstMatch(url);
            if (match != null) {
              parts.add({
                'inline_data': {
                  'mime_type': match.group(1),
                  'data': match.group(2),
                },
              });
            }
          }
        }
      }
      if (msg['role'] == 'tool') {
        parts.add({
          'text': '[Tool Result (${msg['name'] ?? 'tool'})]: ${msg['content']}',
        });
      }
      if (parts.isNotEmpty) {
        contents.add({'role': role, 'parts': parts});
      }
    }

    final fnDecls = tools.map((t) {
      final fn = Map<String, Object?>.from(t['function'] as Map);
      return {
        'name': fn['name'],
        'description': fn['description'],
        'parameters': fn['parameters'],
      };
    }).toList();

    final body = <String, Object?>{
      'system_instruction': {
        'parts': [
          {'text': systemPrompt}
        ],
      },
      'contents': contents,
      if (provider.supportsToolCalling && fnDecls.isNotEmpty)
        'tools': [
          {'function_declarations': fnDecls}
        ],
    };

    final res = await _http
        .post(
          uri,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 120));

    if (res.statusCode >= 300) {
      throw Exception('Gemini HTTP ${res.statusCode}: ${res.body}');
    }

    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final candidates = (map['candidates'] as List<dynamic>?) ?? const [];
    if (candidates.isEmpty) {
      return const LlmResponse(content: '');
    }
    final cand = candidates.first as Map<String, dynamic>;
    final parts = ((cand['content'] as Map?)?['parts'] as List<dynamic>?) ?? const [];
    final textBuf = StringBuffer();
    final toolCalls = <LlmToolCall>[];
    var idx = 0;

    for (final p in parts.whereType<Map>()) {
      if (p['text'] is String) {
        final t = p['text'] as String;
        textBuf.write(t);
        onDelta?.call(LlmStreamDelta(textDelta: t));
      } else if (p['functionCall'] is Map) {
        final fc = Map<String, dynamic>.from(p['functionCall'] as Map);
        toolCalls.add(
          LlmToolCall(
            id: 'gemini_call_${idx++}',
            name: (fc['name'] as String?) ?? '',
            rawArguments: jsonEncode(fc['args'] ?? const {}),
          ),
        );
      }
    }

    final usage = map['usageMetadata'] as Map<String, dynamic>?;
    return LlmResponse(
      content: textBuf.toString(),
      toolCalls: toolCalls,
      finishReason: (cand['finishReason'] as String?) ?? 'STOP',
      promptTokens: (usage?['promptTokenCount'] as num?)?.toInt() ?? 0,
      completionTokens: (usage?['candidatesTokenCount'] as num?)?.toInt() ?? 0,
    );
  }

  Future<LlmResponse> _callAnthropic({
    required AiProviderConfig provider,
    required String? apiKey,
    required String systemPrompt,
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    void Function(LlmStreamDelta delta)? onDelta,
  }) async {
    final base = provider.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/messages');
    final model = provider.selectedModel.isNotEmpty
        ? provider.selectedModel
        : 'claude-sonnet-4-20250514';

    final anthropicMsgs = <Map<String, Object?>>[];
    for (final m in messages) {
      final role = m['role'] == 'assistant' ? 'assistant' : 'user';
      final content = m['role'] == 'tool'
          ? '[Tool Result (${m['name'] ?? 'tool'})]: ${m['content']}'
          : m['content'];
      anthropicMsgs.add({'role': role, 'content': content});
    }

    final anthropicTools = tools.map((t) {
      final fn = Map<String, Object?>.from(t['function'] as Map);
      return {
        'name': fn['name'],
        'description': fn['description'],
        'input_schema': fn['parameters'],
      };
    }).toList();

    final body = {
      'model': model,
      'max_tokens': 8192,
      'system': systemPrompt,
      'messages': anthropicMsgs,
      if (provider.supportsToolCalling && anthropicTools.isNotEmpty)
        'tools': anthropicTools,
    };

    final headers = _buildHeaders(provider, apiKey, extra: {
      'anthropic-version': '2023-06-01',
    });

    final res = await _http
        .post(uri, headers: headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 120));
    if (res.statusCode >= 300) {
      throw Exception('Anthropic HTTP ${res.statusCode}: ${res.body}');
    }
    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final blocks = (map['content'] as List<dynamic>?) ?? const [];
    final textBuf = StringBuffer();
    final calls = <LlmToolCall>[];
    for (final b in blocks.whereType<Map>()) {
      if (b['type'] == 'text') {
        final t = (b['text'] as String?) ?? '';
        textBuf.write(t);
        onDelta?.call(LlmStreamDelta(textDelta: t));
      } else if (b['type'] == 'tool_use') {
        calls.add(
          LlmToolCall(
            id: (b['id'] as String?) ?? 'tool_${calls.length}',
            name: (b['name'] as String?) ?? '',
            rawArguments: jsonEncode(b['input'] ?? const {}),
          ),
        );
      }
    }
    final usage = map['usage'] as Map<String, dynamic>?;
    return LlmResponse(
      content: textBuf.toString(),
      toolCalls: calls,
      finishReason: (map['stop_reason'] as String?) ?? 'end_turn',
      promptTokens: (usage?['input_tokens'] as num?)?.toInt() ?? 0,
      completionTokens: (usage?['output_tokens'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, String> _buildHeaders(
    AiProviderConfig provider,
    String? apiKey, {
    Map<String, String> extra = const {},
  }) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      ...extra,
    };
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      switch (provider.authType) {
        case AuthType.bearer:
          headers['Authorization'] = 'Bearer ${apiKey.trim()}';
        case AuthType.xApiKey:
          headers['x-api-key'] = apiKey.trim();
        case AuthType.queryKey:
        case AuthType.none:
          break;
      }
    }
    return headers;
  }

  static Map<String, Object?> buildUserTurn({
    required String prompt,
    required List<Attachment> attachments,
  }) {
    final hasImages = attachments.any((a) => a.isImage && a.base64Data != null);
    final textAttachments = attachments
        .where((a) => !a.isImage && a.textContent != null)
        .map((a) => '\n--- Attached File: ${a.name} ---\n${a.textContent}')
        .join('\n');

    final fullPrompt = '$prompt$textAttachments'.trim();

    if (!hasImages) {
      return {'role': 'user', 'content': fullPrompt};
    }

    final parts = <Map<String, Object?>>[
      {'type': 'text', 'text': fullPrompt},
      for (final img in attachments.where((a) => a.isImage && a.base64Data != null))
        {
          'type': 'image_url',
          'image_url': {
            'url': 'data:${img.mimeType};base64,${img.base64Data}',
          },
        },
    ];
    return {'role': 'user', 'content': parts};
  }
}
