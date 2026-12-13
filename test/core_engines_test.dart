import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:codepulse_studio/core/theme/app_theme.dart';
import 'package:codepulse_studio/models/agent_models.dart';
import 'package:codepulse_studio/services/agent_runtime.dart';
import 'package:codepulse_studio/services/app_update_service.dart';
import 'package:codepulse_studio/services/bridge_client.dart';
import 'package:codepulse_studio/services/browser_helper.dart';
import 'package:codepulse_studio/services/cli_agents_service.dart';
import 'package:codepulse_studio/services/git_service.dart';
import 'package:codepulse_studio/services/github_service.dart';
import 'package:codepulse_studio/services/linux_env_service.dart';
import 'package:codepulse_studio/services/llm_client.dart';
import 'package:codepulse_studio/services/local_engine_service.dart';
import 'package:codepulse_studio/services/mini_app_manager.dart';
import 'package:codepulse_studio/services/network_inspector.dart';
import 'package:codepulse_studio/services/prompt_expander.dart';
import 'package:codepulse_studio/services/provider_catalog.dart';
import 'package:codepulse_studio/services/skills_manager.dart';
import 'package:codepulse_studio/services/surgical_edit_engine.dart';
import 'package:codepulse_studio/services/tmux_service.dart';
import 'package:codepulse_studio/services/tool_json_repairer.dart';

