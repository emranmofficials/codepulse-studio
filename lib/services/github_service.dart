import 'dart:convert';

import 'package:http/http.dart' as http;

import 'network_inspector.dart';
import 'surgical_edit_engine.dart';

class GitHubAccount {
  const GitHubAccount({
    required this.login,
    required this.id,
    this.name,
    this.avatarUrl,
    this.htmlUrl = '',
    this.publicRepos = 0,
    this.privateRepos = 0,
  });

  final String login;
  final int id;
  final String? name;
  final String? avatarUrl;
  final String htmlUrl;
  final int publicRepos;
  final int privateRepos;

  String get noreplyEmail => '$id+$login@users.noreply.github.com';

  factory GitHubAccount.fromJson(Map<String, dynamic> map) => GitHubAccount(
    login: (map['login'] as String?) ?? '',
    id: (map['id'] as num?)?.toInt() ?? 0,
    name: map['name'] as String?,
    avatarUrl: map['avatar_url'] as String?,
    htmlUrl: (map['html_url'] as String?) ?? '',
    publicRepos: (map['public_repos'] as num?)?.toInt() ?? 0,
    privateRepos: (map['total_private_repos'] as num?)?.toInt() ?? 0,
  );
}

class GitHubRepo {
  const GitHubRepo({
    required this.fullName,
    required this.name,
    required this.owner,
    this.description = '',
    this.isPrivate = false,
    this.defaultBranch = 'main',
    this.stars = 0,
    this.language = '',
    this.htmlUrl = '',
  });

  final String fullName;
  final String name;
  final String owner;
  final String description;
  final bool isPrivate;
  final String defaultBranch;
  final int stars;
  final String language;
  final String htmlUrl;

  factory GitHubRepo.fromJson(Map<String, dynamic> map) {
    final ownerMap = map['owner'] is Map
        ? Map<String, dynamic>.from(map['owner'] as Map)
        : const <String, dynamic>{};
    return GitHubRepo(
      fullName: (map['full_name'] as String?) ?? '',
      name: (map['name'] as String?) ?? '',
      owner: (ownerMap['login'] as String?) ?? '',
      description: (map['description'] as String?) ?? '',
      isPrivate: (map['private'] as bool?) ?? false,
      defaultBranch: (map['default_branch'] as String?) ?? 'main',
      stars: (map['stargazers_count'] as num?)?.toInt() ?? 0,
      language: (map['language'] as String?) ?? '',
      htmlUrl: (map['html_url'] as String?) ?? '',
    );
  }
}

enum FileChangeKind { added, modified, deleted }

class WorkspaceFileChange {
  const WorkspaceFileChange({
    required this.relativePath,
    required this.kind,
    required this.unifiedDiff,
  });

  final String relativePath;
  final FileChangeKind kind;
  final String unifiedDiff;
}

/// Standalone GitHub REST client (PAT auth, repo browser/search, zipball clone,
/// repo create, and file push) plus offline workspace diff calculator.
class GitHubService {
  GitHubService({http.Client? httpClient, NetworkInspectorService? inspector})
    : _http = httpClient ?? http.Client(),
      _inspector = inspector;

  final http.Client _http;
  final NetworkInspectorService? _inspector;

  static const tokenCreationUrl =
      'https://github.com/settings/tokens/new?scopes=repo,read:org,workflow&description=CodePulse-Studio';

