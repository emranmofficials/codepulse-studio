import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../models/agent_models.dart';
import 'network_inspector.dart';

enum CliAgentKind {
  claude(
    id: 'claude',
    title: 'Claude Code CLI',
    subtitle: 'Anthropic Claude Pro/Max OAuth & Console via Go Bridge',
    badge: 'CLI',
    isCliBacked: true,
  ),
  opencode(
    id: 'opencode',
    title: 'OpenCode CLI (200+ Providers)',
    subtitle: 'OAuth, API keys, Copilot, Bedrock & local models via OpenCode',
    badge: '200+ Providers',
    isCliBacked: true,
  ),
  codex(
    id: 'codex',
    title: 'OpenAI Codex CLI',
    subtitle: 'ChatGPT OAuth & OpenAI coding agent via Codex app-server',
    badge: 'CLI',
    isCliBacked: true,
  ),
  agy(
    id: 'agy',
    title: 'Antigravity Hub (agy)',
    subtitle: 'Google Antigravity CLI, quota groups & account switcher',
    badge: 'Hub CLI',
    isCliBacked: true,
  ),
  api(
    id: 'api',
    title: 'CodePulse Direct API Engine',
    subtitle: 'Built-in HTTP/SSE agent across 108+ providers (no CLI needed)',
    badge: 'Zero Setup',
    isCliBacked: false,
  );

  const CliAgentKind({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.isCliBacked,
  });

  final String id;
  final String title;
  final String subtitle;
  final String badge;
  final bool isCliBacked;

  static CliAgentKind fromId(String? raw) {
    return CliAgentKind.values.firstWhere(
      (k) => k.id == raw,
      orElse: () => CliAgentKind.claude,
    );
  }
}

class BrowserRouteArgs {
  const BrowserRouteArgs({
    required this.initialUrl,
    this.oauthAgent,
    this.claudeLoginId,
    this.openCodeProviderId,
    this.openCodeMethodIndex = 0,
  });

  final String initialUrl;
  final CliAgentKind? oauthAgent;
  final String? claudeLoginId;
  final String? openCodeProviderId;
  final int openCodeMethodIndex;
}

class CliStreamUpdate {
  const CliStreamUpdate({
    this.text,
    this.thinking,
    this.phase,
    this.toolCategory,
    this.toolTitle,
    this.toolDetail,
    this.isError = false,
    this.touchedFile,
    this.streamingFile,
    this.todos,
  });

  final String? text;
  final String? thinking;
  final String? phase;
  final String? toolCategory;
  final String? toolTitle;
  final String? toolDetail;
  final bool isError;
  final String? touchedFile;
  final String? streamingFile;
  final List<PlanTodo>? todos;
}

class CliPromptResult {
  const CliPromptResult({
    required this.text,
    this.thinking = '',
    this.touchedFiles = const [],
  });

  final String text;
  final String thinking;
  final List<String> touchedFiles;
}

/// Pure helpers for parsing Claude NDJSON, OpenCode SSE, and Codex RPC streams.
class CliStreamParser {
  const CliStreamParser._();

  static List<CliStreamUpdate> parseClaudeLine(
    Map<String, Object?> data, {
    String? projectRoot,
  }) {
    final updates = <CliStreamUpdate>[];
    final dtype = data['type'] as String?;
    if (dtype == 'assistant' && data['message'] is Map) {
      final msg = Map<String, Object?>.from(data['message'] as Map);
      final content = msg['content'];
      if (content is List) {
        for (final item in content) {
          if (item is! Map) continue;
          final block = Map<String, Object?>.from(item);
          final btype = block['type'] as String?;
          if (btype == 'thinking') {
            final t = (block['thinking'] as String?) ?? '';
            if (t.isNotEmpty) {
              updates.add(CliStreamUpdate(thinking: t, phase: 'Thinking…'));
            }
          } else if (btype == 'tool_use') {
            final name = (block['name'] as String?) ?? 'Tool';
            final input = block['input'] is Map
                ? Map<String, Object?>.from(block['input'] as Map)
                : const <String, Object?>{};
            final rel = _extractFileRef(input, projectRoot: projectRoot);
            final detail =
                (input['command'] as String?) ??
                rel ??
                (input['pattern'] as String?) ??
                jsonEncode(input);
            List<PlanTodo>? todos;
            if (name == 'TodoWrite' && input['todos'] is List) {
              todos = _parseTodoList(input['todos'] as List);
            }
            updates.add(
              CliStreamUpdate(
                phase: 'Running $name…',
                toolCategory: 'TOOL',
                toolTitle: 'Claude · $name',
                toolDetail: _clip(detail, 220),
                touchedFile: rel,
                streamingFile: rel,
                todos: todos,
              ),
            );
          } else if (btype == 'text') {
            final t = (block['text'] as String?) ?? '';
            if (t.isNotEmpty) {
              updates.add(CliStreamUpdate(text: t, phase: 'Writing response…'));
            }
          }
        }
      }
    } else if (dtype == 'user' && data['message'] is Map) {
      final msg = Map<String, Object?>.from(data['message'] as Map);
      final content = msg['content'];
      if (content is List) {
        for (final item in content) {
          if (item is! Map) continue;
          final block = Map<String, Object?>.from(item);
          if (block['type'] == 'tool_result') {
            final isErr = block['is_error'] == true;
            final rawContent = block['content'];
            final preview = rawContent is String
                ? rawContent
                : jsonEncode(rawContent ?? '');
            updates.add(
              CliStreamUpdate(
                toolCategory: isErr ? 'ERROR' : 'VERIFY',
                toolTitle: isErr ? 'Tool failed' : 'Tool completed',
                toolDetail: _clip(preview, 200),
                isError: isErr,
              ),
            );
          }
        }
      }
    }
    return updates;
  }

