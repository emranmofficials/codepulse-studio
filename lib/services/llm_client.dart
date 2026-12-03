import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/agent_models.dart';
import '../models/provider_models.dart';
import 'network_inspector.dart';
import 'tool_json_repairer.dart';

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
/// Google Gemini API (streaming & native functionCall/functionResponse),
/// and Anthropic Messages API (streaming & native tool_use/tool_result + Vision).
class LlmClient {
  LlmClient({
    http.Client? httpClient,
    NetworkInspectorService? inspector,
  })  : _http = httpClient ?? http.Client(),
        _inspector = inspector;

  final http.Client _http;
  final NetworkInspectorService? _inspector;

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
    final sw = Stopwatch()..start();
    final endpointPath = switch (provider.apiFormat) {
      ApiFormat.gemini => '/models/${provider.selectedModel}:streamGenerateContent',
      ApiFormat.anthropic => '/messages',
      ApiFormat.openAiChat => '/chat/completions',
    };
    final fullUrl =
        '${provider.baseUrl.replaceAll(RegExp(r'/+$'), '')}$endpointPath';
    try {
      final res = switch (provider.apiFormat) {
        ApiFormat.gemini => await _callGemini(
            provider: provider,
            apiKey: apiKey,
            systemPrompt: systemPrompt,
            messages: messages,
            tools: tools,
            onDelta: onDelta,
            isCancelled: isCancelled,
          ),
        ApiFormat.anthropic => await _callAnthropic(
            provider: provider,
            apiKey: apiKey,
            systemPrompt: systemPrompt,
            messages: messages,
            tools: tools,
            onDelta: onDelta,
            isCancelled: isCancelled,
          ),
        ApiFormat.openAiChat => await _callOpenAi(
            provider: provider,
            apiKey: apiKey,
            systemPrompt: systemPrompt,
            messages: messages,
            tools: tools,
            onDelta: onDelta,
            isCancelled: isCancelled,
          ),
      };
      sw.stop();
      _inspector?.record(
        source: 'LLM',
        method: 'POST',
        url: fullUrl,
        statusCode: 200,
        durationMs: sw.elapsedMilliseconds,
        headers: _buildHeaders(provider, apiKey),
        requestBody:
            'model=${provider.selectedModel} turns=${messages.length} tools=${tools.length}',
        responseBody:
            'finish=${res.finishReason} in=${res.promptTokens} out=${res.completionTokens} toolCalls=${res.toolCalls.length}\n${res.content}',
      );
      return res;
    } catch (e) {
      sw.stop();
      _inspector?.record(
        source: 'LLM',
        method: 'POST',
        url: fullUrl,
        durationMs: sw.elapsedMilliseconds,
        headers: _buildHeaders(provider, apiKey),
        requestBody:
            'model=${provider.selectedModel} turns=${messages.length} tools=${tools.length}',
        error: e.toString(),
      );
      rethrow;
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

  /// Converts OpenAI-style conversation turns into Gemini `contents` with
  /// native `functionCall`, `functionResponse`, and `inline_data` vision parts.
  static List<Map<String, Object?>> buildGeminiContents(
    List<Map<String, Object?>> messages,
  ) {
    final contents = <Map<String, Object?>>[];

    void appendTurn(String role, List<Map<String, Object?>> parts) {
      if (parts.isEmpty) return;
      if (contents.isNotEmpty && contents.last['role'] == role) {
        final existing = contents.last['parts'] as List<Map<String, Object?>>;
        existing.addAll(parts);
      } else {
        contents.add({'role': role, 'parts': List<Map<String, Object?>>.from(parts)});
      }
    }

    for (final msg in messages) {
      final roleRaw = msg['role'] as String? ?? 'user';

      if (roleRaw == 'tool') {
        final fnName = (msg['name'] as String?) ?? 'tool';
        final resultText = (msg['content'] as String?) ?? '';
        appendTurn('user', [
          {
            'functionResponse': {
              'name': fnName,
              'response': {'result': resultText},
            },
          },
        ]);
        continue;
      }

      if (roleRaw == 'assistant') {
        final parts = <Map<String, Object?>>[];
        final rawContent = msg['content'];
        if (rawContent is String && rawContent.isNotEmpty) {
          parts.add({'text': rawContent});
        }
        final toolCalls = msg['tool_calls'];
        if (toolCalls is List) {
          for (final tc in toolCalls.whereType<Map>()) {
            final fn = tc['function'];
            if (fn is Map) {
              final name = (fn['name'] as String?) ?? '';
              final argsRaw = (fn['arguments'] as String?) ?? '{}';
              final argsMap = ToolJsonRepairer.parseOrRepair(argsRaw);
              parts.add({
                'functionCall': {
                  'name': name,
                  'args': argsMap,
                },
              });
            }
          }
        }
        appendTurn('model', parts);
        continue;
      }

      // User turn (text + optional image_url parts)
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
      appendTurn('user', parts);
    }

    return contents;
  }

  Future<LlmResponse> _callGemini({
    required AiProviderConfig provider,
    required String? apiKey,
    required String systemPrompt,
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    void Function(LlmStreamDelta delta)? onDelta,
    bool Function()? isCancelled,
  }) async {
    final base = provider.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final model = provider.selectedModel.isNotEmpty
        ? provider.selectedModel
        : 'gemini-2.5-flash';
    final contents = buildGeminiContents(messages);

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

    if (!provider.supportsStreaming) {
      final keyParam = apiKey != null && apiKey.isNotEmpty ? '?key=$apiKey' : '';
      final uri = Uri.parse('$base/models/$model:generateContent$keyParam');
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
      return _parseGeminiChunk(
        jsonDecode(res.body) as Map<String, dynamic>,
        onDelta: onDelta,
      );
    }

    final keySuffix = apiKey != null && apiKey.isNotEmpty ? '&key=$apiKey' : '';
    final uri = Uri.parse('$base/models/$model:streamGenerateContent?alt=sse$keySuffix');
    final req = http.Request('POST', uri);
    req.headers['Content-Type'] = 'application/json';
    req.body = jsonEncode(body);

    final streamed = await _http.send(req).timeout(const Duration(seconds: 90));
    if (streamed.statusCode >= 300) {
      final errBody = await streamed.stream.bytesToString();
      throw Exception('Gemini HTTP ${streamed.statusCode}: $errBody');
    }

    final textBuf = StringBuffer();
    final toolCalls = <LlmToolCall>[];
    var finishReason = 'STOP';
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
      if (data.isEmpty || data == '[DONE]') continue;

      Map<String, dynamic> chunk;
      try {
        chunk = jsonDecode(data) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }

      final parsed = _parseGeminiChunk(
        chunk,
        toolStartIndex: toolCalls.length,
        onDelta: onDelta,
      );
      if (parsed.content.isNotEmpty) textBuf.write(parsed.content);
      if (parsed.toolCalls.isNotEmpty) toolCalls.addAll(parsed.toolCalls);
      if (parsed.finishReason.isNotEmpty) finishReason = parsed.finishReason;
      if (parsed.promptTokens > 0) promptTokens = parsed.promptTokens;
      if (parsed.completionTokens > 0) {
        completionTokens = parsed.completionTokens;
      }
    }

    return LlmResponse(
      content: textBuf.toString(),
      toolCalls: toolCalls,
      finishReason: finishReason,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
    );
  }

