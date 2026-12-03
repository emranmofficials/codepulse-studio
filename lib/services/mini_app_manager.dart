import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class MiniAppManifest {
  const MiniAppManifest({
    required this.id,
    required this.name,
    required this.version,
    required this.description,
    required this.entry,
    required this.folderPath,
    this.permissions = const [],
    this.grantedPermissions = const {},
    this.warnings = const [],
    this.errors = const [],
  });

  final String id;
  final String name;
  final String version;
  final String description;
  final String entry;
  final String folderPath;
  final List<String> permissions;
  final Set<String> grantedPermissions;
  final List<String> warnings;
  final List<String> errors;

  bool get isValid => errors.isEmpty;

  static final idRegex = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,99}$');
  static const knownPermissions = {
    'storage',
    'clipboard',
    'network',
    'notifications',
    'mcp',
    'localhost',
  };

  MiniAppManifest copyWith({
    Set<String>? grantedPermissions,
    List<String>? warnings,
    List<String>? errors,
  }) => MiniAppManifest(
    id: id,
    name: name,
    version: version,
    description: description,
    entry: entry,
    folderPath: folderPath,
    permissions: permissions,
    grantedPermissions: grantedPermissions ?? this.grantedPermissions,
    warnings: warnings ?? this.warnings,
    errors: errors ?? this.errors,
  );

  static ({List<String> errors, List<String> warnings}) validateManifestMap(
    Map<String, Object?> map, {
    bool entryExists = true,
  }) {
    final errors = <String>[];
    final warnings = <String>[];

    final id = (map['id'] as String?)?.trim() ?? '';
    final name = (map['name'] as String?)?.trim() ?? '';
    final entry = ((map['entry'] as String?) ?? 'index.html').trim();

    if (id.isEmpty) {
      errors.add('Missing required manifest field: "id".');
    } else if (!idRegex.hasMatch(id)) {
      errors.add(
        'Invalid "id": use alphanumeric, dot, underscore, or hyphen only.',
      );
    }

    if (name.isEmpty) {
      errors.add('Missing required manifest field: "name".');
    }

    if (entry.isEmpty || entry.startsWith('/') || entry.contains('..')) {
      errors.add('Entry file "$entry" must be a safe relative path.');
    } else if (!entryExists) {
      errors.add('Entry file "$entry" was not found in the mini-app folder.');
    }

    final rawPerms = map['permissions'];
    final permList = <String>[];
    if (rawPerms is List) {
      for (final item in rawPerms) {
        if (item is String && item.trim().isNotEmpty) {
          permList.add(item.trim());
        }
      }
    } else if (rawPerms is Map) {
      for (final k in rawPerms.keys) {
        permList.add(k.toString().trim());
      }
    }

    for (final perm in permList) {
      final baseName = perm.split(':').first.toLowerCase();
      if (!knownPermissions.contains(baseName)) {
        warnings.add('Unknown permission "$perm" will be ignored.');
      }
    }

    return (errors: errors, warnings: warnings);
  }

  static MiniAppManifest fromJsonMap(
    Map<String, Object?> map, {
    required String folderPath,
    bool entryExists = true,
    Set<String> grantedPermissions = const {},
  }) {
    final validation = validateManifestMap(map, entryExists: entryExists);
    final rawPerms = map['permissions'];
    final perms = <String>[];
    if (rawPerms is List) {
      for (final item in rawPerms) {
        if (item is String && item.trim().isNotEmpty) perms.add(item.trim());
      }
    } else if (rawPerms is Map) {
      for (final k in rawPerms.keys) {
        perms.add(k.toString().trim());
      }
    }

    return MiniAppManifest(
      id: ((map['id'] as String?) ?? p.basename(folderPath)).trim(),
      name: ((map['name'] as String?) ?? p.basename(folderPath)).trim(),
      version: ((map['version'] as String?) ?? '1.0.0').trim(),
      description: ((map['description'] as String?) ?? '').trim(),
      entry: ((map['entry'] as String?) ?? 'index.html').trim(),
      folderPath: folderPath,
      permissions: perms,
      grantedPermissions: grantedPermissions,
      warnings: validation.warnings,
      errors: validation.errors,
    );
  }
}

/// Standalone Mini-Apps runtime, manifest validator, and per-app isolated KV store
/// ported from AntiGem's MiniApps engine inside CodePulse Studio.
class MiniAppManager {
  MiniAppManager({Directory? overrideRoot}) : _overrideRoot = overrideRoot;