  static List<PlanTodo> _parseTodoList(List<dynamic> raw) {
    final out = <PlanTodo>[];
    for (var i = 0; i < raw.length; i++) {
      final item = raw[i];
      if (item is! Map) continue;
      final map = Map<String, Object?>.from(item);
      final title =
          (map['content'] as String?) ?? (map['title'] as String?) ?? '';
      if (title.trim().isEmpty) continue;
      final st = switch ((map['status'] as String?) ?? '') {
        'completed' => TodoStatus.completed,
        'in_progress' || 'inProgress' => TodoStatus.inProgress,
        'blocked' => TodoStatus.blocked,
        _ => TodoStatus.pending,
      };
      out.add(PlanTodo(id: '${i + 1}', title: title.trim(), status: st));
    }
    return out;
  }

  static String? _extractFileRef(
    Map<String, Object?> input, {
    String? projectRoot,
  }) {
    final raw =
        (input['file_path'] as String?) ??
        (input['path'] as String?) ??
        (input['target_file'] as String?) ??
        '';
    if (raw.trim().isEmpty) return null;
    var p = raw.trim();
    if (projectRoot != null && projectRoot.isNotEmpty) {
      final normalizedRoot = projectRoot.endsWith('/')
          ? projectRoot
          : '$projectRoot/';
      if (p.startsWith(normalizedRoot)) {
        p = p.substring(normalizedRoot.length);
      }
    }
    return p;
  }

  static String _clip(String text, int max) =>
      text.length <= max ? text : '${text.substring(0, max)}…';
}

class CliInstallJob {
  const CliInstallJob({
    this.kind = '',
    this.running = false,
    this.exitCode,
    this.log = '',
    this.error,
  });

  final String kind;
  final bool running;
  final int? exitCode;
  final String log;
  final String? error;

  factory CliInstallJob.fromJson(Map<String, Object?>? json) {
    if (json == null) return const CliInstallJob();
    final running = (json['running'] as bool?) ?? false;
    final err = json['error'] as String?;
    final rawExit = (json['exit_code'] as num?)?.toInt();
    return CliInstallJob(
      kind: (json['kind'] as String?) ?? '',
      running: running,
      exitCode:
          rawExit ?? (!running && err != null && err.isNotEmpty ? 1 : null),
      log: (json['log'] as String?) ?? '',
      error: err,
    );
  }
}

class CliAgentStatus {
  const CliAgentStatus({
    required this.kind,
    this.installed = false,
    this.running = false,
    this.disabled = false,
    this.version = '',
    this.binaryPath = '',
    this.loggedIn = false,
    this.accountLabel = '',
    this.error,
    this.job = const CliInstallJob(),
  });

  final CliAgentKind kind;
  final bool installed;
  final bool running;
  final bool disabled;
  final String version;
  final String binaryPath;
  final bool loggedIn;
  final String accountLabel;
  final String? error;
  final CliInstallJob job;

  CliAgentStatus copyWith({
    bool? installed,
    bool? running,
    bool? disabled,
    String? version,
    String? binaryPath,
    bool? loggedIn,
    String? accountLabel,
    String? error,
    CliInstallJob? job,
  }) => CliAgentStatus(
    kind: kind,
    installed: installed ?? this.installed,
    running: running ?? this.running,
    disabled: disabled ?? this.disabled,
    version: version ?? this.version,
    binaryPath: binaryPath ?? this.binaryPath,
    loggedIn: loggedIn ?? this.loggedIn,
    accountLabel: accountLabel ?? this.accountLabel,
    error: error ?? this.error,
    job: job ?? this.job,
  );
}

class ClaudeOAuthSession {
  const ClaudeOAuthSession({
    required this.loginId,
    required this.method,
    required this.state,
    this.error,
    this.manualUrl = '',
    this.automaticUrl = '',
  });

  final String loginId;
  final String method;
  final String state;
  final String? error;
  final String manualUrl;
  final String automaticUrl;

  factory ClaudeOAuthSession.fromJson(Map<String, Object?> json) {
    return ClaudeOAuthSession(
      loginId: (json['login_id'] as String?) ?? '',
      method: (json['method'] as String?) ?? 'claudeai',
      state: (json['state'] as String?) ?? 'pending',
      error: json['error'] as String?,
      manualUrl: (json['manual_url'] as String?) ?? '',
      automaticUrl: (json['automatic_url'] as String?) ?? '',
    );
  }
}

class OpenCodeProviderSummary {
  const OpenCodeProviderSummary({
    required this.id,
    required this.name,
    this.connected = false,
    this.modelsCount = 0,
  });

  final String id;
  final String name;
  final bool connected;
  final int modelsCount;
}

class AgyAccountInfo {
  const AgyAccountInfo({
    required this.name,
    required this.email,
    required this.authMethod,
    this.active = false,
  });

  final String name;
  final String email;
  final String authMethod;
  final bool active;
}

/// Client for CodePulse's bundled Go Bridge CLI supervisors:
/// Claude Code (`/api/claude/`), OpenCode (`/api/opencode/`),
/// Codex (`/api/codex/`), and Antigravity Hub (`/api/agy/`, `/api/auth/`).
class CliAgentsService {
  CliAgentsService({
    http.Client? httpClient,
    NetworkInspectorService? inspector,
  }) : _http = httpClient ?? http.Client(),
       _inspector = inspector;

