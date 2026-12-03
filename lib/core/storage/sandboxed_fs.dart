import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/project_models.dart';
import 'database_service.dart';

class SecurityPathException implements Exception {
  SecurityPathException(this.message);
  final String message;
  @override
  String toString() => 'SecurityPathException: $message';
}

/// Sandboxed project filesystem with path-traversal protection, atomic writes,
/// pre-edit backup snapshots, templates, cross-project copy/paste, and ZIP I/O.
class SandboxedFileSystem {
  SandboxedFileSystem({required DatabaseService db}) : _db = db;

  final DatabaseService _db;
  static const _uuid = Uuid();

  Future<Directory> getWorkspacesRoot() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'codepulse_workspaces'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Resolves [relativePath] safely inside [projectRoot], rejecting path traversal.
  String resolveSafePath(String projectRoot, String relativePath) {
    final cleanRel = relativePath
        .replaceAll('\\', '/')
        .replaceFirst(RegExp(r'^/+'), '')
        .trim();
    if (cleanRel.isEmpty) {
      return p.canonicalize(projectRoot);
    }
    final canonicalRoot = p.canonicalize(projectRoot);
    final candidate = p.canonicalize(p.join(canonicalRoot, cleanRel));
    if (candidate != canonicalRoot &&
        !candidate.startsWith('$canonicalRoot${Platform.pathSeparator}')) {
      throw SecurityPathException(
        'Access denied: "$relativePath" escapes workspace sandbox.',
      );
    }
    return candidate;
  }

  String toRelativePath(String projectRoot, String absolutePath) {
    final canonicalRoot = p.canonicalize(projectRoot);
    final canonicalTarget = p.canonicalize(absolutePath);
    return p
        .relative(canonicalTarget, from: canonicalRoot)
        .replaceAll('\\', '/');
  }