  LlmResponse _parseGeminiChunk(
    Map<String, dynamic> map, {
    int toolStartIndex = 0,
    void Function(LlmStreamDelta delta)? onDelta,
  }) {
    final candidates = (map['candidates'] as List<dynamic>?) ?? const [];
    final usage = map['usageMetadata'] as Map<String, dynamic>?;
    final promptTokens = (usage?['promptTokenCount'] as num?)?.toInt() ?? 0;
    final completionTokens =
        (usage?['candidatesTokenCount'] as num?)?.toInt() ?? 0;

    if (candidates.isEmpty) {
      return LlmResponse(
        content: '',
        promptTokens: promptTokens,
        completionTokens: completionTokens,
      );
    }

    final cand = candidates.first as Map<String, dynamic>;
    final parts =
        ((cand['content'] as Map?)?['parts'] as List<dynamic>?) ?? const [];
    final textBuf = StringBuffer();
    final toolCalls = <LlmToolCall>[];
    var idx = toolStartIndex;

    for (final p in parts.whereType<Map>()) {
      if (p['text'] is String) {
        final t = p['text'] as String;
        textBuf.write(t);
        onDelta?.call(LlmStreamDelta(textDelta: t));
      } else if (p['functionCall'] is Map) {
        final fc = Map<String, dynamic>.from(p['functionCall'] as Map);
        final fnName = (fc['name'] as String?) ?? '';
        final argsJson = jsonEncode(fc['args'] ?? const {});
        onDelta?.call(
          LlmStreamDelta(activeToolName: fnName, toolArgsSoFar: argsJson),
        );
        toolCalls.add(
          LlmToolCall(
            id: 'gemini_call_${idx++}',
            name: fnName,
            rawArguments: argsJson,
          ),
        );
      }
    }

    return LlmResponse(
      content: textBuf.toString(),
      toolCalls: toolCalls,
      finishReason: (cand['finishReason'] as String?) ?? 'STOP',
      promptTokens: promptTokens,
      completionTokens: completionTokens,
    );
  }

