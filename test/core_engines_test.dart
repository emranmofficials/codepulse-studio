import 'package:flutter_test/flutter_test.dart';
import 'package:codepulse_studio/services/agent_runtime.dart';
import 'package:codepulse_studio/services/provider_catalog.dart';
import 'package:codepulse_studio/services/surgical_edit_engine.dart';
import 'package:codepulse_studio/services/tool_json_repairer.dart';

void main() {
  group('ProviderCatalog', () {
    test('contains 105+ built-in AI providers', () {
      expect(ProviderCatalog.builtInProviders.length, greaterThanOrEqualTo(105));
    });
  });

  group('ToolJsonRepairer', () {
    test('repairs truncated JSON and unescaped newlines', () {
      const raw = '```json\n{"path":"app.js","content":"line1\nline2';
      final parsed = ToolJsonRepairer.parseOrRepair(raw);
      expect(parsed['path'], 'app.js');
      expect(parsed['content'], contains('line1'));
    });

    test('strips trailing commas', () {
      const raw = '{"a": 1, "b": [1, 2,],}';
      final parsed = ToolJsonRepairer.parseOrRepair(raw);
      expect(parsed['a'], 1);
    });
  });

  group('SurgicalEditEngine', () {
    test('applies exact replacement and computes unified diff', () {
      const orig = 'const a = 1;\nconst b = 2;\n';
      final res = SurgicalEditEngine.applyEdit(
        originalContent: orig,
        target: 'const b = 2;',
        replacement: 'const b = 42;\nconst c = 3;',
        filePath: 'app.js',
      );
      expect(res.success, isTrue);
      expect(res.updatedContent, contains('const b = 42;'));
      expect(res.addedLines, 2);
      expect(res.removedLines, 1);
      expect(res.unifiedDiff, contains('+const b = 42;'));
    });

    test('falls back to line-trimmed matching', () {
      const orig = 'function hi() {\n    return 1;\n}\n';
      final res = SurgicalEditEngine.applyEdit(
        originalContent: orig,
        target: '  return 1;',
        replacement: '    return 99;',
      );
      expect(res.success, isTrue);
      expect(res.updatedContent, contains('return 99;'));
    });
  });

  group('IntentClassifier', () {
    test('classifies casual greetings as chat and build requests as coding', () {
      expect(IntentClassifier.classify('hi'), PromptIntent.chat);
      expect(
        IntentClassifier.classify('create index.html with dark navbar'),
        PromptIntent.coding,
      );
    });
  });
}