  Future<List<ProjectFileEntry>> listDirectory(
    String projectRoot, {
    String relativeDir = '',
  }) async {
    final absDir = resolveSafePath(projectRoot, relativeDir);
    final dir = Directory(absDir);
    if (!await dir.exists()) return const [];

    final entities = await dir.list(followLinks: false).toList();
    final entries = <ProjectFileEntry>[];
    for (final entity in entities) {
      final stat = await entity.stat();
      final name = p.basename(entity.path);
      if (name.startsWith('.codepulse_')) continue;
      entries.add(
        ProjectFileEntry(
          relativePath: toRelativePath(projectRoot, entity.path),
          name: name,
          isDirectory: entity is Directory,
          sizeBytes: stat.size,
          modifiedAt: stat.modified,
        ),
      );
    }
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  Future<List<String>> listAllFiles(String projectRoot) async {
    final root = Directory(p.canonicalize(projectRoot));
    if (!await root.exists()) return const [];
    final out = <String>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        final rel = toRelativePath(projectRoot, entity.path);
        if (!rel.startsWith('.codepulse_')) {
          out.add(rel);
        }
      }
    }
    out.sort();
    return out;
  }

  Future<bool> exists(String projectRoot, String relativePath) async {
    final abs = resolveSafePath(projectRoot, relativePath);
    return await File(abs).exists() || await Directory(abs).exists();
  }

  Future<String> readFile(String projectRoot, String relativePath) async {
    final abs = resolveSafePath(projectRoot, relativePath);
    final file = File(abs);
    if (!await file.exists()) {
      throw FileSystemException('File not found', relativePath);
    }
    return file.readAsString();
  }

  /// Writes [content] atomically via a temporary sibling file and records a
  /// pre-edit backup snapshot if the file already existed or is tracked.
  Future<FileBackup?> writeFileAtomic({
    required String projectId,
    required String projectRoot,
    required String relativePath,
    required String content,
    String reason = 'Edit',
  }) async {
    final abs = resolveSafePath(projectRoot, relativePath);
    final target = File(abs);
    await target.parent.create(recursive: true);

    String previousContent = '';
    final existed = await target.exists();
    if (existed) {
      previousContent = await target.readAsString();
    }

    final tmp = File('$abs.tmp_${DateTime.now().microsecondsSinceEpoch}');
    await tmp.writeAsString(content, flush: true);
    await tmp.rename(abs);

    FileBackup? backup;
    if (existed && previousContent != content) {
      backup = FileBackup(
        id: _uuid.v4(),
        projectId: projectId,
        relativePath: relativePath.replaceAll('\\', '/'),
        previousContent: previousContent,
        newContent: content,
        reason: reason,
        createdAt: DateTime.now(),
      );
      await _db.insertBackup(backup);
    }
    return backup;
  }

  Future<void> createDirectory(String projectRoot, String relativePath) async {
    final abs = resolveSafePath(projectRoot, relativePath);
    await Directory(abs).create(recursive: true);
  }

  Future<void> deleteEntry(String projectRoot, String relativePath) async {
    final abs = resolveSafePath(projectRoot, relativePath);
    if (abs == p.canonicalize(projectRoot)) {
      throw SecurityPathException('Cannot delete workspace root.');
    }
    final dir = Directory(abs);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
      return;
    }
    final file = File(abs);
    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> renameEntry(
    String projectRoot,
    String oldRelativePath,
    String newRelativePath,
  ) async {
    final oldAbs = resolveSafePath(projectRoot, oldRelativePath);
    final newAbs = resolveSafePath(projectRoot, newRelativePath);
    final dir = Directory(oldAbs);
    if (await dir.exists()) {
      await Directory(newAbs).parent.create(recursive: true);
      await dir.rename(newAbs);
      return;
    }
    final file = File(oldAbs);
    if (await file.exists()) {
      await File(newAbs).parent.create(recursive: true);
      await file.rename(newAbs);
    }
  }

  /// Copies a file or directory from [ref] into [targetProjectRoot]/[targetDir].
  Future<void> copyAcrossProjects({
    required ClipboardFileRef ref,
    required String targetProjectRoot,
    String targetDir = '',
  }) async {
    final sourceAbs = resolveSafePath(ref.sourceRootPath, ref.relativePath);
    final baseName = p.basename(sourceAbs);
    final destRel = targetDir.isEmpty
        ? baseName
        : p.posix.join(targetDir, baseName);
    final destAbs = resolveSafePath(targetProjectRoot, destRel);

    if (ref.isDirectory) {
      await _copyDirRecursive(Directory(sourceAbs), Directory(destAbs));
    } else {
      await File(destAbs).parent.create(recursive: true);
      await File(sourceAbs).copy(destAbs);
    }
  }

  Future<void> _copyDirRecursive(Directory src, Directory dst) async {
    if (!await dst.exists()) {
      await dst.create(recursive: true);
    }
    await for (final entity in src.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (entity is Directory) {
        await _copyDirRecursive(entity, Directory(p.join(dst.path, name)));
      } else if (entity is File) {
        await entity.copy(p.join(dst.path, name));
      }
    }
  }

  Future<void> importZipBytes({
    required String projectRoot,
    required List<int> zipBytes,
    bool stripSingleTopDir = false,
  }) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    String? singleTopPrefix;
    if (stripSingleTopDir) {
      final roots = <String>{};
      for (final file in archive) {
        if (!file.isFile) continue;
        final normalized = file.name.replaceAll('\\', '/');
        final slash = normalized.indexOf('/');
        if (slash > 0) {
          roots.add(normalized.substring(0, slash + 1));
        } else {
          roots.clear();
          break;
        }
      }
      if (roots.length == 1) {
        singleTopPrefix = roots.first;
      }
    }

    for (final file in archive) {
      if (!file.isFile) continue;
      var relName = file.name.replaceAll('\\', '/');
      if (singleTopPrefix != null && relName.startsWith(singleTopPrefix)) {
        relName = relName.substring(singleTopPrefix.length);
      }
      if (relName.isEmpty) continue;
      final safeAbs = resolveSafePath(projectRoot, relName);
      final outFile = File(safeAbs);
      await outFile.parent.create(recursive: true);
      await outFile.writeAsBytes(file.content as List<int>, flush: true);
    }
  }

  Future<List<int>> exportProjectAsZip(String projectRoot) async {
    final archive = Archive();
    final files = await listAllFiles(projectRoot);
    for (final rel in files) {
      final abs = resolveSafePath(projectRoot, rel);
      final bytes = await File(abs).readAsBytes();
      archive.addFile(ArchiveFile(rel, bytes.length, bytes));
    }
    return ZipEncoder().encode(archive) ?? const [];
  }

  Future<void> scaffoldTemplate({
    required String projectId,
    required String projectRoot,
    required ProjectTemplate template,
    required String projectName,
  }) async {
    await Directory(projectRoot).create(recursive: true);
    switch (template) {
      case ProjectTemplate.empty:
      case ProjectTemplate.zipImport:
        return;
      case ProjectTemplate.blankWeb:
        await _writeTemplateFile(
          projectId,
          projectRoot,
          'index.html',
          _blankHtml(projectName),
        );
        await _writeTemplateFile(
          projectId,
          projectRoot,
          'styles.css',
          _blankCss(),
        );
        await _writeTemplateFile(
          projectId,
          projectRoot,
          'app.js',
          _blankJs(projectName),
        );
      case ProjectTemplate.landingPage:
        await _writeTemplateFile(
          projectId,
          projectRoot,
          'index.html',
          _landingHtml(projectName),
        );
        await _writeTemplateFile(
          projectId,
          projectRoot,
          'styles.css',
          _landingCss(),
        );
        await _writeTemplateFile(
          projectId,
          projectRoot,
          'app.js',
          _landingJs(),
        );
      case ProjectTemplate.dashboard:
        await _writeTemplateFile(
          projectId,
          projectRoot,
          'index.html',
          _dashboardHtml(projectName),
        );
        await _writeTemplateFile(
          projectId,
          projectRoot,
          'styles.css',
          _dashboardCss(),
        );
        await _writeTemplateFile(
          projectId,
          projectRoot,
          'app.js',
          _dashboardJs(),
        );
    }
  }

  Future<void> _writeTemplateFile(
    String projectId,
    String projectRoot,
    String path,
    String content,
  ) {
    return writeFileAtomic(
      projectId: projectId,
      projectRoot: projectRoot,
      relativePath: path,
      content: content,
      reason: 'Template scaffold',
    );
  }

  String _blankHtml(String name) =>
      '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>$name</title>
  <link rel="stylesheet" href="styles.css" />