  /// Converts OpenAI-style turns into Anthropic Messages format with native
  /// `tool_use`, `tool_result`, and base64 `image` blocks, merging adjacent same-role turns.
  static List<Map<String, Object?>> buildAnthropicMessages(
    List<Map<String, Object?>> messages,
  ) {
    final out = <Map<String, Object?>>[];

    void appendTurn(String role, List<Map<String, Object?>> blocks) {
      if (blocks.isEmpty) return;
      if (out.isNotEmpty && out.last['role'] == role) {
        final existing = out.last['content'] as List<Map<String, Object?>>;
        existing.addAll(blocks);
      } else {
        out.add({'role': role, 'content': List<Map<String, Object?>>.from(blocks)});
      }
    }

    for (final m in messages) {
      final roleRaw = (m['role'] as String?) ?? 'user';

      if (roleRaw == 'tool') {
        appendTurn('user', [
          {
            'type': 'tool_result',
            'tool_use_id': (m['tool_call_id'] as String?) ?? 'tool_call',
            'content': (m['content'] as String?) ?? '',
          },
        ]);
        continue;
      }

      if (roleRaw == 'assistant') {
        final blocks = <Map<String, Object?>>[];
        final text = m['content'];
        if (text is String && text.isNotEmpty) {
          blocks.add({'type': 'text', 'text': text});
        }
        final toolCalls = m['tool_calls'];
        if (toolCalls is List) {
          for (final tc in toolCalls.whereType<Map>()) {
            final fn = tc['function'];
            if (fn is Map) {
              blocks.add({
                'type': 'tool_use',
                'id': (tc['id'] as String?) ?? 'tool_${blocks.length}',
                'name': (fn['name'] as String?) ?? '',
                'input': ToolJsonRepairer.parseOrRepair(
                  (fn['arguments'] as String?) ?? '{}',
                ),
              });
            }
          }
        }
        appendTurn('assistant', blocks);
        continue;
      }

      // User turn (string or OpenAI multimodal list)
      final rawContent = m['content'];
      final blocks = <Map<String, Object?>>[];
      if (rawContent is String && rawContent.isNotEmpty) {
        blocks.add({'type': 'text', 'text': rawContent});
      } else if (rawContent is List) {
        for (final item in rawContent.whereType<Map>()) {
          if (item['type'] == 'text') {
            blocks.add({'type': 'text', 'text': item['text']});
          } else if (item['type'] == 'image_url') {
            final url = (item['image_url'] as Map)['url'] as String? ?? '';
            final match = RegExp(r'^data:([^;]+);base64,(.+)$').firstMatch(url);
            if (match != null) {
              blocks.add({
                'type': 'image',
                'source': {
                  'type': 'base64',
                  'media_type': match.group(1),
                  'data': match.group(2),
                },
              });
            }
          }
        }
      }
      appendTurn('user', blocks);
    }

    return out;
  }

  Future<LlmResponse> _callAnthropic({
    required AiProviderConfig provider,
    required String? apiKey,
    required String systemPrompt,
    required List<Map<String, Object?>> messages,
    required List<Map<String, Object?>> tools,
    void Function(LlmStreamDelta delta)? onDelta,
    bool Function()? isCancelled,
  }) async {
    final base = provider.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/messages');
    final model = provider.selectedModel.isNotEmpty
        ? provider.selectedModel
        : 'claude-sonnet-4-20250514';

    final anthropicMsgs = buildAnthropicMessages(messages);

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
      'stream': provider.supportsStreaming,
      'system': systemPrompt,
      'messages': anthropicMsgs,
      if (provider.supportsToolCalling && anthropicTools.isNotEmpty)
        'tools': anthropicTools,
    };

    final headers = _buildHeaders(provider, apiKey, extra: {
      'anthropic-version': '2023-06-01',
    });