void main() {
  group('ProviderCatalog', () {
    test('contains 105+ built-in AI providers', () {
      expect(
        ProviderCatalog.builtInProviders.length,
        greaterThanOrEqualTo(105),
      );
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
    test(
      'classifies casual greetings as chat and build requests as coding',
      () {
        expect(IntentClassifier.classify('hi'), PromptIntent.chat);
        expect(
          IntentClassifier.classify('create index.html with dark navbar'),
          PromptIntent.coding,
        );
      },
    );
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

    test(
      'buildGeminiContents maps vision, functionCall, and functionResponse',
      () {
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
      },
    );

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

    test(
      'parses newer stable update and enforces min_supported_version_code',
      () {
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
      },
    );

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

  group('PromptExpander', () {
    test('matches slash prefixes and expands /plan and /remember', () {
      final matches = PromptExpander.matchPrefix('/re');
      expect(
        matches.map((m) => m.command),
        containsAll(['/review', '/refactor', '/remember']),
      );

      final planRes = PromptExpander.expand('/plan auth flow');
      expect(planRes.matchedCommand, '/plan');
      expect(planRes.suggestedMode, ExecutionMode.plan);
      expect(planRes.expandedPrompt, contains('auth flow'));

      final memRes = PromptExpander.expand(
        '/remember Always use Riverpod select()',
      );
      expect(memRes.memoryToSave, 'Always use Riverpod select()');
    });
  });

  group('ThemeStudio & Contrast', () {
    test('adjusts low contrast colors to meet minimum WCAG ratio', () {
      const darkBg = Color(0xFF141414);
      const tooDarkFg = Color(0xFF1F1F1F);
      final adjusted = AppTheme.readableColor(
        tooDarkFg,
        darkBg,
        minContrast: 3.0,
      );
      expect(
        AppTheme.contrastRatio(adjusted, darkBg),
        greaterThanOrEqualTo(3.0),
      );
    });

    test('round-trips AntiGemThemePreset JSON serialization', () {
      final preset = AppTheme.presets.first;
      final json = preset.toJson();
      final decoded = AntiGemThemePreset.fromJson(json);
      expect(decoded.name, preset.name);
      expect(decoded.isDark, preset.isDark);
      expect(decoded.isBuiltIn, isFalse);
    });
  });

  group('NetworkInspectorService', () {
    test('redacts sensitive headers and query keys', () {
      final inspector = NetworkInspectorService();
      inspector.record(
        source: 'LLM',
        method: 'POST',
        url: 'https://example.com/v1/models?key=SECRET12345',
        statusCode: 200,
        durationMs: 42,
        headers: {
          'Authorization': 'Bearer super_secret_token_999',
          'Content-Type': 'application/json',
        },
        requestBody: '{"ok":true}',
        responseBody: '{"result":1}',
      );
      expect(inspector.entries.length, 1);
      final entry = inspector.entries.first;
      expect(entry.url, isNot(contains('SECRET12345')));
      expect(
        entry.requestHeaders['Authorization'],
        isNot(contains('super_secret_token_999')),
      );
      expect(entry.requestHeaders['Content-Type'], 'application/json');
    });
  });

  group('ChatExportCodec & BridgeClient', () {
    test('round-trips exported chat session and builds ssh tunnel command', () {
      final now = DateTime(2026, 12, 3, 7, 30);
      final sess = AgentSession(
        id: 's1',
        projectId: 'p1',
        title: 'Demo Chat',
        createdAt: now,
        updatedAt: now,
        mode: ExecutionMode.plan,
        customSystemPrompt: 'Be concise',
      );
      final msgs = [
        ChatMessage(
          id: 'm1',
          sessionId: 's1',
          role: MessageRole.user,
          content: 'Hello',
          createdAt: now,
        ),
      ];
      final encoded = ChatExportCodec.encodeSession(
        session: sess,
        messages: msgs,
      );
      final decoded = ChatExportCodec.decodeSession(encoded);
      expect(decoded.title, 'Demo Chat');
      expect(decoded.mode, ExecutionMode.plan);
      expect(decoded.customSystemPrompt, 'Be concise');
      expect(decoded.rawMessages.length, 1);

      final sshCmd = BridgeClient.buildSshTunnelCommand(
        sshUser: 'ubuntu',
        sshHost: '1.2.3.4',
        sshPort: 2222,
      );
      expect(sshCmd, 'ssh -N -L 41925:127.0.0.1:41925 -p 2222 ubuntu@1.2.3.4');
    });
  });

  group('MiniAppManifest', () {
    test(
      'validates safe manifest fields and catches path escapes / unknown perms',
      () {
        final good = MiniAppManifest.validateManifestMap({
          'id': 'counter-app.v1',
          'name': 'Counter',
          'entry': 'index.html',
          'permissions': ['storage', 'clipboard'],
        });
        expect(good.errors, isEmpty);
        expect(good.warnings, isEmpty);

        final bad = MiniAppManifest.validateManifestMap({
          'id': 'bad id with spaces!',
          'name': '',
          'entry': '../secret.html',
          'permissions': ['unknown_perm'],
        });
        expect(bad.errors.length, 3);
        expect(bad.warnings.length, 1);
      },
    );
  });

  group('LocalEngineStatus & Framed Headers', () {
    test(
      'parses native MethodChannel status map and builds framed auth headers',
      () {
        final status = LocalEngineStatus.fromMap({
          'bundled': true,
          'binaryPath': '/data/app/lib/arm64/libcodepulse_bridge.so',
          'running': true,
          'port': 41925,
          'headerName': 'x-agabc123def456_9qx',
          'logs': ['[supervisor] Started'],
        });
        expect(status.bundled, isTrue);
        expect(status.running, isTrue);
        expect(status.baseUrl, 'http://127.0.0.1:41925');
        expect(status.logs.length, 1);

        final headers = BridgeClient.buildHeaders(
          customHeaderName: status.headerName,
        );
        expect(headers['x-agabc123def456_9qx'], '1');

        final redacted = NetworkInspectorService.redactHeaders(headers);
        expect(redacted['x-agabc123def456_9qx'], '***');
      },
    );
  });

  group('BrowserHelper', () {
    test(
      'normalizes URLs vs DuckDuckGo search queries and guards sign-in hosts',
      () {
        expect(
          BrowserHelper.normalizeUrlOrSearch('localhost:41925/api/health'),
          'http://localhost:41925/api/health',
        );
        expect(
          BrowserHelper.normalizeUrlOrSearch('pub.dev'),
          'https://pub.dev',
        );
        expect(
          BrowserHelper.normalizeUrlOrSearch('flutter riverpod docs'),
          startsWith('https://duckduckgo.com/?q='),
        );
        expect(
          BrowserHelper.isGoogleSignInUrl(
            'https://accounts.google.com/v3/signin',
          ),
          isTrue,
        );
        expect(
          BrowserHelper.isGoogleSignInUrl('https://github.com/emranmofficials'),
          isFalse,
        );
      },
    );
  });

  group('GitHubService & Workspace Diff', () {
    test(
      'parses owner/repo formats and detects added/modified/deleted files',
      () {
        expect(
          GitHubService.parseOwnerRepo(
            'https://github.com/emranmofficials/codepulse-studio.git',
          ),
          'emranmofficials/codepulse-studio',
        );
        expect(
          GitHubService.parseOwnerRepo('emranmofficials/codepulse-studio'),
          'emranmofficials/codepulse-studio',
        );
        expect(GitHubService.parseOwnerRepo('invalid'), isNull);

        final changes = GitHubService.computeChangesAgainstSnapshot(
          currentFiles: {
            'index.html': '<h1>New</h1>',
            'app.js': 'console.log(1);',
            '.codepulse/memory.md': 'ignored',
          },
          baselineFiles: {'index.html': '<h1>Old</h1>', 'old.css': 'body {}'},
        );
        expect(changes.length, 3);
        expect(changes[0].relativePath, 'app.js');
        expect(changes[0].kind, FileChangeKind.added);
        expect(changes[1].relativePath, 'index.html');
        expect(changes[1].kind, FileChangeKind.modified);
        expect(changes[2].relativePath, 'old.css');
        expect(changes[2].kind, FileChangeKind.deleted);
      },
    );
  });

  group('SkillsManager & SKILL.md Parser', () {
    test('parses YAML frontmatter SKILL.md and activates matching skills in prompt block', () {
      const raw = '''---
name: api-hardening
description: Validate HTTP inputs and enforce rate limits
---

1. Validate payloads with schemas.
2. Add exponential backoff.
''';
      final parsed = AgentSkill.parseSkillMarkdown(
        id: 'api-hardening',
        rawMarkdown: raw,
      );
      expect(parsed.name, 'api-hardening');
      expect(parsed.description, contains('rate limits'));
      expect(parsed.instructions, contains('Validate payloads'));

      final block = SkillsManager.formatPromptSkillsBlock(
        skills: [parsed],
        userPrompt: 'Check /api-hardening on this endpoint',
      );
      expect(block, contains('Available Active Skills:'));
      expect(block, contains('Activated Skill Instructions:'));
      expect(block, contains('Validate payloads with schemas.'));
    });
  });

  group('LinuxEnvService & Bootstrap Environment Models', () {
    test(
      'formats byte sizes, validates HTTPS URLs, and estimates unpack storage',
      () {
        expect(LinuxEnvService.formatBytes(0), '0 B');
        expect(LinuxEnvService.formatBytes(1536), '1.5 KB');
        expect(LinuxEnvService.formatBytes(400054861), '381.5 MB');

        expect(LinuxEnvService.validateDirectUrl(''), isNotNull);
        expect(
          LinuxEnvService.validateDirectUrl('http://example.com/root.zip'),
          isNotNull,
        );
        expect(
          LinuxEnvService.validateDirectUrl(
            'https://github.com/org/repo/root.zip',
          ),
          isNull,
        );

        final est = LinuxEnvService.estimateRequiredBytes(400000000);
        expect(est, greaterThan(1600000000));
      },
    );

    test('parses native status, hardware info, and command result maps', () {
      final status = LinuxEnvStatus.fromMap({
        'installed': true,
        'prefixPath': '/data/user/0/com.codepulse.studio/files/usr',
        'homePath': '/data/user/0/com.codepulse.studio/files/home',
        'diskUsageBytes': 52428800,
        'diskUsageFormatted': '50 MB',
        'installedShell': 'bash',
        'availableTools': {'bash': true, 'git': true, 'node': false},
        'phase': 'success',
        'progressFraction': 1.0,
        'logs': ['[12:00:00] Verified OK'],
        'hardware': {
          'arch': 'aarch64',
          'vaBits': 48,
          'hasAtomics': true,
          'relocationMode': 'env_and_text_relocation',
          'freeSpaceFormatted': '18.4 GB',
        },
      });

      expect(status.installed, isTrue);
      expect(status.installedShell, 'bash');
      expect(status.availableTools['git'], isTrue);
      expect(status.availableTools['node'], isFalse);
      expect(status.phase, EnvInstallerPhase.success);
      expect(status.hardware.arch, 'aarch64');
      expect(status.hardware.vaBits, 48);
      expect(status.hardware.hasAtomics, isTrue);

      final cmdRes = NativeShellResult.fromMap({
        'exitCode': 0,
        'output': 'CODEPULSE_ENV_OK',
        'durationMs': 42,
        'shellUsed': 'bash',
      });
      expect(cmdRes.exitCode, 0);
      expect(cmdRes.shellUsed, 'bash');
      expect(cmdRes.output, 'CODEPULSE_ENV_OK');
    });
  });

  group('Theme Presets & Default Graphite Retention', () {
    test('retains Graphite as default while exposing Terracotta Night & Warm Cream', () {
      expect(AppTheme.presets.first.id, 'graphite');
      final terracotta = AppTheme.byId('terracotta_night');
      final cream = AppTheme.byId('warm_cream', fallbackDark: false);
      expect(terracotta.id, 'terracotta_night');
      expect(AppTheme.byId('antigem_terracotta').id, 'terracotta_night');
      expect(terracotta.isDark, isTrue);
      expect(cream.id, 'warm_cream');
      expect(cream.isDark, isFalse);
      expect(
        AppTheme.contrastRatio(
          terracotta.colorScheme.onSurface,
          terracotta.colorScheme.surface,
        ),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        AppTheme.contrastRatio(
          cream.colorScheme.onSurface,
          cream.colorScheme.surface,
        ),
        greaterThanOrEqualTo(7.0),
      );
    });
  });

  group('CliAgentsService & CLI-First Parsers', () {
    test('parses Claude, OpenCode, Codex statuses & OAuth sessions', () {
      expect(CliAgentKind.fromId('claude'), CliAgentKind.claude);
      expect(CliAgentKind.fromId('opencode'), CliAgentKind.opencode);
      expect(CliAgentKind.fromId('api'), CliAgentKind.api);

      final headers = CliAgentsService.buildAuthHeaders('x-ag123456789012_9qx');
      expect(headers['x-ag123456789012_9qx'], 'true');

      final claude = CliAgentsService.parseClaudeStatusJson({
        'installed': true,
        'version': '2.1.40',
        'bin_path': '/data/user/0/com.codepulse.studio/files/usr/bin/claude',
        'auth': {'loggedIn': true, 'email': 'dev@example.com'},
      });
      expect(claude.installed, isTrue);
      expect(claude.loggedIn, isTrue);
      expect(claude.accountLabel, 'dev@example.com');

      final opencode = CliAgentsService.parseOpenCodeStatusJson({
        'installed': true,
        'running': true,
        'version': '0.9.1',
        'binary': '/home/.opencode/bin/opencode',
      });
      expect(opencode.installed, isTrue);
      expect(opencode.running, isTrue);

      final codex = CliAgentsService.parseCodexStatusJson({
        'installed': false,
        'disabled': true,
      });
      expect(codex.installed, isFalse);
      expect(codex.disabled, isTrue);

      final login = ClaudeOAuthSession.fromJson({
        'login_id': 'lg-1',
        'method': 'claudeai',
        'state': 'pending',
        'automatic_url': 'https://claude.ai/oauth/authorize',
      });
      expect(login.loginId, 'lg-1');
      expect(login.automaticUrl, contains('claude.ai'));
    });
  });

  group('StartupGatePolicy', () {
    test(
      'triggers gate for both fresh and upgraded users when rootfs is missing',
      () {
        expect(
          StartupGatePolicy.shouldShowBootstrapGate(
            settingsLoaded: false,
            envLoaded: true,
            envInstalled: false,
            envInstallActive: false,
            bootstrapGateDeferred: false,
          ),
          isFalse,
        );
        expect(
          StartupGatePolicy.shouldShowBootstrapGate(
            settingsLoaded: true,
            envLoaded: true,
            envInstalled: false,
            envInstallActive: false,
            bootstrapGateDeferred: false,
          ),
          isTrue,
        );
        expect(
          StartupGatePolicy.shouldShowBootstrapGate(
            settingsLoaded: true,
            envLoaded: true,
            envInstalled: true,
            envInstallActive: false,
            bootstrapGateDeferred: false,
          ),
          isFalse,
        );
        expect(
          StartupGatePolicy.shouldShowBootstrapGate(
            settingsLoaded: true,
            envLoaded: true,
            envInstalled: false,
            envInstallActive: false,
            bootstrapGateDeferred: true,
          ),
          isFalse,
        );
        expect(
          StartupGatePolicy.hasEnoughSpaceFor(
            freeSpaceBytes: 500 * 1024 * 1024,
            source: BootstrapSourceType.fullGithub,
          ),
          isFalse,
        );
        expect(
          StartupGatePolicy.hasEnoughSpaceFor(
            freeSpaceBytes: 500 * 1024 * 1024,
            source: BootstrapSourceType.baseMinimum,
          ),
          isTrue,
        );
      },
    );
  });

  group('Auto-OAuth WebView & Loopback Callback Helpers', () {
    test(
      'detects loopback OAuth callbacks and extracts Claude auth code#state',
      () {
        expect(
          BrowserHelper.isLoopbackOAuthCallbackUrl(
            'http://127.0.0.1:1455/auth/callback?code=abc123&state=xyz',
          ),
          isTrue,
        );
        expect(
          BrowserHelper.isLoopbackOAuthCallbackUrl(
            'http://localhost:40123/oauth2callback?code=c1&state=s1',
          ),
          isTrue,
        );
        expect(
          BrowserHelper.isLoopbackOAuthCallbackUrl(
            'https://example.com/callback?code=abc',
          ),
          isFalse,
        );
        expect(
          BrowserHelper.extractClaudeOAuthCode(
            'https://platform.claude.com/oauth/code/callback?code=AbCdEfGh12345678&state=State999',
          ),
          'AbCdEfGh12345678#State999',
        );
        expect(
          BrowserHelper.extractClaudeOAuthCode(
            'https://claude.ai/oauth/done',
            pageText: 'Paste this code: AuthCode1234567890_ab#StateToken9876',
          ),
          'AuthCode1234567890_ab#StateToken9876',
        );
        final errJob = CliAgentsService.parseCliJobJson({
          'success': false,
          'error': 'Rootfs missing glibc',
        });
        expect(errJob.error, 'Rootfs missing glibc');
        expect(errJob.exitCode, 1);
      },
    );
  });

  group('CliStreamParser & Rich CLI Chat Events', () {
    test(
      'extracts thinking, tool_use, TodoWrite plans, text, and tool_result',
      () {
        final updates = CliStreamParser.parseClaudeLine({
          'type': 'assistant',
          'message': {
            'role': 'assistant',
            'content': [
              {
                'type': 'thinking',
                'thinking': 'Checking index.html layout first.',
              },
              {
                'type': 'tool_use',
                'name': 'Edit',
                'input': {'file_path': '/ws/proj/lib/main.dart'},
              },
              {
                'type': 'tool_use',
                'name': 'TodoWrite',
                'input': {
                  'todos': [
                    {'content': 'Add dark mode', 'status': 'completed'},
                    {'content': 'Run verify', 'status': 'in_progress'},
                  ],
                },
              },
              {'type': 'text', 'text': 'Updated layout cleanly.'},
            ],
          },
        }, projectRoot: '/ws/proj');

        expect(updates.length, 4);
        expect(updates[0].thinking, contains('Checking index.html'));
        expect(updates[1].toolTitle, 'Claude · Edit');
        expect(updates[1].touchedFile, 'lib/main.dart');
        expect(updates[2].todos?.length, 2);
        expect(updates[2].todos?.first.status, TodoStatus.completed);
        expect(updates[3].text, 'Updated layout cleanly.');

        final results = CliStreamParser.parseClaudeLine({
          'type': 'user',
          'message': {
            'role': 'user',
            'content': [
              {
                'type': 'tool_result',
                'is_error': false,
                'content': 'Saved lib/main.dart',
              },
            ],
          },
        });
        expect(results.single.toolCategory, 'VERIFY');
        expect(results.single.isError, isFalse);
      },
    );
  });

  group('GitService', () {
    GitService recordingGit(List<String> seen) => GitService(
      runner: (command, {required workingDirectory}) async {
        seen.add(command);
        return const GitCommandResult(output: 'ok', exitCode: 0);
      },
    );

    test('shellQuote single-quotes values and escapes embedded quotes', () {
      expect(GitService.shellQuote('app.js'), "'app.js'");
      expect(GitService.shellQuote("it's"), "'it'\\''s'");
      expect(GitService.shellQuote('a b; rm -rf /'), "'a b; rm -rf /'");
    });

    test('isSafeRelativePath rejects escapes, absolutes, and options', () {
      expect(GitService.isSafeRelativePath('lib/main.dart'), isTrue);
      expect(GitService.isSafeRelativePath('../secret'), isFalse);
      expect(GitService.isSafeRelativePath('a/../../b'), isFalse);
      expect(GitService.isSafeRelativePath('/etc/passwd'), isFalse);
      expect(GitService.isSafeRelativePath('-rf'), isFalse);
      expect(GitService.isSafeRelativePath(''), isFalse);
    });

    test('status, diff, and init build the expected commands', () async {
      final seen = <String>[];
      final git = recordingGit(seen);

      await git.status('/ws/p');
      await git.status('/ws/p', path: 'index.html');
      await git.diff('/ws/p', staged: true);
      await git.init('/ws/p');

      expect(seen, [
        'git status --short --branch',
        "git status --short --branch -- 'index.html'",
        'git diff --no-color --cached',
        'git init',
      ]);
    });

    test('status rejects an unsafe path without running git', () async {
      var calls = 0;
      final git = GitService(
        runner: (command, {required workingDirectory}) async {
          calls++;
          return const GitCommandResult(output: 'ok', exitCode: 0);
        },
      );
      final res = await git.status('/ws/p', path: '../outside');
      expect(res.exitCode, 2);
      expect(calls, 0);
    });

    test('commit stages all changes then commits the quoted message', () async {
      final seen = <String>[];
      final git = recordingGit(seen);

      final res = await git.commit('/ws/p', message: "fix: it's broken");

      expect(res.exitCode, 0);
      expect(seen, [
        'git add -A',
        "git -c commit.gpgsign=false commit -m 'fix: it'\\''s broken'",
      ]);
    });

    test('commit with paths stages and commits only those paths', () async {
      final seen = <String>[];
      final git = recordingGit(seen);

      await git.commit('/ws/p', message: 'msg', paths: ['a.js', 'b.js']);

      expect(seen, [
        "git add -- 'a.js' 'b.js'",
        "git -c commit.gpgsign=false commit -m 'msg' -- 'a.js' 'b.js'",
      ]);
    });

    test('commit rejects empty messages and unsafe paths', () async {
      var calls = 0;
      final git = GitService(
        runner: (command, {required workingDirectory}) async {
          calls++;
          return const GitCommandResult(output: 'ok', exitCode: 0);
        },
      );

      expect((await git.commit('/ws/p', message: '  ')).exitCode, 2);
      expect(
        (await git.commit('/ws/p', message: 'x', paths: ['--amend'])).exitCode,
        2,
      );
      expect(calls, 0);
    });

    test('commit stops before committing when staging fails', () async {
      final seen = <String>[];
      final git = GitService(
        runner: (command, {required workingDirectory}) async {
          seen.add(command);
          return const GitCommandResult(output: 'add failed', exitCode: 1);
        },
      );

      final res = await git.commit('/ws/p', message: 'msg');

      expect(res.isError, isTrue);
      expect(seen.length, 1);
    });

    test('maps not-a-repo and missing-git failures to guidance', () async {
      final notRepo = GitService(
        runner: (command, {required workingDirectory}) async =>
            const GitCommandResult(
              output: 'fatal: not a git repository (or any of the parent '
                  'directories): .git',
              exitCode: 128,
            ),
      );
      final statusRes = await notRepo.status('/ws/p');
      expect(statusRes.output, contains('git_init'));

      final missing = GitService(
        runner: (command, {required workingDirectory}) async =>
            const GitCommandResult(output: 'sh: git: not found', exitCode: 127),
      );
      final missingRes = await missing.status('/ws/p');
      expect(missingRes.output, contains('not available'));
    });

    test('log clamps limit, branches lists, config builds commands', () async {
      final seen = <String>[];
      final git = recordingGit(seen);

      await git.log('/ws/p', limit: 500);
      await git.log('/ws/p', limit: 0, path: 'app.js');
      await git.branches('/ws/p');
      await git.configGet('/ws/p', 'user.email');
      await git.configSet('/ws/p', key: 'user.name', value: "Ada O'Hara");

      expect(seen, [
        'git log --oneline --decorate -n 100',
        "git log --oneline --decorate -n 1 -- 'app.js'",
        'git branch -a -vv',
        "git config --get 'user.email'",
        "git config 'user.name' 'Ada O'\\''Hara'",
      ]);
    });

    test('configSet enforces the identity whitelist', () async {
      var calls = 0;
      final git = GitService(
        runner: (command, {required workingDirectory}) async {
          calls++;
          return const GitCommandResult(output: 'ok', exitCode: 0);
        },
      );

      expect(
        (await git.configSet(
          '/ws/p',
          key: 'core.sshCommand',
          value: 'evil',
        )).exitCode,
        2,
      );
      expect(
        (await git.configSet('/ws/p', key: 'user.email', value: '  ')).exitCode,
        2,
      );
      expect((await git.configGet('/ws/p', '--upload-pack=x')).exitCode, 2);
      expect(calls, 0);

      expect(GitService.isSafeConfigKey('remote.origin.url'), isTrue);
      expect(GitService.isSafeConfigKey('nodots'), isFalse);
      expect(GitService.isSafeConfigKey('-bad.key'), isFalse);
    });

    test('diff truncates oversized output', () async {
      final big = 'x' * (GitService.maxDiffChars + 500);
      final git = GitService(
        runner: (command, {required workingDirectory}) async =>
            GitCommandResult(output: big, exitCode: 0),
      );
      final res = await git.diff('/ws/p');
      expect(res.output.length, lessThan(big.length));
      expect(res.output, contains('truncated'));
    });
  });

  group('TmuxService', () {
    TmuxService recording(List<String> seen) => TmuxService(
      runner: (command, {required workingDirectory, int timeoutSeconds = 30}) async {
        seen.add(command);
        return const TmuxCommandResult(output: 'ok', exitCode: 0);
      },
    );

    test('derives safe owned session names from project ids', () {
      expect(
        TmuxService.sessionNameFor('8a80d168-1234'),
        'cp_8a80d168-1234',
      );
      expect(
        TmuxService.sessionNameFor('a b/c;rm -rf'),
        'cp_a_b_c_rm_-rf',
      );
      expect(TmuxService.sessionNameFor(''), 'cp_default');
      expect(TmuxService.isOwnedSession('cp_x'), isTrue);
      expect(TmuxService.isOwnedSession('user_session'), isFalse);
    });

    test('parses tmux list-sessions output and filters foreign sessions', () async {
      final git = TmuxService(
        runner: (command, {required workingDirectory, int timeoutSeconds = 30}) async =>
            const TmuxCommandResult(
          output: 'cp_p1|2|1\nwork|1|0\nbadline',
          exitCode: 0,
        ),
      );
      final res = await git.listSessions('/ws');
      expect(res.sessions.length, 1);
      expect(res.sessions.first.name, 'cp_p1');
      expect(res.sessions.first.windows, 2);
      expect(res.sessions.first.attached, isTrue);
    });

    test('ensure/capture/send/key/kill build expected commands', () async {
      final seen = <String>[];
      final svc = recording(seen);

      await svc.ensureSession('/ws', sessionName: 'cp_p1');
      await svc.capturePane('/ws', sessionName: 'cp_p1');
      await svc.sendText('/ws', sessionName: 'cp_p1', text: "echo 'hi'; rm -rf /");
      await svc.sendKey('/ws', sessionName: 'cp_p1', key: 'C-c');
      await svc.killSession('/ws', sessionName: 'cp_p1');

      expect(seen[0], contains("tmux has-session -t 'cp_p1'"));
      expect(seen[0], contains('tmux new-session -d -s'));
      expect(seen[1], "tmux capture-pane -p -t 'cp_p1' -S -500");
      expect(
        seen[2],
        "tmux send-keys -t 'cp_p1' -l -- 'echo '\\''hi'\\''; rm -rf /' && "
        "tmux send-keys -t 'cp_p1' Enter",
      );
      expect(seen[3], "tmux send-keys -t 'cp_p1' C-c");
      expect(seen[4], contains('kill-session'));
    });

    test('multi-line text presses Enter per line', () async {
      final seen = <String>[];
      final svc = recording(seen);
      await svc.sendText('/ws', sessionName: 'cp_p1', text: 'pwd\necho hi');
      expect(seen.single.split('Enter').length - 1, 2);
      expect(seen.single, contains("pwd'"));
      expect(seen.single, contains("echo hi'"));
    });

    test('refuses foreign sessions and unknown keys without running', () async {
      var calls = 0;
      final svc = TmuxService(
        runner: (command, {required workingDirectory, int timeoutSeconds = 30}) async {
          calls++;
          return const TmuxCommandResult(output: 'ok', exitCode: 0);
        },
      );
      expect((await svc.sendText('/ws', sessionName: 'mine', text: 'x')).exitCode, 2);
      expect((await svc.capturePane('/ws', sessionName: 'mine')).exitCode, 2);
      expect(
        (await svc.sendKey('/ws', sessionName: 'cp_x', key: 'C-; rm -rf /'))
            .exitCode,
        2,
      );
      expect(calls, 0);
    });
  });

  group('AgentRuntime git tool schemas', () {
    List<String> toolNames(ExecutionMode mode) => AgentRuntime
        .builtInToolSchemas(mode: mode)
        .map((s) => (s['function'] as Map)['name'] as String)
        .toList();

    test('Plan mode exposes read-only git tools only', () {
      final names = toolNames(ExecutionMode.plan);
      expect(
        names,
        containsAll(['git_status', 'git_diff', 'git_log', 'git_branch', 'git_config_get']),
      );
      expect(names, isNot(contains('git_commit')));
      expect(names, isNot(contains('git_init')));
      expect(names, isNot(contains('git_config_set')));
      expect(names, isNot(contains('write_file')));
    });

    test('Build and Supervised modes expose all git tools', () {
      for (final mode in [ExecutionMode.build, ExecutionMode.supervised]) {
        final names = toolNames(mode);
        expect(
          names,
          containsAll([
            'git_status',
            'git_diff',
            'git_init',
            'git_commit',
            'git_log',
            'git_branch',
            'git_config_get',
            'git_config_set',
          ]),
        );
      }
    });

    test('classifies commit requests as coding intent', () {
      expect(IntentClassifier.classify('commit my changes'),
          PromptIntent.coding);
      expect(IntentClassifier.classify('git status please'),
          PromptIntent.coding);
    });
  });
}