  final Directory? _overrideRoot;

  Future<Directory> getAppsRoot() async {
    final base = _overrideRoot ?? await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'codepulse_mini_apps'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Directory> getAppDataDir(String id) async {
    final base = _overrideRoot ?? await getApplicationDocumentsDirectory();
    final safeId = id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final dir = Directory(
      p.join(base.path, 'codepulse_mini_apps_data', safeId),
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<List<MiniAppManifest>> discoverAll() async {
    final root = await getAppsRoot();
    final entities = await root.list(followLinks: false).toList();
    final apps = <MiniAppManifest>[];
    for (final entity in entities) {
      if (entity is! Directory) continue;
      final manifestFile = File(p.join(entity.path, 'manifest.json'));
      if (!await manifestFile.exists()) continue;
      try {
        final raw = await manifestFile.readAsString();
        final map = Map<String, Object?>.from(jsonDecode(raw) as Map);
        final entryRel = ((map['entry'] as String?) ?? 'index.html').trim();
        final entryExists =
            !entryRel.startsWith('/') &&
            !entryRel.contains('..') &&
            await File(p.join(entity.path, entryRel)).exists();
        final appId = ((map['id'] as String?) ?? p.basename(entity.path))
            .trim();
        final granted = await loadGrantedPermissions(appId);
        apps.add(
          MiniAppManifest.fromJsonMap(
            map,
            folderPath: entity.path,
            entryExists: entryExists,
            grantedPermissions: granted,
          ),
        );
      } catch (e) {
        apps.add(
          MiniAppManifest(
            id: p.basename(entity.path),
            name: p.basename(entity.path),
            version: '0.0.0',
            description: 'Broken manifest.json',
            entry: 'index.html',
            folderPath: entity.path,
            errors: ['Invalid JSON in manifest.json: $e'],
          ),
        );
      }
    }
    apps.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return apps;
  }

  Future<MiniAppManifest> createStarterMiniApp({
    required String name,
    String description =
        'Interactive HTML/JS Mini-App with persistent KV store',
  }) async {
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final id =
        '${slug.isEmpty ? 'mini-app' : slug}-${DateTime.now().millisecondsSinceEpoch % 10000}';
    final root = await getAppsRoot();
    final folder = Directory(p.join(root.path, id));
    await folder.create(recursive: true);

    final manifestMap = <String, Object?>{
      'id': id,
      'name': name.trim().isEmpty ? 'Starter Mini-App' : name.trim(),
      'version': '1.0.0',
      'description': description,
      'entry': 'index.html',
      'permissions': ['storage', 'clipboard', 'notifications'],
    };

    await File(p.join(folder.path, 'manifest.json'))
        .writeAsString(const JsonEncoder.withIndent('  ').convert(manifestMap));
    await File(p.join(folder.path, 'index.html')).writeAsString('''
<!doctype html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>${manifestMap['name']}</title>
  <style>
    body { font-family: system-ui, sans-serif; background: #141414; color: #f3f4f6; margin: 0; padding: 24px; }
    .card { background: #1f1f23; border: 1px solid #333; border-radius: 16px; padding: 20px; max-width: 480px; margin: 0 auto; }
    h1 { margin-top: 0; font-size: 20px; color: #f0a04b; }
    .row { display: flex; gap: 10px; margin-top: 14px; }
    button { flex: 1; padding: 12px; border: 0; border-radius: 10px; background: #f0a04b; color: #111; font-weight: 700; cursor: pointer; }
    button.secondary { background: #2d2d34; color: #f3f4f6; }
    pre { background: #0d0d10; padding: 12px; border-radius: 10px; overflow: auto; font-size: 12px; }
  </style>
</head>
<body>
  <div class="card">
    <h1>${manifestMap['name']}</h1>
    <p id="status">Loading Mini-App SDK…</p>
    <h2 id="counter">Count: 0</h2>
    <div class="row">
      <button onclick="inc()">+1 Save KV</button>
      <button class="secondary" onclick="copyCount()">Copy</button>
    </div>
    <pre id="meta"></pre>
  </div>
  <script>
    let count = 0;
    async function boot() {
      const info = await window.CodePulse.info();
      document.getElementById('meta').textContent = JSON.stringify(info, null, 2);
      const saved = await window.CodePulse.kv.get('count');
      count = saved ? Number(saved) : 0;
      document.getElementById('counter').textContent = 'Count: ' + count;
      document.getElementById('status').textContent = 'SDK Ready (isolated KV + Permissions)';
    }
    async function inc() {
      count += 1;
      await window.CodePulse.kv.set('count', String(count));
      document.getElementById('counter').textContent = 'Count: ' + count;
      window.CodePulse.toast('Saved count = ' + count);
    }
    async function copyCount() {
      await window.CodePulse.clipboard.write('Count: ' + count);
      window.CodePulse.toast('Copied to clipboard');
    }
    window.addEventListener('DOMContentLoaded', boot);
  </script>
</body>
</html>
''');

    await saveGrantedPermissions(id, {'storage', 'clipboard', 'notifications'});
    return MiniAppManifest.fromJsonMap(
      manifestMap,
      folderPath: folder.path,
      entryExists: true,
      grantedPermissions: {'storage', 'clipboard', 'notifications'},
    );
  }

  Future<MiniAppManifest> installFromProject({
    required String projectRoot,
    required String name,
    String description = 'Installed from workspace project',
  }) async {
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final id = slug.isEmpty ? 'project-app' : slug;
    final appsRoot = await getAppsRoot();
    final destDir = Directory(p.join(appsRoot.path, id));
    if (await destDir.exists()) {
      await destDir.delete(recursive: true);
    }
    await destDir.create(recursive: true);

    final srcRoot = Directory(projectRoot);
    await for (final entity in srcRoot.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final rel = p.relative(entity.path, from: srcRoot.path);
      if (rel.startsWith('.codepulse')) continue;
      final targetFile = File(p.join(destDir.path, rel));
      await targetFile.parent.create(recursive: true);
      await entity.copy(targetFile.path);
    }

    final manifestFile = File(p.join(destDir.path, 'manifest.json'));
    Map<String, Object?> manifestMap;
    if (await manifestFile.exists()) {
      manifestMap = Map<String, Object?>.from(
        jsonDecode(await manifestFile.readAsString()) as Map,
      );
      manifestMap['id'] ??= id;
      manifestMap['name'] ??= name;
      manifestMap['entry'] ??= 'index.html';
    } else {
      manifestMap = {
        'id': id,
        'name': name,
        'version': '1.0.0',
        'description': description,
        'entry': 'index.html',
        'permissions': ['storage', 'clipboard', 'notifications'],
      };
      await manifestFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(manifestMap),
      );
    }

    final entryRel = ((manifestMap['entry'] as String?) ?? 'index.html').trim();
    final entryExists = await File(p.join(destDir.path, entryRel)).exists();
    final defaultGranted = <String>{'storage', 'notifications', 'clipboard'};
    await saveGrantedPermissions(id, defaultGranted);

    return MiniAppManifest.fromJsonMap(
      manifestMap,
      folderPath: destDir.path,
      entryExists: entryExists,
      grantedPermissions: defaultGranted,
    );
  }

  Future<Map<String, String>> loadKv(String id) async {
    final dir = await getAppDataDir(id);
    final file = File(p.join(dir.path, 'kv.json'));
    if (!await file.exists()) return {};
    try {
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> saveKv(String id, Map<String, String> kv) async {
    final dir = await getAppDataDir(id);
    final file = File(p.join(dir.path, 'kv.json'));
    await file.writeAsString(jsonEncode(kv));
  }

  Future<Set<String>> loadGrantedPermissions(String id) async {
    final dir = await getAppDataDir(id);
    final file = File(p.join(dir.path, 'perms.json'));
    if (!await file.exists()) return const {};
    try {
      final list = (jsonDecode(await file.readAsString()) as List<dynamic>)
          .cast<String>();
      return list.toSet();
    } catch (_) {
      return const {};
    }
  }

  Future<void> saveGrantedPermissions(String id, Set<String> perms) async {
    final dir = await getAppDataDir(id);
    final file = File(p.join(dir.path, 'perms.json'));
    await file.writeAsString(jsonEncode(perms.toList()));
  }

  Future<void> clearAppData(String id) async {
    final dir = await getAppDataDir(id);
    final kvFile = File(p.join(dir.path, 'kv.json'));
    if (await kvFile.exists()) {
      await kvFile.delete();
    }
  }

  Future<void> deleteMiniApp(String id, String folderPath) async {
    final dir = Directory(folderPath);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    final dataDir = await getAppDataDir(id);
    if (await dataDir.exists()) {
      await dataDir.delete(recursive: true);
    }
  }
}
