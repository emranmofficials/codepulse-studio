import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../core/theme/app_theme.dart';
import '../models/feature_models.dart';
import '../providers/app_providers.dart';

class MemoryCheckpointsScreen extends ConsumerStatefulWidget {
  const MemoryCheckpointsScreen({super.key});

  @override
  ConsumerState<MemoryCheckpointsScreen> createState() =>
      _MemoryCheckpointsScreenState();
}

class _MemoryCheckpointsScreenState
    extends ConsumerState<MemoryCheckpointsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _showAddMemoryDialog({MemoryEntry? existing}) async {
    final activeProj = ref.read(workspaceProvider).activeProject;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final bodyCtrl = TextEditingController(text: existing?.content ?? '');
    var scope = existing?.scope ?? MemoryScope.project;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Add Agent Memory' : 'Edit Memory'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedButton<MemoryScope>(
                  segments: const [
                    ButtonSegment(
                      value: MemoryScope.project,
                      label: Text('Project'),
                    ),
                    ButtonSegment(
                      value: MemoryScope.global,
                      label: Text('Global'),
                    ),
                  ],
                  selected: {scope},
                  onSelectionChanged: (s) =>
                      setDialogState(() => scope = s.first),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Memory Key / Title',
                    hintText: 'Use Tailwind CDN, API URL…',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyCtrl,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Fact / Rule / Preference',
                    hintText: 'Injected automatically into ContextBuilder…',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                if (bodyCtrl.text.trim().isEmpty) return;
                await ref.read(memoryProvider.notifier).addMemory(
                      existingId: existing?.id,
                      scope: scope,
                      projectId: activeProj?.id,
                      title: titleCtrl.text,
                      content: bodyCtrl.text,
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    titleCtrl.dispose();
    bodyCtrl.dispose();
  }

  Future<void> _createCheckpointDialog() async {
    final labelCtrl = TextEditingController(
      text: 'Checkpoint ${DateFormat('MMM d HH:mm').format(DateTime.now())}',
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save Workspace Checkpoint'),
        content: TextField(
          controller: labelCtrl,
          decoration: const InputDecoration(
            labelText: 'Checkpoint Label',
            hintText: 'Before auth refactor…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final snap = await ref
                  .read(checkpointsProvider.notifier)
                  .createCheckpoint(label: labelCtrl.text);
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              if (snap != null && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Saved "${snap.label}" (${snap.filesCount} files).',
                    ),
                  ),
                );
              }
            },
            child: const Text('Save Snapshot'),
          ),
        ],
      ),
    );
    labelCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final memories = ref.watch(memoryProvider);
    final snapshots = ref.watch(checkpointsProvider);
    final activeProj =
        ref.watch(workspaceProvider.select((w) => w.activeProject));
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Memory & Checkpoints'),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: [
            Tab(text: 'Agent Memory (${memories.length})'),
            Tab(text: 'Checkpoints (${snapshots.length})'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          // Tab 1: Persistent Agent Memory
          Scaffold(
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _showAddMemoryDialog(),
              icon: const Icon(Icons.psychology_outlined),
              label: const Text('Add Memory'),
            ),
            body: memories.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No saved memories yet.\nType `/remember <fact>` in chat or tap Add Memory.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                    itemCount: memories.length,
                    itemBuilder: (context, index) {
                      final m = memories[index];
                      final isGlobal = m.scope == MemoryScope.global;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  m.title,
                                  style: textTheme.titleSmall,
                                ),
                              ),
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  isGlobal ? 'Global' : 'Project',
                                  style: textTheme.labelSmall,
                                ),
                              ),
                            ],
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(m.content),
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) {
                              if (v == 'edit') {
                                _showAddMemoryDialog(existing: m);
                              } else if (v == 'delete') {
                                ref
                                    .read(memoryProvider.notifier)
                                    .deleteMemory(m.id);
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(value: 'edit', child: Text('Edit')),
                              PopupMenuItem(value: 'delete', child: Text('Delete')),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          // Tab 2: Workspace Checkpoints & Rollback
          Scaffold(
            floatingActionButton: FloatingActionButton.extended(
              onPressed: activeProj == null ? null : _createCheckpointDialog,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Save Checkpoint'),
            ),
            body: snapshots.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No workspace snapshots for ${activeProj?.name ?? 'project'}.\nSave a checkpoint before risky refactors.',
                        textAlign: TextAlign.center,
                        style: textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
                    itemCount: snapshots.length,
                    itemBuilder: (context, index) {
                      final snap = snapshots[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          leading: Icon(
                            Icons.history_toggle_off_rounded,
                            color: pulse.cyanTelemetry,
                          ),
                          title: Text(snap.label),
                          subtitle: Text(
                            '${snap.filesCount} files · ${DateFormat('MMM d, HH:mm:ss').format(snap.createdAt)}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FilledButton.tonal(
                                onPressed: () async {
                                  final count = await ref
                                      .read(checkpointsProvider.notifier)
                                      .restoreCheckpoint(snap);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Restored $count files from "${snap.label}".',
                                      ),
                                    ),
                                  );
                                },
                                child: const Text('Restore'),
                              ),
                              IconButton(
                                tooltip: 'Delete Checkpoint',
                                icon: Icon(
                                  Icons.delete_outline,
                                  color: scheme.error,
                                ),
                                onPressed: () => ref
                                    .read(checkpointsProvider.notifier)
                                    .deleteCheckpoint(snap.id),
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
}