  final http.Client _http;
  final NetworkInspectorService? _inspector;
  static const _uuid = Uuid();

  static Map<String, String> buildAuthHeaders(String? headerName) {
    final h = <String, String>{'Content-Type': 'application/json'};
    if (headerName != null && headerName.trim().isNotEmpty) {
      h[headerName.trim()] = 'true';
    }
    return h;
  }

  static CliAgentStatus parseClaudeStatusJson(Map<String, Object?> json) {
    final disabled = json['disabled'] == true;
    final auth = json['auth'] is Map
        ? Map<String, Object?>.from(json['auth'] as Map)
        : const <String, Object?>{};
    final loggedIn = auth['loggedIn'] == true;
    final label =
        (auth['email'] as String?) ??
        (auth['authMethod'] as String?) ??
        (auth['apiProvider'] as String?) ??
        '';
    return CliAgentStatus(
      kind: CliAgentKind.claude,
      installed: json['installed'] == true,
      running: json['installed'] == true && !disabled,
      disabled: disabled,
      version: (json['version'] as String?) ?? '',
      binaryPath: (json['bin_path'] as String?) ?? '',
      loggedIn: loggedIn,
      accountLabel: label,
      error: json['error'] as String?,
    );
  }

  static CliAgentStatus parseOpenCodeStatusJson(Map<String, Object?> json) {
    final disabled = json['disabled'] == true;
    return CliAgentStatus(
      kind: CliAgentKind.opencode,
      installed: json['installed'] == true,
      running: json['running'] == true,
      disabled: disabled,
      version: (json['version'] as String?) ?? '',
      binaryPath: (json['binary'] as String?) ?? '',
      error: json['error'] as String?,
    );
  }

  static CliAgentStatus parseCodexStatusJson(Map<String, Object?> json) {
    final disabled = json['disabled'] == true;
    return CliAgentStatus(
      kind: CliAgentKind.codex,
      installed: json['installed'] == true,
      running: json['running'] == true,
      disabled: disabled,
      version: (json['version'] as String?) ?? '',
      binaryPath: (json['binary'] as String?) ?? '',
      error: json['error'] as String?,
    );
  }

  static CliAgentStatus parseAgyStatusJson(Map<String, Object?> json) {
    final jobMap = json['job'] is Map
        ? Map<String, Object?>.from(json['job'] as Map)
        : null;
    return CliAgentStatus(
      kind: CliAgentKind.agy,
      installed: json['installed'] == true,
      disabled: json['disabled'] == true,
      version: (json['version'] as String?) ?? '',
      binaryPath: (json['path'] as String?) ?? '',
      error: json['error'] as String?,
      job: CliInstallJob.fromJson(jobMap),
    );
  }

  static CliInstallJob parseCliJobJson(Map<String, Object?> json) {
    final topErr = json['error'] as String?;
    final inner = json['job'] is Map
        ? Map<String, Object?>.from(json['job'] as Map)
        : json;
    final parsed = CliInstallJob.fromJson(inner);
    if (parsed.error == null && topErr != null && topErr.isNotEmpty) {
      return CliInstallJob(
        kind: parsed.kind,
        running: parsed.running,
        exitCode: parsed.exitCode ?? 1,
        log: parsed.log,
        error: topErr,
      );
    }
    return parsed;
  }

