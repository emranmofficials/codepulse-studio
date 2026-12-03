import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'github_service.dart';
import 'network_inspector.dart';

class AgentSkill {
  const AgentSkill({
    required this.id,
    required this.name,
    required this.description,
    required this.instructions,
    this.enabled = true,
    this.isBuiltIn = false,
    this.sourceRepo,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String description;
  final String instructions;
  final bool enabled;
  final bool isBuiltIn;
  final String? sourceRepo;
  final DateTime updatedAt;

  AgentSkill copyWith({
    String? name,
    String? description,
    String? instructions,
    bool? enabled,
    String? sourceRepo,
    DateTime? updatedAt,
  }) => AgentSkill(
    id: id,
    name: name ?? this.name,
    description: description ?? this.description,
    instructions: instructions ?? this.instructions,
    enabled: enabled ?? this.enabled,
    isBuiltIn: isBuiltIn,
    sourceRepo: sourceRepo ?? this.sourceRepo,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  String toSkillMarkdown() {
    final safeName = name.replaceAll('\n', ' ').trim();
    final safeDesc = description.replaceAll('\n', ' ').trim();
    return '---\nname: $safeName\ndescription: $safeDesc\n---\n\n${instructions.trim()}\n';
  }

  /// Parses standard `SKILL.md` with YAML frontmatter (`--- ... ---`).
  static AgentSkill parseSkillMarkdown({
    required String id,
    required String rawMarkdown,
    bool enabled = true,
    bool isBuiltIn = false,
    String? sourceRepo,
    DateTime? updatedAt,
  }) {
    var name = id;
    var description = '';
    var body = rawMarkdown.trim();

    final fmMatch = RegExp(
      r'^---\s*\r?\n([\s\S]*?)\r?\n---\s*(?:\r?\n)?([\s\S]*)$',
    ).firstMatch(rawMarkdown.trimLeft());

    if (fmMatch != null) {
      final frontmatter = fmMatch.group(1) ?? '';
      body = (fmMatch.group(2) ?? '').trim();
      for (final line in frontmatter.split('\n')) {
        final idx = line.indexOf(':');
        if (idx <= 0) continue;
        final key = line.substring(0, idx).trim().toLowerCase();
        var value = line.substring(idx + 1).trim();
        if ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'"))) {
          if (value.length >= 2) {
            value = value.substring(1, value.length - 1);
          }
        }
        if (key == 'name' && value.isNotEmpty) name = value;
        if (key == 'description') description = value;
      }
    }

    return AgentSkill(
      id: id,
      name: name,
      description: description,
      instructions: body,
      enabled: enabled,
      isBuiltIn: isBuiltIn,
      sourceRepo: sourceRepo,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }
}

class RepoDiscoveredSkill {
  const RepoDiscoveredSkill({
    required this.id,
    required this.repoFullName,
    required this.filePath,
    required this.downloadUrl,
  });

  final String id;
  final String repoFullName;
  final String filePath;
  final String downloadUrl;
}

/// Manages local `SKILL.md` workflows, GitHub `SKILL.md` repository discovery/import,
/// enable/disable toggles, and dynamic prompt injection into `ContextBuilder`.
class SkillsManager {
  SkillsManager({
    http.Client? httpClient,
    NetworkInspectorService? inspector,
    Directory? overrideRoot,
  }) : _http = httpClient ?? http.Client(),
       _inspector = inspector,
       _overrideRoot = overrideRoot;

  final http.Client _http;
  final NetworkInspectorService? _inspector;
  final Directory? _overrideRoot;

  static final List<AgentSkill> builtInDefaults = [
    AgentSkill(
      id: 'web-ui-craft',
      name: 'web-ui-craft',
      description: 'Responsive dark/light web layout, accessible controls, semantic HTML5, and zero-overlap mobile CSS.',
      instructions: '''
1. Always include `<meta name="viewport" content="width=device-width, initial-scale=1.0" />`.
2. Use CSS custom properties (`--bg`, `--surface`, `--text`, `--accent`) and support responsive breakpoints cleanly.
3. Ensure buttons and interactive elements have sufficient contrast, focus states, and accessible labels.
''',
      enabled: true,
      isBuiltIn: true,
      updatedAt: DateTime(2026, 12, 1),
    ),
    AgentSkill(
      id: 'security-audit',
      name: 'security-audit',
      description: 'Inspect code for XSS, innerHTML injection, secret leaks, unsafe path concatenation, and missing input validation.',
      instructions: '''
1. Never trust unescaped user strings in HTML (`textContent` over `innerHTML`).
2. Never hardcode API tokens or secrets in source files.
3. Always normalize and sandbox file paths relative to workspace root.
''',
      enabled: true,
      isBuiltIn: true,
      updatedAt: DateTime(2026, 12, 1),
    ),
    AgentSkill(
      id: 'clean-refactor',
      name: 'clean-refactor',
      description: 'Eliminate duplication, keep functions small and single-purpose with shallow nesting, and preserve public behavior.',
      instructions: '''
1. Extract shared helpers rather than duplicating non-trivial logic.
2. Prefer early returns over deeply nested `if/else` blocks.
3. Verify zero regressions via `validate` / `preview_check` after editing.
''',
      enabled: false,
      isBuiltIn: true,
      updatedAt: DateTime(2026, 12, 1),
    ),
  ];

  Future<Directory> _getSkillsRoot() async {
    final base = _overrideRoot ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'codepulse_skills'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _metaFile(Directory root) async =>
      File(p.join(root.path, '_skills_meta.json'));

  Future<Map<String, Object?>> _loadMeta(Directory root) async {
    final f = await _metaFile(root);
    if (!await f.exists()) return {};
    try {
      return Map<String, Object?>.from(
        jsonDecode(await f.readAsString()) as Map,
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveMeta(Directory root, Map<String, Object?> meta) async {
    final f = await _metaFile(root);
    await f.writeAsString(const JsonEncoder.withIndent('  ').convert(meta));
  }

  Future<void> _ensureBuiltInsSeeded(Directory root) async {
    final meta = await _loadMeta(root);
    if (meta['seeded_v1'] == true) return;
    for (final s in builtInDefaults) {
      final folder = Directory(p.join(root.path, s.id));
      await folder.create(recursive: true);
      final skillFile = File(p.join(folder.path, 'SKILL.md'));
      if (!await skillFile.exists()) {
        await skillFile.writeAsString(s.toSkillMarkdown());
      }
      meta['enabled_${s.id}'] ??= s.enabled;
      meta['builtin_${s.id}'] = true;
    }
    meta['seeded_v1'] = true;
    await _saveMeta(root, meta);
  }

  Future<List<AgentSkill>> loadAll() async {
    final root = await _getSkillsRoot();
    await _ensureBuiltInsSeeded(root);
    final meta = await _loadMeta(root);
    final out = <AgentSkill>[];

    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final id = p.basename(entity.path);
      final skillFile = File(p.join(entity.path, 'SKILL.md'));
      if (!await skillFile.exists()) continue;
      final raw = await skillFile.readAsString();
      final stat = await skillFile.stat();
      final enabled = (meta['enabled_$id'] as bool?) ?? true;
      final isBuiltIn = (meta['builtin_$id'] as bool?) ?? false;
      final sourceRepo = meta['source_$id'] as String?;

      out.add(
        AgentSkill.parseSkillMarkdown(
          id: id,
          rawMarkdown: raw,
          enabled: enabled,
          isBuiltIn: isBuiltIn,
          sourceRepo: sourceRepo,
          updatedAt: stat.modified,
        ),
      );
    }
    out.sort((a, b) {
      if (a.enabled != b.enabled) return a.enabled ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return out;
  }

  Future<AgentSkill> saveSkill({
    required String name,
    required String description,
    required String instructions,
    String? existingId,
    bool enabled = true,
    String? sourceRepo,
  }) async {
    final root = await _getSkillsRoot();
    final slug = (existingId ?? name)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9._-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final id = slug.isEmpty ? 'custom-skill' : slug;

    final folder = Directory(p.join(root.path, id));
    await folder.create(recursive: true);

    final meta = await _loadMeta(root);
    final isBuiltIn = (meta['builtin_$id'] as bool?) ?? false;
    final skill = AgentSkill(
      id: id,
      name: name.trim().isEmpty ? id : name.trim(),
      description: description.trim(),
      instructions: instructions.trim(),
      enabled: enabled,
      isBuiltIn: isBuiltIn,
      sourceRepo: sourceRepo ?? (meta['source_$id'] as String?),
      updatedAt: DateTime.now(),
    );
    await File(p.join(folder.path, 'SKILL.md'))
        .writeAsString(skill.toSkillMarkdown());
    meta['enabled_$id'] = enabled;
    if (skill.sourceRepo != null) meta['source_$id'] = skill.sourceRepo;
    await _saveMeta(root, meta);
    return skill;
  }

  Future<void> setEnabled(String id, bool enabled) async {
    final root = await _getSkillsRoot();
    final meta = await _loadMeta(root);
    meta['enabled_$id'] = enabled;
    await _saveMeta(root, meta);
  }

  Future<void> deleteSkill(String id) async {
    final root = await _getSkillsRoot();
    final folder = Directory(p.join(root.path, id));
    if (await folder.exists()) {
      await folder.delete(recursive: true);
    }
    final meta = await _loadMeta(root);
    meta.remove('enabled_$id');
    meta.remove('builtin_$id');
    meta.remove('source_$id');
    await _saveMeta(root, meta);
  }

  /// Discovers `SKILL.md` files in any GitHub repository (recursively via Git Trees API).
  Future<List<RepoDiscoveredSkill>> discoverRepoSkills({
    required String repoInput,
    String? githubToken,
  }) async {
    final fullName = GitHubService.parseOwnerRepo(repoInput);
    if (fullName == null) {
      throw Exception('Enter a valid owner/repo or GitHub URL.');
    }
    final uri = Uri.parse(
      'https://api.github.com/repos/$fullName/git/trees/HEAD?recursive=1',
    );
    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      if (githubToken != null && githubToken.trim().isNotEmpty)
        'Authorization': 'Bearer ${githubToken.trim()}',
    };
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
      responseBody: '${res.body.length} chars tree JSON',
    );
    if (res.statusCode >= 300) {
      throw Exception('Repo tree error (${res.statusCode}): ${res.body}');
    }
    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final tree = (map['tree'] as List<dynamic>?) ?? const [];
    final found = <RepoDiscoveredSkill>[];
    for (final item in tree.whereType<Map>()) {
      final path = (item['path'] as String?) ?? '';
      if (path == 'SKILL.md' || path.endsWith('/SKILL.md')) {
        final parent = p.posix.dirname(path);
        final skillId = parent == '.'
            ? fullName.split('/').last
            : p.posix.basename(parent);
        found.add(
          RepoDiscoveredSkill(
            id: skillId,
            repoFullName: fullName,
            filePath: path,
            downloadUrl:
                'https://raw.githubusercontent.com/$fullName/HEAD/$path',
          ),
        );
      }
    }
    return found;
  }

  Future<AgentSkill> installDiscoveredSkill(
    RepoDiscoveredSkill discovered, {
    String? githubToken,
  }) async {
    final uri = Uri.parse(discovered.downloadUrl);
    final headers = <String, String>{
      if (githubToken != null && githubToken.trim().isNotEmpty)
        'Authorization': 'Bearer ${githubToken.trim()}',
    };
    final res = await _http
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode >= 300) {
      throw Exception(
        'Failed to download ${discovered.filePath}: HTTP ${res.statusCode}',
      );
    }
    final parsed = AgentSkill.parseSkillMarkdown(
      id: discovered.id,
      rawMarkdown: res.body,
      sourceRepo: discovered.repoFullName,
    );
    return saveSkill(
      existingId: discovered.id,
      name: parsed.name,
      description: parsed.description,
      instructions: parsed.instructions,
      enabled: true,
      sourceRepo: discovered.repoFullName,
    );
  }

  /// Renders enabled skills cleanly for system prompt injection; matches full
  /// instructions when the prompt references the skill or shares topic keywords.
  static String formatPromptSkillsBlock({
    required List<AgentSkill> skills,
    required String userPrompt,
  }) {
    final enabled = skills.where((s) => s.enabled).toList();
    if (enabled.isEmpty) return '';

    final lowerPrompt = userPrompt.toLowerCase();
    final buf = StringBuffer('Available Active Skills:\n');
    final matchedFull = <AgentSkill>[];

    for (final s in enabled) {
      buf.writeln('- ${s.name} (/${s.id}): ${s.description}');
      final explicitInvoke =
          lowerPrompt.contains('/${s.id.toLowerCase()}') ||
          lowerPrompt.contains(s.name.toLowerCase());
      final descWords = s.description
          .toLowerCase()
          .split(RegExp(r'[^a-z0-9]+'))
          .where((w) => w.length >= 4);
      final keywordHit = descWords.any((w) => lowerPrompt.contains(w));
      if (explicitInvoke || keywordHit) {
        matchedFull.add(s);
      }
    }

    if (matchedFull.isNotEmpty) {
      buf.writeln('\nActivated Skill Instructions:');
      for (final s in matchedFull.take(4)) {
        buf.writeln('### Skill: ${s.name}');
        buf.writeln(s.instructions.trim());
        buf.writeln();
      }
    }
    return buf.toString().trim();
  }
}
