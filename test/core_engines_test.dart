import 'package:flutter_test/flutter_test.dart';
import 'package:codepulse_studio/services/agent_runtime.dart';
import 'package:codepulse_studio/services/app_update_service.dart';
import 'package:codepulse_studio/services/llm_client.dart';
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

  group('LlmClient multi-turn adapters', () {
    final sampleTurns = <Map<String, Object?>>[
      {
        'role': 'user',
        'content': [
          {'type': 'text', 'text': 'Check this UI'},
          {
            'type': 'image_url',
            'image_url': {'url': 'data:image/png;base64,QUJD'},
          },
        ],
      },
      {
        'role': 'assistant',
        'content': '',
        'tool_calls': [
          {
            'id': 'call_1',
            'type': 'function',
            'function': {
              'name': 'read_file',
              'arguments': '{"path":"index.html"}',
            },
          },
        ],
      },
      {
        'role': 'tool',
        'tool_call_id': 'call_1',
        'name': 'read_file',
        'content': '<html></html>',
      },
    ];

    test('buildGeminiContents maps vision, functionCall, and functionResponse', () {
      final contents = LlmClient.buildGeminiContents(sampleTurns);
      expect(contents.length, 3);
      expect(contents[0]['role'], 'user');
      final userParts = contents[0]['parts'] as List;
      expect(userParts[1], contains('inline_data'));

      expect(contents[1]['role'], 'model');
      final modelParts = contents[1]['parts'] as List;
      expect((modelParts.first as Map)['functionCall'], isNotNull);

      expect(contents[2]['role'], 'user');
      final fnRespParts = contents[2]['parts'] as List;
      expect((fnRespParts.first as Map)['functionResponse'], isNotNull);
    });

    test('buildAnthropicMessages maps vision, tool_use, and tool_result', () {
      final msgs = LlmClient.buildAnthropicMessages(sampleTurns);
      expect(msgs.length, 3);
      final userBlocks = msgs[0]['content'] as List;
      expect((userBlocks[1] as Map)['type'], 'image');

      expect(msgs[1]['role'], 'assistant');
      final assistantBlocks = msgs[1]['content'] as List;
      expect((assistantBlocks[0] as Map)['type'], 'tool_use');

      expect(msgs[2]['role'], 'user');
      final toolBlocks = msgs[2]['content'] as List;
      expect((toolBlocks[0] as Map)['type'], 'tool_result');
      expect((toolBlocks[0] as Map)['tool_use_id'], 'call_1');
    });
  });

  group('AppUpdateService', () {
    const sampleJson = '''
    {
      "version_code": 2,
      "version_name": "1.1.0",
      "min_supported_version_code": 2,
      "changelog": ["Added OTA updater", "Improved streaming"],
      "is_critical": false,
      "beta": {
        "version_code": 3,
        "version_name": "1.2.0-beta.1",
        "changelog": ["Beta feature"]
      }
    }
    ''';

    test('parses newer stable update and enforces min_supported_version_code', () {
      final info = AppUpdateService.parseVersionJson(
        rawJson: sampleJson,
        currentVersionCode: 1,
        currentVersionName: '1.0.0',
        betaEnabled: false,
      );
      expect(info, isNotNull);
      expect(info!.versionCode, 2);
      expect(info.versionName, '1.1.0');
      expect(info.isBeta, isFalse);
      expect(info.isCritical, isTrue);
      expect(info.changelog.length, 2);
    });

    test('picks beta channel when betaEnabled is true and beta is newer', () {
      final info = AppUpdateService.parseVersionJson(
        rawJson: sampleJson,
        currentVersionCode: 2,
        currentVersionName: '1.1.0',
        betaEnabled: true,
      );
      expect(info, isNotNull);
      expect(info!.versionCode, 3);
      expect(info.versionName, '1.2.0-beta.1');
      expect(info.isBeta, isTrue);
    });

    test('returns null when already up to date', () {
      final info = AppUpdateService.parseVersionJson(
        rawJson: sampleJson,
        currentVersionCode: 2,
        currentVersionName: '1.1.0',
        betaEnabled: false,
      );
      expect(info, isNull);
    });
  });
}
