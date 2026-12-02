import 'dart:convert';

/// Repairs truncated or slightly malformed JSON emitted by streaming LLMs
/// during tool calling (e.g., missing closing braces, trailing commas, or
/// unescaped newlines inside string literals).
class ToolJsonRepairer {
  ToolJsonRepairer._();

  static Map<String, Object?> parseOrRepair(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return <String, Object?>{};

    // Strip markdown ```json ... ``` fences if present.
    if (trimmed.startsWith('```')) {
      trimmed = trimmed
          .replaceFirst(RegExp(r'^```[a-zA-Z0-9_-]*\s*'), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }

    final direct = _tryDecodeMap(trimmed);
    if (direct != null) return direct;

    // 1. Escape literal newlines/tabs inside JSON strings & strip trailing commas.
    var repaired = _escapeRawControlCharsInStrings(trimmed);
    repaired = repaired.replaceAllMapped(
      RegExp(r',\s*([}\]])'),
      (m) => m.group(1)!,
    );

    final second = _tryDecodeMap(repaired);
    if (second != null) return second;

    // 2. Balance unclosed quotes and braces/brackets from truncated streams.
    repaired = _balanceJson(repaired);
    repaired = repaired.replaceAllMapped(
      RegExp(r',\s*([}\]])'),
      (m) => m.group(1)!,
    );

    final third = _tryDecodeMap(repaired);
    if (third != null) return third;

    return <String, Object?>{'_raw': raw};
  }

  static Map<String, Object?>? _tryDecodeMap(String candidate) {
    try {
      final decoded = jsonDecode(candidate);
      if (decoded is Map) {
        return Map<String, Object?>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  static String _escapeRawControlCharsInStrings(String input) {
    final buf = StringBuffer();
    var inString = false;
    var escaped = false;
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (escaped) {
        buf.write(ch);
        escaped = false;
        continue;
      }
      if (ch == r'\') {
        buf.write(ch);
        escaped = true;
        continue;
      }
      if (ch == '"') {
        inString = !inString;
        buf.write(ch);
        continue;
      }
      if (inString) {
        if (ch == '\n') {
          buf.write(r'\n');
          continue;
        }
        if (ch == '\r') {
          buf.write(r'\r');
          continue;
        }
        if (ch == '\t') {
          buf.write(r'\t');
          continue;
        }
      }
      buf.write(ch);
    }
    return buf.toString();
  }

  static String _balanceJson(String input) {
    final stack = <String>[];
    var inString = false;
    var escaped = false;
    final buf = StringBuffer(input);

    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch == r'\') {
        escaped = true;
        continue;
      }
      if (ch == '"') {
        inString = !inString;
        continue;
      }
      if (inString) continue;
      if (ch == '{') {
        stack.add('}');
      } else if (ch == '[') {
        stack.add(']');
      } else if ((ch == '}' || ch == ']') && stack.isNotEmpty) {
        stack.removeLast();
      }
    }

    if (inString) {
      buf.write('"');
    }
    while (stack.isNotEmpty) {
      buf.write(stack.removeLast());
    }
    return buf.toString();
  }
}