    if (!provider.supportsStreaming) {
      final res = await _http
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(const Duration(seconds: 120));
      if (res.statusCode >= 300) {
        throw Exception('Anthropic HTTP ${res.statusCode}: ${res.body}');
      }
      final map = jsonDecode(res.body) as Map<String, dynamic>;
      final blocks = (map['content'] as List<dynamic>?) ?? const [];
      final textBuf = StringBuffer();
      final thinkingBuf = StringBuffer();
      final calls = <LlmToolCall>[];
      for (final b in blocks.whereType<Map>()) {
        if (b['type'] == 'text') {
          final t = (b['text'] as String?) ?? '';
          textBuf.write(t);
          onDelta?.call(LlmStreamDelta(textDelta: t));
        } else if (b['type'] == 'thinking') {
          final th = (b['thinking'] as String?) ?? '';
          thinkingBuf.write(th);
          onDelta?.call(LlmStreamDelta(thinkingDelta: th));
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
        thinking: thinkingBuf.toString(),
        toolCalls: calls,
        finishReason: (map['stop_reason'] as String?) ?? 'end_turn',
        promptTokens: (usage?['input_tokens'] as num?)?.toInt() ?? 0,
        completionTokens: (usage?['output_tokens'] as num?)?.toInt() ?? 0,
      );
    }

    // Anthropic SSE streaming
    final req = http.Request('POST', uri);
    req.headers.addAll(headers);
    req.body = jsonEncode(body);

    final streamed = await _http.send(req).timeout(const Duration(seconds: 90));
    if (streamed.statusCode >= 300) {
      final errBody = await streamed.stream.bytesToString();
      throw Exception('Anthropic HTTP ${streamed.statusCode}: $errBody');
    }

    final textBuf = StringBuffer();
    final thinkingBuf = StringBuffer();
    final toolBlocks = <int, ({String id, String name, StringBuffer args})>{};
    var finishReason = 'end_turn';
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
      if (data.isEmpty || data == '[DONE]') continue;

      Map<String, dynamic> event;
      try {
        event = jsonDecode(data) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }

      final type = event['type'] as String?;
      if (type == 'message_start') {
        final msg = event['message'] as Map<String, dynamic>?;
        final usage = msg?['usage'] as Map<String, dynamic>?;
        promptTokens = (usage?['input_tokens'] as num?)?.toInt() ?? promptTokens;
      } else if (type == 'content_block_start') {
        final idx = (event['index'] as num?)?.toInt() ?? 0;
        final block = event['content_block'] as Map<String, dynamic>?;
        if (block != null && block['type'] == 'tool_use') {
          toolBlocks[idx] = (
            id: (block['id'] as String?) ?? 'tool_$idx',
            name: (block['name'] as String?) ?? '',
            args: StringBuffer(),
          );
        }
      } else if (type == 'content_block_delta') {
        final idx = (event['index'] as num?)?.toInt() ?? 0;
        final delta = event['delta'] as Map<String, dynamic>?;
        if (delta == null) continue;
        final deltaType = delta['type'] as String?;
        if (deltaType == 'text_delta') {
          final t = (delta['text'] as String?) ?? '';
          textBuf.write(t);
          onDelta?.call(LlmStreamDelta(textDelta: t));
        } else if (deltaType == 'thinking_delta') {
          final th = (delta['thinking'] as String?) ?? '';
          thinkingBuf.write(th);
          onDelta?.call(LlmStreamDelta(thinkingDelta: th));
        } else if (deltaType == 'input_json_delta') {
          final partial = (delta['partial_json'] as String?) ?? '';
          final existing = toolBlocks[idx];
          if (existing != null) {
            existing.args.write(partial);
            onDelta?.call(
              LlmStreamDelta(
                activeToolName: existing.name,
                toolArgsSoFar: existing.args.toString(),
              ),
            );
          }
        }
      } else if (type == 'message_delta') {
        final delta = event['delta'] as Map<String, dynamic>?;
        if (delta?['stop_reason'] is String) {
          finishReason = delta!['stop_reason'] as String;
        }
        final usage = event['usage'] as Map<String, dynamic>?;
        completionTokens =
            (usage?['output_tokens'] as num?)?.toInt() ?? completionTokens;
      } else if (type == 'message_stop') {
        break;
      }
    }

    final sortedIdx = toolBlocks.keys.toList()..sort();
    final calls = sortedIdx.map((idx) {
      final tb = toolBlocks[idx]!;
      return LlmToolCall(
        id: tb.id,
        name: tb.name,
        rawArguments: tb.args.isEmpty ? '{}' : tb.args.toString(),
      );
    }).toList();

    return LlmResponse(
      content: textBuf.toString(),
      thinking: thinkingBuf.toString(),
      toolCalls: calls,
      finishReason: finishReason,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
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