</head>
<body>
  <main class="shell">
    <span class="badge">CodePulse Workspace</span>
    <h1>$name</h1>
    <p>Ready to build. Ask the CodePulse Agent to evolve this project.</p>
    <button id="pulseBtn">Run Interactive Pulse</button>
    <pre id="output"></pre>
  </main>
  <script src="app.js"></script>
</body>
</html>
''';

  String _blankCss() => ''':root {
  color-scheme: dark;
  --bg: #090a0f;
  --panel: #131622;
  --accent: #8b5cf6;
  --emerald: #10b981;
  --text: #f1f5f9;
}
* { box-sizing: border-box; }
body {
  margin: 0;
  min-height: 100vh;
  font-family: system-ui, -apple-system, sans-serif;
  background: var(--bg);
  color: var(--text);
  display: grid;
  place-items: center;
  padding: 24px;
}
.shell {
  max-width: 560px;
  width: 100%;
  background: var(--panel);
  border: 1px solid #262b3e;
  border-radius: 16px;
  padding: 28px;
}
.badge {
  display: inline-block;
  font-size: 12px;
  padding: 4px 10px;
  border-radius: 999px;
  background: #2e1e59;
  color: #ddd6fe;
}
button {
  margin-top: 12px;
  background: var(--accent);
  color: white;
  border: 0;
  padding: 10px 18px;
  border-radius: 10px;
  font-weight: 600;
  cursor: pointer;
}
''';

  String _blankJs(String name) => '''console.log('$name initialized');
