import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../models/project_models.dart';
import '../providers/app_providers.dart';
import '../widgets/app_shell.dart';

class FilesScreen extends ConsumerStatefulWidget {
  const FilesScreen({super.key});

  @override
  ConsumerState<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends ConsumerState<FilesScreen> {
  String _currentDir = '';
  List<ProjectFileEntry> _entries = const [];
  bool _loading = false;
  String? _lastProjectId;

  Future<void> _loadDir([String? dir]) async {
    final targetDir = dir ?? _currentDir;
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;
    setState(() => _loading = true);
    final entries = await ref
        .read(sandboxedFsProvider)
        .listDirectory(proj.rootPath, relativeDir: targetDir);
    if (!mounted) return;
    setState(() {
      _currentDir = targetDir;
      _entries = entries;
      _lastProjectId = proj.id;
      _loading = false;
    });
  }

  Future<void> _importFile() async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null) return;
    final fs = ref.read(sandboxedFsProvider);
    for (final pf in picked.files) {
      if (pf.path == null) continue;
      final content = await File(pf.path!).readAsString();
      final rel = _currentDir.isEmpty
          ? pf.name
          : p.posix.join(_currentDir, pf.name);
      await fs.writeFileAtomic(
        projectId: proj.id,
        projectRoot: proj.rootPath,
        relativePath: rel,
        content: content,
        reason: 'SAF File Import',
      );
    }
    await _loadDir();
  }

  Future<void> _exportZip() async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;
    final bytes =
        await ref.read(sandboxedFsProvider).exportProjectAsZip(proj.rootPath);
    final dir = await getApplicationDocumentsDirectory();
    final safeName = proj.name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final outPath = p.join(dir.path, '$safeName.zip');
    await File(outPath).writeAsBytes(bytes, flush: true);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Exported ZIP to $outPath')),
    );
  }

  Future<void> _createNewEntry({required bool isDir}) async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isDir ? 'New Folder' : 'New File'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: isDir ? 'e.g. components' : 'e.g. utils.js',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;

    final rel = _currentDir.isEmpty ? name : p.posix.join(_currentDir, name);
    final fs = ref.read(sandboxedFsProvider);
    if (isDir) {
      await fs.createDirectory(proj.rootPath, rel);
    } else {
      await fs.writeFileAtomic(
        projectId: proj.id,
        projectRoot: proj.rootPath,
        relativePath: rel,
        content: '',
        reason: 'Created file',
      );
    }
    await _loadDir();
  }

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(workspaceProvider.select((s) => s.projects));
    final activeProject =
        ref.watch(workspaceProvider.select((s) => s.activeProject));
    final clipboard = ref.watch(workspaceProvider.select((s) => s.clipboardRef));

    if (activeProject != null && _lastProjectId != activeProject.id && !_loading) {
      Future.microtask(() => _loadDir(''));
    }

    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width >= 840
            ? null
            : IconButton(
                tooltip: 'Open Drawer',
                onPressed: () => appShellScaffoldKey.currentState?.openDrawer(),
                icon: const Icon(Icons.menu_rounded),
              ),
        title: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: activeProject?.id,
            items: [
              for (final proj in projects)
                DropdownMenuItem(
                  value: proj.id,
                  child: Text(proj.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) async {
              if (id == null) return;
              await ref
                  .read(workspaceProvider.notifier)
                  .selectProjectAndSession(id);
              await _loadDir('');
            },
          ),
        ),
        actions: [
          if (clipboard != null)
            IconButton(
              tooltip: 'Paste ${p.basename(clipboard.relativePath)}',
              onPressed: () async {
                await ref
                    .read(workspaceProvider.notifier)
                    .pasteFromClipboard(targetDir: _currentDir);
                await _loadDir();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Pasted into workspace')),
                  );
                }
              },
              icon: Icon(Icons.content_paste_go, color: pulse.emeraldSuccess),
            ),
          IconButton(
            tooltip: 'Import File (SAF)',
            onPressed: _importFile,
            icon: const Icon(Icons.upload_file_outlined),
          ),
          PopupMenuButton<String>(
            onSelected: (val) {
              if (val == 'file') _createNewEntry(isDir: false);
              if (val == 'dir') _createNewEntry(isDir: true);
              if (val == 'zip') _exportZip();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'file', child: Text('New File')),
              PopupMenuItem(value: 'dir', child: Text('New Folder')),
              PopupMenuItem(value: 'zip', child: Text('Export Project ZIP')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // Breadcrumb path bar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: pulse.obsidianPanel,
            child: Row(
              children: [
                if (_currentDir.isNotEmpty)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      final parent = p.posix.dirname(_currentDir);
                      _loadDir(parent == '.' ? '' : parent);
                    },
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  ),
                Expanded(
                  child: Text(
                    _currentDir.isEmpty ? '/ (workspace root)' : '/$_currentDir',
                    style: pulse.monoStyle(context, color: pulse.cyanTelemetry),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Refresh',
                  onPressed: () => _loadDir(),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _entries.isEmpty
                    ? Center(
                        child: Text(
                          'Empty directory',
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _entries.length,
                        itemBuilder: (context, index) {
                          final entry = _entries[index];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: Icon(
                                entry.isDirectory
                                    ? Icons.folder_rounded
                                    : Icons.description_outlined,
                                color: entry.isDirectory
                                    ? pulse.amberWarning
                                    : scheme.primary,
                              ),
                              title: Text(entry.name),
                              subtitle: Text(
                                entry.isDirectory
                                    ? 'Folder'
                                    : '${entry.sizeBytes} B',
                                style: pulse.monoStyle(
                                  context,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              onTap: () {
                                if (entry.isDirectory) {
                                  _loadDir(entry.relativePath);
                                } else {
                                  context.push(
                                    AppRoutes.editor,
                                    extra: entry.relativePath,
                                  );
                                }
                              },
                              trailing: PopupMenuButton<String>(
                                onSelected: (action) async {
                                  if (action == 'copy') {
                                    ref
                                        .read(workspaceProvider.notifier)
                                        .copyToClipboard(entry);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          'Copied ${entry.name} (paste in any project)',
                                        ),
                                      ),
                                    );
                                  } else if (action == 'rename') {
                                    await _renameEntry(entry);
                                  } else if (action == 'delete') {
                                    await ref
                                        .read(sandboxedFsProvider)
                                        .deleteEntry(
                                          activeProject!.rootPath,
                                          entry.relativePath,
                                        );
                                    await _loadDir();
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'copy',
                                    child: Text('Copy (Cross-Project)'),
                                  ),
                                  PopupMenuItem(
                                    value: 'rename',
                                    child: Text('Rename'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Delete'),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Future<void> _renameEntry(ProjectFileEntry entry) async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;
    final ctrl = TextEditingController(text: entry.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newName == null || newName.isEmpty || newName == entry.name) return;
    final dir = p.posix.dirname(entry.relativePath);
    final newRel = dir == '.' ? newName : p.posix.join(dir, newName);
    await ref
        .read(sandboxedFsProvider)
        .renameEntry(proj.rootPath, entry.relativePath, newRel);
    await _loadDir();
  }
}