  Future<Map<String, Object?>> _requestJson(
    String method,
    String url, {
    String? headerName,
    Map<String, Object?>? body,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final headers = buildAuthHeaders(headerName);
    final uri = Uri.parse(url);
    final sw = Stopwatch()..start();
    try {
      late http.Response res;
      final encoded = body == null ? null : jsonEncode(body);
      if (method == 'POST') {
        res = await _http
            .post(uri, headers: headers, body: encoded)
            .timeout(timeout);
      } else if (method == 'PUT') {
        res = await _http
            .put(uri, headers: headers, body: encoded)
            .timeout(timeout);
      } else if (method == 'DELETE') {
        res = await _http.delete(uri, headers: headers).timeout(timeout);
      } else {
        res = await _http.get(uri, headers: headers).timeout(timeout);
      }
      sw.stop();
      _inspector?.record(
        source: 'CLI-Bridge',
        method: method,
        url: url,
        statusCode: res.statusCode,
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        requestBody: encoded ?? '',
        responseBody: res.body,
      );
      if (res.body.trim().isEmpty) return {'status_code': res.statusCode};
      final decoded = jsonDecode(res.body);
      if (decoded is Map) {
        return Map<String, Object?>.from(decoded);
      }
      return {'data': decoded};
    } catch (e) {
      sw.stop();
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<bool> waitForHealth(String baseUrl) async {
    for (var i = 0; i < 32; i++) {
      final res = await _requestJson(
        'GET',
        '$baseUrl/api/health',
        timeout: const Duration(seconds: 2),
      );
      if (res['status'] == 'ok') return true;
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return false;
  }

  Future<CliAgentStatus> fetchStatus(
    String baseUrl,
    String? headerName,
    CliAgentKind kind,
  ) async {
    switch (kind) {
      case CliAgentKind.api:
        return const CliAgentStatus(
          kind: CliAgentKind.api,
          installed: true,
          running: true,
          loggedIn: true,
        );
      case CliAgentKind.claude:
        final json = await _requestJson(
          'GET',
          '$baseUrl/api/claude/status',
          headerName: headerName,
        );
        return parseClaudeStatusJson(json);
      case CliAgentKind.opencode:
        final json = await _requestJson(
          'GET',
          '$baseUrl/api/opencode/status',
          headerName: headerName,
        );
        final creds = await _requestJson(
          'GET',
          '$baseUrl/api/opencode/credentials',
          headerName: headerName,
        );
        final parsed = parseOpenCodeStatusJson(json);
        final credList = creds['credentials'] is List
            ? (creds['credentials'] as List)
            : const [];
        return parsed.copyWith(
          loggedIn: credList.isNotEmpty,
          accountLabel: credList.isNotEmpty
              ? '${credList.length} connected'
              : '',
        );
      case CliAgentKind.codex:
        final json = await _requestJson(
          'GET',
          '$baseUrl/api/codex/status',
          headerName: headerName,
        );
        var parsed = parseCodexStatusJson(json);
        if (parsed.running) {
          final acct = await codexRpc(
            baseUrl,
            headerName,
            'account/read',
            const {'refreshToken': false},
          );
          final resultObj = acct['result'] is Map
              ? Map<String, Object?>.from(acct['result'] as Map)
              : const <String, Object?>{};
          final account = resultObj['account'] is Map
              ? Map<String, Object?>.from(resultObj['account'] as Map)
              : null;
          if (account != null) {
            parsed = parsed.copyWith(
              loggedIn: true,
              accountLabel:
                  (account['email'] as String?) ??
                  (account['type'] as String?) ??
                  'Signed in',
            );
          }
        }
        return parsed;
      case CliAgentKind.agy:
        final json = await _requestJson(
          'GET',
          '$baseUrl/api/agy/cli',
          headerName: headerName,
        );
        var parsed = parseAgyStatusJson(json);
        final accts = await _requestJson(
          'GET',
          '$baseUrl/api/agy/accounts',
          headerName: headerName,
        );
        final cur = accts['current'] is Map
            ? Map<String, Object?>.from(accts['current'] as Map)
            : const <String, Object?>{};
        if (cur['signedIn'] == true) {
          parsed = parsed.copyWith(
            loggedIn: true,
            accountLabel: (cur['email'] as String?) ?? 'Signed in',
          );
        }
        return parsed;
    }
  }

  Future<CliInstallJob> startInstallOrUpdate(
    String baseUrl,
    String? headerName,
    CliAgentKind kind, {
    bool update = false,
  }) async {
    final op = update ? 'update' : 'install';
    final path = switch (kind) {
      CliAgentKind.claude => '/api/claude/cli/$op',
      CliAgentKind.opencode => '/api/opencode/cli/$op',
      CliAgentKind.codex => '/api/codex/cli/$op',
      CliAgentKind.agy => '/api/agy/cli/$op',
      CliAgentKind.api => '',
    };
    if (path.isEmpty) return const CliInstallJob();
    final json = await _requestJson(
      'POST',
      '$baseUrl$path',
      headerName: headerName,
    );
    return parseCliJobJson(json);
  }

  Future<CliInstallJob> fetchCliJob(
    String baseUrl,
    String? headerName,
    CliAgentKind kind,
  ) async {
    final path = switch (kind) {
      CliAgentKind.claude => '/api/claude/cli/job',
      CliAgentKind.opencode => '/api/opencode/cli/job',
      CliAgentKind.codex => '/api/codex/cli/job',
      CliAgentKind.agy => '/api/agy/cli',
      CliAgentKind.api => '',
    };
    if (path.isEmpty) return const CliInstallJob();
    final json = await _requestJson(
      'GET',
      '$baseUrl$path',
      headerName: headerName,
    );
    return parseCliJobJson(json);
  }

  // ---- Claude Code OAuth ----
  Future<({bool ok, ClaudeOAuthSession? session, String? error})>
  startClaudeLogin(
    String baseUrl,
    String? headerName, {
    String method = 'claudeai',
  }) async {
    final json = await _requestJson(
      'POST',
      '$baseUrl/api/claude/auth/login',
      headerName: headerName,
      body: {'method': method},
      timeout: const Duration(seconds: 50),
    );
    if (json['success'] == true && json['login'] is Map) {
      return (
        ok: true,
        session: ClaudeOAuthSession.fromJson(
          Map<String, Object?>.from(json['login'] as Map),
        ),
        error: null,
      );
    }
    return (
      ok: false,
      session: null,
      error: (json['error'] as String?) ?? 'Unable to start Claude login',
    );
  }

  Future<ClaudeOAuthSession?> pollClaudeLogin(
    String baseUrl,
    String? headerName,
    String loginId,
  ) async {
    final json = await _requestJson(
      'GET',
      '$baseUrl/api/claude/auth/login/$loginId',
      headerName: headerName,
    );
    if (json['login'] is Map) {
      return ClaudeOAuthSession.fromJson(
        Map<String, Object?>.from(json['login'] as Map),
      );
    }
    return null;
  }

  Future<({bool ok, ClaudeOAuthSession? session, String? error})>
  submitClaudeCode(
    String baseUrl,
    String? headerName, {
    required String loginId,
    required String code,
  }) async {
    final json = await _requestJson(
      'POST',
      '$baseUrl/api/claude/auth/login/$loginId/code',
      headerName: headerName,
      body: {'code': code.trim()},
      timeout: const Duration(seconds: 65),
    );
    final login = json['login'] is Map
        ? ClaudeOAuthSession.fromJson(
            Map<String, Object?>.from(json['login'] as Map),
          )
        : null;
    return (
      ok: json['success'] == true,
      session: login,
      error: json['error'] as String?,
    );
  }

  Future<bool> logoutClaude(String baseUrl, String? headerName) async {
    final json = await _requestJson(
      'POST',
      '$baseUrl/api/claude/auth/logout',
      headerName: headerName,
    );
    return json['success'] == true;
  }

  // ---- OpenCode Daemon, Providers & OAuth ----
  Future<({bool ok, String? error})> startOpenCode(
    String baseUrl,
    String? headerName,
  ) async {
    final json = await _requestJson(
      'POST',
      '$baseUrl/api/opencode/start',
      headerName: headerName,
      timeout: const Duration(seconds: 40),
    );
    return (ok: json['success'] == true, error: json['error'] as String?);
  }

  Future<List<OpenCodeProviderSummary>> fetchOpenCodeProviders(
    String baseUrl,
    String? headerName,
  ) async {
    final json = await _requestJson(
      'GET',
      '$baseUrl/api/opencode/x/provider',
      headerName: headerName,
    );
    final connectedSet = <String>{};
    if (json['connected'] is List) {
      for (final item in json['connected'] as List) {
        connectedSet.add(item.toString());
      }
    }
    final allRaw = json['all'];
    final out = <OpenCodeProviderSummary>[];
    if (allRaw is List) {
      for (final item in allRaw) {
        if (item is! Map) continue;
        final id = (item['id'] as String?) ?? '';
        if (id.isEmpty) continue;
        final models = item['models'] is Map
            ? (item['models'] as Map).length
            : 0;
        out.add(
          OpenCodeProviderSummary(
            id: id,
            name: (item['name'] as String?) ?? id,
            connected: connectedSet.contains(id),
            modelsCount: models,
          ),
        );
      }
    }
    out.sort((a, b) {
      if (a.connected != b.connected) return a.connected ? -1 : 1;
      return a.name.compareTo(b.name);
    });
    return out;
  }

  Future<bool> saveOpenCodeApiKey(
    String baseUrl,
    String? headerName, {
    required String providerId,
    required String apiKey,
  }) async {
    final res = await _requestJson(
      'PUT',
      '$baseUrl/api/opencode/x/auth/$providerId',
      headerName: headerName,
      body: {'type': 'api', 'key': apiKey.trim()},
    );
    return res['error'] == null;
  }

  Future<({String? url, String? method, String? instructions, String? error})>
  startOpenCodeOAuth(
    String baseUrl,
    String? headerName, {
    required String providerId,
    int methodIndex = 0,
  }) async {
    final json = await _requestJson(
      'POST',
      '$baseUrl/api/opencode/x/provider/$providerId/oauth/authorize',
      headerName: headerName,
      body: {'method': methodIndex},
    );
    return (
      url: json['url'] as String?,
      method: json['method'] as String?,
      instructions: json['instructions'] as String?,
      error: json['error'] as String?,
    );
  }

  Future<bool> completeOpenCodeOAuth(
    String baseUrl,
    String? headerName, {
    required String providerId,
    int methodIndex = 0,
    String? code,
  }) async {
    final json = await _requestJson(
      'POST',
      '$baseUrl/api/opencode/x/provider/$providerId/oauth/callback',
      headerName: headerName,
      body: {
        'method': methodIndex,
        if (code != null && code.trim().isNotEmpty) 'code': code.trim(),
      },
      timeout: const Duration(seconds: 60),
    );
    return json['error'] == null;
  }

  Future<({bool ok, String? error})> forwardOpenCodeCallback(
    String baseUrl,
    String? headerName,
    String callbackUrl,
  ) async {
    final json = await _requestJson(
      'POST',
      '$baseUrl/api/opencode/oauth-callback',
      headerName: headerName,
      body: {'url': callbackUrl.trim()},
    );
    return (ok: json['success'] == true, error: json['error'] as String?);
  }

  // ---- Codex Daemon & Login ----
  Future<({bool ok, String? error})> startCodex(
    String baseUrl,
    String? headerName,
  ) async {
    final json = await _requestJson(
      'POST',
      '$baseUrl/api/codex/start',
      headerName: headerName,
      timeout: const Duration(seconds: 40),
    );
    return (ok: json['success'] == true, error: json['error'] as String?);
  }

  Future<Map<String, Object?>> codexRpc(
    String baseUrl,
    String? headerName,
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    return _requestJson(
      'POST',
      '$baseUrl/api/codex/rpc',
      headerName: headerName,
      body: {'method': method, 'params': params},
      timeout: const Duration(seconds: 35),
    );
  }

  // ---- AGY Hub Login & Accounts ----
  Future<({bool ok, String? authUrl, String? error})> startAgyLogin(
    String baseUrl,
    String? headerName,
  ) async {
    await _requestJson(
      'POST',
      '$baseUrl/api/auth/start-login',
      headerName: headerName,
    );
    for (var i = 0; i < 12; i++) {
      final res = await _requestJson(
        'GET',
        '$baseUrl/api/auth/login-url',
        headerName: headerName,
      );
      final url = res['loginUrl'] as String?;
      if (url != null && url.isNotEmpty) {
        return (ok: true, authUrl: url, error: null);
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    return (
      ok: false,
      authUrl: null,
      error: 'AGY Hub did not emit a login URL (ensure agy hub is running).',
    );
  }

  Future<({bool ok, String? error})> forwardAgyCallback(
    String baseUrl,
    String? headerName,
    String callbackUrl,
  ) async {
    final res = await _requestJson(
      'POST',
      '$baseUrl/api/auth/forward-callback',
      headerName: headerName,
      body: {'url': callbackUrl.trim()},
    );
    return (ok: res['success'] == true, error: res['error'] as String?);
  }

  Future<List<AgyAccountInfo>> fetchAgyAccounts(
    String baseUrl,
    String? headerName,
  ) async {
    final json = await _requestJson(
      'GET',
      '$baseUrl/api/agy/accounts',
      headerName: headerName,
    );
    final list = json['accounts'] is List ? json['accounts'] as List : const [];
    return [
      for (final item in list)
        if (item is Map)
          AgyAccountInfo(
            name: (item['name'] as String?) ?? '',
            email: (item['email'] as String?) ?? '',
            authMethod: (item['authMethod'] as String?) ?? '',
            active: item['active'] == true,
          ),
    ];
  }

  // ---- Chat Execution through CLI Backends ----

  Future<CliPromptResult> sendClaudePrompt({
    required String baseUrl,
    required String? headerName,
    required String cwd,
    required String prompt,
    String? sessionId,
    void Function(CliStreamUpdate update)? onUpdate,
    void Function(Future<void> Function() stop)? onRegisterStop,
  }) async {
    final sid = (sessionId != null && sessionId.isNotEmpty)
        ? sessionId
        : _uuid.v4();
    final wsBase = baseUrl.replaceFirst('http://', 'ws://');
    final uri = Uri.parse(
      '$wsBase/api/claude/session?id=$sid&cwd=${Uri.encodeQueryComponent(cwd)}&permission_mode=bypassPermissions',
    );
    final headers = <String, dynamic>{
      if (headerName != null && headerName.isNotEmpty) headerName: 'true',
    };
    final ws = await WebSocket.connect(uri.toString(), headers: headers);
    final completer = Completer<CliPromptResult>();
    final buffer = StringBuffer();
    final thinkingBuf = StringBuffer();
    final touched = <String>{};
    var cancelled = false;

    onRegisterStop?.call(() async {
      cancelled = true;
      try {
        ws.add(jsonEncode({'type': 'bridge_kill'}));
      } catch (_) {}
      try {
        await _requestJson(
          'POST',
          '$baseUrl/api/claude/sessions/$sid/kill',
          headerName: headerName,
          timeout: const Duration(seconds: 5),
        );
      } catch (_) {}
      if (!completer.isCompleted) {
        completer.complete(
          CliPromptResult(
            text: buffer.isEmpty ? 'Stopped by user.' : buffer.toString(),
            thinking: thinkingBuf.toString(),
            touchedFiles: touched.toList(),
          ),
        );
      }
    });

    final sub = ws.listen(
      (raw) {
        try {
          final frame = jsonDecode(raw.toString());
          if (frame is! Map) return;
          if (frame['type'] == 'error') {
            if (!completer.isCompleted && !cancelled) {
              completer.completeError(
                Exception((frame['error'] as String?) ?? 'Claude CLI error'),
              );
            }
            return;
          }
          if (frame['type'] == 'line' && frame['data'] is Map) {
            final data = Map<String, Object?>.from(frame['data'] as Map);
            final dtype = data['type'] as String?;
            final updates = CliStreamParser.parseClaudeLine(
              data,
              projectRoot: cwd,
            );
            for (final u in updates) {
              if (u.thinking != null) {
                if (thinkingBuf.isNotEmpty) thinkingBuf.write('\n\n');
                thinkingBuf.write(u.thinking);
                onUpdate?.call(
                  CliStreamUpdate(
                    thinking: thinkingBuf.toString(),
                    phase: u.phase,
                  ),
                );
              }
              if (u.touchedFile != null) {
                touched.add(u.touchedFile!);
              }
              if (u.text != null) {
                buffer.clear();
                buffer.write(u.text);
              }
              if (u.thinking == null) {
                onUpdate?.call(u);
              }
            }
            if (dtype == 'result') {
              final resText = (data['result'] as String?) ?? buffer.toString();
              if (!completer.isCompleted) {
                completer.complete(
                  CliPromptResult(
                    text: resText.isEmpty ? '(Claude turn completed)' : resText,
                    thinking: thinkingBuf.toString(),
                    touchedFiles: touched.toList(),
                  ),
                );
              }
            }
          }
        } catch (_) {}
      },
      onError: (Object e) {
        if (!completer.isCompleted && !cancelled) completer.completeError(e);
      },
      onDone: () {
        if (!completer.isCompleted) {
          completer.complete(
            CliPromptResult(
              text: buffer.isEmpty
                  ? 'Claude session closed before returning output.'
                  : buffer.toString(),
              thinking: thinkingBuf.toString(),
              touchedFiles: touched.toList(),
            ),
          );
        }
      },
    );

    final userMsg = {
      'type': 'user',
      'uuid': _uuid.v4(),
      'session_id': '',
      'message': {
        'role': 'user',
        'content': [
          {'type': 'text', 'text': prompt},
        ],
      },
    };
    ws.add(jsonEncode(userMsg));

    try {
      return await completer.future.timeout(const Duration(minutes: 6));
    } finally {
      await sub.cancel();
      await ws.close();
    }
  }

  Future<CliPromptResult> sendOpenCodePrompt({
    required String baseUrl,
    required String? headerName,
    required String cwd,
    required String prompt,
    void Function(CliStreamUpdate update)? onUpdate,
    void Function(Future<void> Function() stop)? onRegisterStop,
  }) async {
    final created = await _requestJson(
      'POST',
      '$baseUrl/api/opencode/x/session',
      headerName: headerName,
      body: {'title': 'CodePulse Session'},
    );
    final sid = (created['id'] as String?) ?? '';
    if (sid.isEmpty) {
      throw Exception(
        (created['error'] as String?) ?? 'Could not create OpenCode session (ensure OpenCode daemon is started).',
      );
    }

    final textBuf = StringBuffer();
    final thinkingBuf = StringBuffer();
    final touched = <String>{};
    var cancelled = false;

    onRegisterStop?.call(() async {
      cancelled = true;
      try {
        await _requestJson(
          'POST',
          '$baseUrl/api/opencode/x/session/$sid/abort',
          headerName: headerName,
          timeout: const Duration(seconds: 5),
        );
      } catch (_) {}
    });

    // Subscribe to OpenCode live SSE stream while the synchronous message runs.
    final sseClient = HttpClient();
    StreamSubscription<String>? sseSub;
    try {
      final sseReq = await sseClient
          .getUrl(Uri.parse('$baseUrl/api/opencode/x/event'))
          .timeout(const Duration(seconds: 6));
      if (headerName != null && headerName.trim().isNotEmpty) {
        sseReq.headers.set(headerName.trim(), 'true');
      }
      sseReq.headers.set('Accept', 'text/event-stream');
      final sseResp = await sseReq.close().timeout(const Duration(seconds: 6));
      sseSub = sseResp
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            if (!line.startsWith('data:')) return;
            final payload = line.substring(5).trim();
            if (payload.isEmpty) return;
            try {
              final ev = jsonDecode(payload);
              if (ev is! Map) return;
              final props = ev['properties'] is Map
                  ? Map<String, Object?>.from(ev['properties'] as Map)
                  : const <String, Object?>{};
              final part = props['part'] is Map
                  ? Map<String, Object?>.from(props['part'] as Map)
                  : props;
              final eventSid =
                  (props['sessionID'] as String?) ??
                  (part['sessionID'] as String?) ??
                  '';
              if (eventSid.isNotEmpty && eventSid != sid) return;

              final ptype = (part['type'] as String?) ?? '';
              if (ptype == 'reasoning' || ptype == 'thinking') {
                final t =
                    (props['delta'] as String?) ??
                    (part['text'] as String?) ??
                    '';
                if (t.isNotEmpty) {
                  thinkingBuf.write(t);
                  onUpdate?.call(
                    CliStreamUpdate(
                      thinking: thinkingBuf.toString(),
                      phase: 'Thinking…',
                    ),
                  );
                }
              } else if (ptype == 'text') {
                final delta = props['delta'] as String?;
                final full = part['text'] as String?;
                if (delta != null && delta.isNotEmpty) {
                  textBuf.write(delta);
                } else if (full != null && full.isNotEmpty) {
                  textBuf.clear();
                  textBuf.write(full);
                }
                if (textBuf.isNotEmpty) {
                  onUpdate?.call(
                    CliStreamUpdate(
                      text: textBuf.toString(),
                      phase: 'Writing response…',
                    ),
                  );
                }
              } else if (ptype == 'tool' || ptype == 'tool-invocation') {
                final tool = (part['tool'] as String?) ?? 'Tool';
                final stateMap = part['state'] is Map
                    ? Map<String, Object?>.from(part['state'] as Map)
                    : const <String, Object?>{};
                final input = stateMap['input'] is Map
                    ? Map<String, Object?>.from(stateMap['input'] as Map)
                    : const <String, Object?>{};
                final fileRef = CliStreamParser._extractFileRef(
                  input,
                  projectRoot: cwd,
                );
                if (fileRef != null) touched.add(fileRef);
                final detail =
                    (input['command'] as String?) ??
                    fileRef ??
                    (stateMap['title'] as String?) ??
                    tool;
                onUpdate?.call(
                  CliStreamUpdate(
                    phase: 'Running $tool…',
                    toolCategory: 'TOOL',
                    toolTitle: 'OpenCode · $tool',
                    toolDetail: CliStreamParser._clip(detail, 220),
                    touchedFile: fileRef,
                    streamingFile: fileRef,
                  ),
                );
              }
            } catch (_) {}
          });
    } catch (_) {
      // Fallback gracefully to synchronous response below if SSE couldn't open.
    }

    try {
      final res = await _requestJson(
        'POST',
        '$baseUrl/api/opencode/x/session/$sid/message',
        headerName: headerName,
        body: {
          'parts': [
            {'type': 'text', 'text': prompt},
          ],
        },
        timeout: const Duration(minutes: 6),
      );
      if (cancelled) {
        return CliPromptResult(
          text: textBuf.isEmpty ? 'Stopped by user.' : textBuf.toString(),
          thinking: thinkingBuf.toString(),
          touchedFiles: touched.toList(),
        );
      }
      if (res['error'] != null) {
        throw Exception(res['error'].toString());
      }
      final parts = res['parts'];
      if (parts is List) {
        final texts = <String>[];
        for (final item in parts) {
          if (item is Map && item['type'] == 'text') {
            final t = (item['text'] as String?) ?? '';
            if (t.isNotEmpty) texts.add(t);
          }
        }
        if (texts.isNotEmpty) {
          return CliPromptResult(
            text: texts.join('\n'),
            thinking: thinkingBuf.toString(),
            touchedFiles: touched.toList(),
          );
        }
      }
      return CliPromptResult(
        text: textBuf.isNotEmpty ? textBuf.toString() : jsonEncode(res),
        thinking: thinkingBuf.toString(),
        touchedFiles: touched.toList(),
      );
    } finally {
      await sseSub?.cancel();
      sseClient.close(force: true);
    }
  }

  Future<CliPromptResult> sendCodexPrompt({
    required String baseUrl,
    required String? headerName,
    required String cwd,
    required String prompt,
    void Function(CliStreamUpdate update)? onUpdate,
    void Function(Future<void> Function() stop)? onRegisterStop,
  }) async {
    final wsBase = baseUrl.replaceFirst('http://', 'ws://');
    final wsUri = '$wsBase/api/codex/ws?since=0';
    final headers = <String, dynamic>{
      if (headerName != null && headerName.isNotEmpty) headerName: 'true',
    };
    final ws = await WebSocket.connect(wsUri, headers: headers);
    final completer = Completer<CliPromptResult>();
    final buffer = StringBuffer();
    final thinkingBuf = StringBuffer();
    final touched = <String>{};
    String? threadId;
    var cancelled = false;

    onRegisterStop?.call(() async {
      cancelled = true;
      final activeThread = threadId;
      if (activeThread != null && activeThread.isNotEmpty) {
        try {
          await codexRpc(baseUrl, headerName, 'turn/interrupt', {
            'threadId': activeThread,
          });
        } catch (_) {}
      }
      if (!completer.isCompleted) {
        completer.complete(
          CliPromptResult(
            text: buffer.isEmpty ? 'Stopped by user.' : buffer.toString(),
            thinking: thinkingBuf.toString(),
            touchedFiles: touched.toList(),
          ),
        );
      }
    });

    final sub = ws.listen(
      (raw) {
        try {
          final msg = jsonDecode(raw.toString());
          if (msg is! Map) return;
          final method = msg['method'] as String?;
          final params = msg['params'] is Map
              ? Map<String, Object?>.from(msg['params'] as Map)
              : const <String, Object?>{};
          if (threadId != null &&
              params['threadId'] != null &&
              params['threadId'] != threadId) {
            return;
          }
          if (method == 'item/agentMessage/delta') {
            final delta = (params['delta'] as String?) ?? '';
            buffer.write(delta);
            onUpdate?.call(
              CliStreamUpdate(
                text: buffer.toString(),
                phase: 'Writing response…',
              ),
            );
          } else if (method == 'item/reasoning/summaryTextDelta' ||
              method == 'item/reasoning/textDelta') {
            final delta = (params['delta'] as String?) ?? '';
            if (delta.isNotEmpty) {
              thinkingBuf.write(delta);
              onUpdate?.call(
                CliStreamUpdate(
                  thinking: thinkingBuf.toString(),
                  phase: 'Thinking…',
                ),
              );
            }
          } else if (method == 'item/started' || method == 'item/completed') {
            final item = params['item'] is Map
                ? Map<String, Object?>.from(params['item'] as Map)
                : const <String, Object?>{};
            final itype = (item['type'] as String?) ?? '';
            if (itype == 'commandExecution') {
              final cmd = (item['command'] as String?) ?? 'command';
              onUpdate?.call(
                CliStreamUpdate(
                  phase: method == 'item/started'
                      ? 'Running command…'
                      : 'Command finished',
                  toolCategory: method == 'item/started' ? 'TOOL' : 'VERIFY',
                  toolTitle: 'Codex · Exec',
                  toolDetail: CliStreamParser._clip(cmd, 200),
                ),
              );
            } else if (itype == 'fileChange') {
              final changes = item['changes'];
              String? firstFile;
              if (changes is List) {
                for (final ch in changes) {
                  if (ch is Map && ch['path'] is String) {
                    var p = (ch['path'] as String).trim();
                    final norm = cwd.endsWith('/') ? cwd : '$cwd/';
                    if (p.startsWith(norm)) p = p.substring(norm.length);
                    if (p.isNotEmpty) {
                      touched.add(p);
                      firstFile ??= p;
                    }
                  }
                }
              }
              onUpdate?.call(
                CliStreamUpdate(
                  phase: 'Editing ${firstFile ?? "files"}…',
                  toolCategory: 'TOOL',
                  toolTitle: 'Codex · FileChange',
                  toolDetail: firstFile ?? 'Workspace edit',
                  touchedFile: firstFile,
                  streamingFile: firstFile,
                ),
              );
            }
          } else if (method == 'turn/completed') {
            if (!completer.isCompleted) {
              completer.complete(
                CliPromptResult(
                  text: buffer.isEmpty
                      ? '(Codex turn completed)'
                      : buffer.toString(),
                  thinking: thinkingBuf.toString(),
                  touchedFiles: touched.toList(),
                ),
              );
            }
          }
        } catch (_) {}
      },
      onError: (Object e) {
        if (!completer.isCompleted && !cancelled) completer.completeError(e);
      },
    );

    try {
      final started = await codexRpc(baseUrl, headerName, 'thread/start', {
        'cwd': cwd,
        'approvalPolicy': 'never',
        'sandbox': 'workspace-write',
        'serviceName': 'CodePulse',
      });
      final resObj = started['result'] is Map
          ? Map<String, Object?>.from(started['result'] as Map)
          : const <String, Object?>{};
      final threadObj = resObj['thread'] is Map
          ? Map<String, Object?>.from(resObj['thread'] as Map)
          : const <String, Object?>{};
      final resolvedThread = threadObj['id'] as String?;
      if (resolvedThread == null || resolvedThread.isEmpty) {
        throw Exception(
          (started['error']?.toString()) ??
              'Could not start Codex thread (ensure Codex daemon is running).',
        );
      }
      threadId = resolvedThread;

      final turnRes = await codexRpc(baseUrl, headerName, 'turn/start', {
        'threadId': resolvedThread,
        'input': [
          {'type': 'text', 'text': prompt},
        ],
      });
      if (turnRes['error'] != null) {
        throw Exception(turnRes['error'].toString());
      }

      return await completer.future.timeout(const Duration(minutes: 6));
    } finally {
      await sub.cancel();
      await ws.close();
    }
  }
}