  /// Parses `owner/repo` or `https://github.com/owner/repo(.git)` into `owner/repo`.
  static String? parseOwnerRepo(String rawInput) {
    var trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri == null) return null;
      final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segs.length < 2) return null;
      final repo = segs[1].replaceFirst(RegExp(r'\.git$'), '');
      return '${segs[0]}/$repo';
    }
    trimmed = trimmed.replaceFirst(RegExp(r'\.git$'), '');
    final parts = trimmed.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length == 2) {
      return '${parts[0]}/${parts[1]}';
    }
    return null;
  }

  Map<String, String> _headers(String? token) => {
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    'Content-Type': 'application/json',
    if (token != null && token.trim().isNotEmpty)
      'Authorization': 'Bearer ${token.trim()}',
  };

  Future<GitHubAccount> fetchAccount(String token) async {
    final uri = Uri.parse('https://api.github.com/user');
    final headers = _headers(token);
    final sw = Stopwatch()..start();
    try {
      final res = await _http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 15));
      sw.stop();
      _inspector?.record(
        source: 'GITHUB',
        method: 'GET',
        url: uri.toString(),
        statusCode: res.statusCode,
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        responseBody: res.body,
      );
      if (res.statusCode >= 300) {
        throw Exception('GitHub HTTP ${res.statusCode}: ${res.body}');
      }
      return GitHubAccount.fromJson(
        Map<String, dynamic>.from(jsonDecode(res.body) as Map),
      );
    } catch (e) {
      sw.stop();
      _inspector?.record(
        source: 'GITHUB',
        method: 'GET',
        url: uri.toString(),
        durationMs: sw.elapsedMilliseconds,
        headers: headers,
        error: e.toString(),
      );
      rethrow;
    }
  }

  Future<List<GitHubRepo>> listRepos(String token) async {
    final uri = Uri.parse(
      'https://api.github.com/user/repos?sort=updated&per_page=50',
    );
    final headers = _headers(token);
    final sw = Stopwatch()..start();
    final res = await _http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 20));
    sw.stop();
    _inspector?.record(
      source: 'GITHUB',
      method: 'GET',
      url: uri.toString(),
      statusCode: res.statusCode,
      durationMs: sw.elapsedMilliseconds,
      headers: headers,
      responseBody: res.body,
    );
    if (res.statusCode >= 300) {
      throw Exception('GitHub HTTP ${res.statusCode}: ${res.body}');
    }
    final list = jsonDecode(res.body) as List<dynamic>;
    return list
        .whereType<Map>()
        .map((m) => GitHubRepo.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  Future<List<GitHubRepo>> searchRepositories(
    String query, {
    String? token,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final uri = Uri.parse(
      'https://api.github.com/search/repositories?q=${Uri.encodeQueryComponent(q)}&per_page=25',
    );
    final headers = _headers(token);
    final sw = Stopwatch()..start();
    final res = await _http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 20));
    sw.stop();
    _inspector?.record(
      source: 'GITHUB',
      method: 'GET',
      url: uri.toString(),
      statusCode: res.statusCode,
      durationMs: sw.elapsedMilliseconds,
      headers: headers,
      responseBody: res.body,
    );
    if (res.statusCode >= 300) {
      throw Exception('Search failed (${res.statusCode}): ${res.body}');
    }
    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final items = (map['items'] as List<dynamic>?) ?? const [];
    return items
        .whereType<Map>()
        .map((m) => GitHubRepo.fromJson(Map<String, dynamic>.from(m)))
        .toList();
  }

  Future<List<int>> downloadRepoZipball({
    required String fullName,
    String branch = '',
    String? token,
  }) async {
    final cleanBranch = branch.trim();
    final uri = Uri.parse(
      cleanBranch.isEmpty
          ? 'https://api.github.com/repos/$fullName/zipball'
          : 'https://api.github.com/repos/$fullName/zipball/${Uri.encodeComponent(cleanBranch)}',
    );
    final headers = _headers(token);
    final sw = Stopwatch()..start();
    final res = await _http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 60));
    sw.stop();
    _inspector?.record(
      source: 'GITHUB',
      method: 'GET',
      url: uri.toString(),
      statusCode: res.statusCode,
      durationMs: sw.elapsedMilliseconds,
      headers: headers,
      responseBody: '${res.bodyBytes.length} bytes zipball',
    );
    if (res.statusCode >= 300) {
      throw Exception('Clone download failed (${res.statusCode}): ${res.body}');
    }
    return res.bodyBytes;
  }

  Future<GitHubRepo> createRepository({
    required String token,
    required String name,
    String description = '',
    bool isPrivate = true,
  }) async {
    final uri = Uri.parse('https://api.github.com/user/repos');
    final headers = _headers(token);
    final payload = jsonEncode({
      'name': name.trim(),
      'description': description.trim(),
      'private': isPrivate,
      'auto_init': true,
    });
    final sw = Stopwatch()..start();
    final res = await _http
        .post(uri, headers: headers, body: payload)
        .timeout(const Duration(seconds: 20));
    sw.stop();
    _inspector?.record(
      source: 'GITHUB',
      method: 'POST',
      url: uri.toString(),
      statusCode: res.statusCode,
      durationMs: sw.elapsedMilliseconds,
      headers: headers,
      requestBody: payload,
      responseBody: res.body,
    );
    if (res.statusCode >= 300) {
      throw Exception('Create repo failed (${res.statusCode}): ${res.body}');
    }
    return GitHubRepo.fromJson(
      Map<String, dynamic>.from(jsonDecode(res.body) as Map),
    );
  }

  /// Pushes workspace text files via GitHub Contents API (`PUT /contents/{path}`).
  Future<({int pushed, List<String> errors})> pushWorkspaceFiles({
    required String token,
    required String fullName,
    required String branch,
    required String commitMessage,
    required Map<String, String> files,
  }) async {
    var pushed = 0;
    final errors = <String>[];
    final headers = _headers(token);

    for (final entry in files.entries) {
      final relPath = entry.key.replaceFirst(RegExp(r'^/+'), '');
      if (relPath.startsWith('.codepulse/')) continue;
      final encodedPath = relPath.split('/').map(Uri.encodeComponent).join('/');
      final url =
          'https://api.github.com/repos/$fullName/contents/$encodedPath';
      try {
        String? sha;
        final getRes = await _http
            .get(
              Uri.parse('$url?ref=${Uri.encodeComponent(branch)}'),
              headers: headers,
            )
            .timeout(const Duration(seconds: 12));
        if (getRes.statusCode == 200) {
          final existingMap = jsonDecode(getRes.body) as Map<String, dynamic>;
          sha = existingMap['sha'] as String?;
        }

        final bodyMap = <String, Object?>{
          'message': commitMessage,
          'content': base64Encode(utf8.encode(entry.value)),
          'branch': branch,
          if (sha != null) 'sha': sha,
        };
        final putRes = await _http
            .put(Uri.parse(url), headers: headers, body: jsonEncode(bodyMap))
            .timeout(const Duration(seconds: 20));
        if (putRes.statusCode >= 200 && putRes.statusCode < 300) {
          pushed++;
        } else {
          errors.add('$relPath: HTTP ${putRes.statusCode}');
        }
      } catch (e) {
        errors.add('$relPath: $e');
      }
    }
    return (pushed: pushed, errors: errors);
  }

  /// Computes modified / added / deleted diffs against a baseline snapshot map.
  static List<WorkspaceFileChange> computeChangesAgainstSnapshot({
    required Map<String, String> currentFiles,
    required Map<String, String> baselineFiles,
  }) {
    final allPaths = <String>{
      ...currentFiles.keys,
      ...baselineFiles.keys,
    }.toList()..sort();
    final changes = <WorkspaceFileChange>[];

    for (final path in allPaths) {
      if (path.startsWith('.codepulse/')) continue;
      final nowContent = currentFiles[path];
      final oldContent = baselineFiles[path];
      if (nowContent != null && oldContent == null) {
        final diff = SurgicalEditEngine.buildUnifiedDiff(
          before: '',
          after: nowContent,
          filePath: path,
        ).diff;
        changes.add(
          WorkspaceFileChange(
            relativePath: path,
            kind: FileChangeKind.added,
            unifiedDiff: diff,
          ),
        );
      } else if (nowContent == null && oldContent != null) {
        final diff = SurgicalEditEngine.buildUnifiedDiff(
          before: oldContent,
          after: '',
          filePath: path,
        ).diff;
        changes.add(
          WorkspaceFileChange(
            relativePath: path,
            kind: FileChangeKind.deleted,
            unifiedDiff: diff,
          ),
        );
      } else if (nowContent != null &&
          oldContent != null &&
          nowContent != oldContent) {
        final diff = SurgicalEditEngine.buildUnifiedDiff(
          before: oldContent,
          after: nowContent,
          filePath: path,
        ).diff;
        changes.add(
          WorkspaceFileChange(
            relativePath: path,
            kind: FileChangeKind.modified,
            unifiedDiff: diff,
          ),
        );
      }
    }
    return changes;
  }
}