document.getElementById('pulseBtn')?.addEventListener('click', () => {
  const out = document.getElementById('output');
  const now = new Date().toLocaleTimeString();
  out.textContent = 'Pulse OK @ ' + now;
  console.log('Pulse triggered at', now);
});
''';

  String _landingHtml(String name) =>
      '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>$name — Launch</title>
  <link rel="stylesheet" href="styles.css" />
</head>
<body>
  <header class="nav">
    <strong>$name</strong>
    <a href="#features">Features</a>
  </header>
  <section class="hero">
    <h1>Ship faster with $name</h1>
    <p>A crisp responsive landing starter generated inside CodePulse Studio.</p>
    <button id="ctaBtn">Get Started</button>
  </section>
  <section id="features" class="grid">
    <article class="card"><h3>Fast Runtime</h3><p>Sub-second local WebView preview.</p></article>
    <article class="card"><h3>Clean Tokens</h3><p>Responsive CSS variables out of the box.</p></article>
    <article class="card"><h3>Agent Ready</h3><p>Extend sections with a single prompt.</p></article>
  </section>
  <script src="app.js"></script>
</body>
</html>
''';

  String _landingCss() => '''body {
  margin: 0;
  font-family: system-ui, sans-serif;
  background: #090a0f;
  color: #f8fafc;
}
.nav {
  display: flex;
  justify-content: space-between;
  padding: 18px 24px;
  border-bottom: 1px solid #1e2232;
}
.nav a { color: #a78bfa; text-decoration: none; }
.hero {
  text-align: center;
  padding: 64px 24px 40px;
}
.hero button {
  background: linear-gradient(135deg, #8b5cf6, #10b981);
  color: white;
  border: 0;
  padding: 12px 24px;
  border-radius: 12px;
  font-weight: 700;
}
.grid {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(220px, 1fr));
  gap: 16px;
  padding: 24px;
  max-width: 960px;
  margin: auto;
}
.card {
  background: #131622;
  border: 1px solid #262b3e;
  border-radius: 14px;
  padding: 20px;
}
''';

  String _landingJs() =>
      '''document.getElementById('ctaBtn')?.addEventListener('click', () => {
  console.log('CTA clicked');
  alert('Welcome to CodePulse Landing!');
});
''';

  String _dashboardHtml(String name) =>
      '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>$name Dashboard</title>
  <link rel="stylesheet" href="styles.css" />
</head>
<body>
  <div class="layout">
    <header class="topbar">
      <h2>$name</h2>
      <span id="statusPill" class="pill">Live</span>
    </header>
    <section class="kpis" id="kpiGrid"></section>
    <section class="panel">
      <h3>Throughput Trend</h3>
      <canvas id="trendChart" width="600" height="220"></canvas>
    </section>
  </div>
  <script src="app.js"></script>
</body>
</html>
''';

  String _dashboardCss() => '''body {
  margin: 0;
  font-family: system-ui, sans-serif;
  background: #090a0f;
  color: #f1f5f9;
}
.layout { max-width: 960px; margin: auto; padding: 20px; }
.topbar { display: flex; justify-content: space-between; align-items: center; }
.pill {
  background: #0b3b2b;
  color: #34d399;
  padding: 4px 12px;
  border-radius: 999px;
  font-size: 12px;
}
.kpis {
  display: grid;
  grid-template-columns: repeat(auto-fit, minmax(160px, 1fr));
  gap: 12px;
  margin: 18px 0;
}
.kpi, .panel {
  background: #131622;
  border: 1px solid #262b3e;
  border-radius: 14px;
  padding: 16px;
}
.kpi strong { font-size: 24px; color: #a78bfa; }
canvas { width: 100%; height: auto; }
''';

  String _dashboardJs() => '''const kpis = [
  { label: 'Active Builds', value: '128' },
  { label: 'Pass Rate', value: '99.4%' },
  { label: 'Avg Latency', value: '142ms' }
];
const grid = document.getElementById('kpiGrid');
kpis.forEach((k) => {
  const el = document.createElement('div');
  el.className = 'kpi';
  el.innerHTML = '<div>' + k.label + '</div><strong>' + k.value + '</strong>';
  grid.appendChild(el);
});
const canvas = document.getElementById('trendChart');
if (canvas?.getContext) {
  const ctx = canvas.getContext('2d');
  const pts = [40, 68, 55, 92, 110, 88, 134, 152];
  ctx.strokeStyle = '#10b981';
  ctx.lineWidth = 3;
  ctx.beginPath();
  pts.forEach((v, i) => {
    const x = 24 + i * 76;
    const y = 190 - v;
    if (i === 0) ctx.moveTo(x, y); else ctx.lineTo(x, y);
  });
  ctx.stroke();
}
console.log('Dashboard rendered');
''';
}
