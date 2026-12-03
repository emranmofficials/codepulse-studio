import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../models/feature_models.dart';
import '../providers/app_providers.dart';

class NotesScreen extends ConsumerStatefulWidget {
  const NotesScreen({super.key});

  @override
  ConsumerState<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends ConsumerState<NotesScreen> {
  String _search = '';
  bool _projectOnly = false;
  static const _uuid = Uuid();

  Future<void> _openEditorSheet({NoteItem? existing}) async {
    final activeProj = ref.read(workspaceProvider).activeProject;
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final bodyCtrl = TextEditingController(text: existing?.content ?? '');
    final todoInputCtrl = TextEditingController();
    final todos = List<NoteTodoItem>.from(existing?.todos ?? const []);
    var linkToProject = existing?.projectId != null || (_projectOnly && activeProj != null);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.viewInsetsOf(ctx).bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  existing == null ? 'New Note & To-Do' : 'Edit Note',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    hintText: 'Architecture notes or task list…',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: bodyCtrl,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Markdown Notes',
                    hintText: 'Write ideas, specs, or API notes…',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: todoInputCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Add To-Do Item',
                          hintText: 'Implement dark mode…',
                        ),
                        onSubmitted: (_) {
                          final txt = todoInputCtrl.text.trim();
                          if (txt.isEmpty) return;
                          setSheetState(() {
                            todos.add(NoteTodoItem(id: _uuid.v4(), text: txt));
                            todoInputCtrl.clear();
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Add checklist item',
                      onPressed: () {
                        final txt = todoInputCtrl.text.trim();
                        if (txt.isEmpty) return;
                        setSheetState(() {
                          todos.add(NoteTodoItem(id: _uuid.v4(), text: txt));
                          todoInputCtrl.clear();
                        });
                      },
                      icon: const Icon(Icons.add_task_rounded),
                    ),
                  ],
                ),
                if (todos.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (var i = 0; i < todos.length; i++)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: todos[i].done,
                      title: Text(todos[i].text),
                      secondary: IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setSheetState(() => todos.removeAt(i)),
                      ),
                      onChanged: (v) => setSheetState(() {
                        todos[i] = todos[i].copyWith(done: v ?? false);
                      }),
                    ),
                ],
                if (activeProj != null)
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Bind to ${activeProj.name}'),
                    value: linkToProject,
                    onChanged: (v) => setSheetState(() => linkToProject = v),
                  ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () async {
                        await ref.read(notesProvider.notifier).saveNote(
                              existingId: existing?.id,
                              title: titleCtrl.text,
                              content: bodyCtrl.text,
                              projectId: linkToProject ? activeProj?.id : null,
                              isPinned: existing?.isPinned ?? false,
                              todos: todos,
                            );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      child: const Text('Save Note'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );

    titleCtrl.dispose();
    bodyCtrl.dispose();
    todoInputCtrl.dispose();
  }

  Future<void> _sendToAgent(NoteItem note) async {
    final buf = StringBuffer('Work on this note/specification:\n# ${note.title}\n');
    if (note.content.trim().isNotEmpty) {
      buf.writeln(note.content.trim());
    }
    if (note.todos.isNotEmpty) {
      buf.writeln('\nChecklist:');
      for (final t in note.todos) {
        buf.writeln('- [${t.done ? 'x' : ' '}] ${t.text}');
      }
    }
    await ref.read(agentSessionProvider.notifier).sendPrompt(buf.toString());
    if (mounted) {
      context.go(AppRoutes.agent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notes = ref.watch(notesProvider);
    final activeProj =
        ref.watch(workspaceProvider.select((w) => w.activeProject));
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    final filtered = notes.where((n) {
      if (_projectOnly && activeProj != null && n.projectId != activeProj.id) {
        return false;
      }
      if (_search.trim().isEmpty) return true;
      final q = _search.toLowerCase();
      return n.title.toLowerCase().contains(q) ||
          n.content.toLowerCase().contains(q) ||
          n.todos.any((t) => t.text.toLowerCase().contains(q));
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notes & To-Do'),
        actions: [
          if (activeProj != null)
            FilterChip(
              label: Text(activeProj.name),
              selected: _projectOnly,
              onSelected: (v) => setState(() => _projectOnly = v),
            ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditorSheet(),
        icon: const Icon(Icons.note_add_outlined),
        label: const Text('New Note'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search notes or checklist items…',
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      'No notes yet.\nTap "New Note" to capture specs or tasks.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final note = filtered[index];
                      final doneCount = note.todos.where((t) => t.done).length;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  if (note.isPinned)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: Icon(
                                        Icons.push_pin_rounded,
                                        size: 16,
                                        color: scheme.primary,
                                      ),
                                    ),
                                  Expanded(
                                    child: Text(
                                      note.title,
                                      style: textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: note.isPinned ? 'Unpin' : 'Pin',
                                    icon: Icon(
                                      note.isPinned
                                          ? Icons.push_pin_rounded
                                          : Icons.push_pin_outlined,
                                      size: 18,
                                    ),
                                    onPressed: () => ref
                                        .read(notesProvider.notifier)
                                        .togglePin(note),
                                  ),
                                  IconButton(
                                    tooltip: 'Send to Agent',
                                    icon: Icon(
                                      Icons.auto_awesome_outlined,
                                      size: 18,
                                      color: scheme.primary,
                                    ),
                                    onPressed: () => _sendToAgent(note),
                                  ),
                                  IconButton(
                                    tooltip: 'Edit',
                                    icon: const Icon(Icons.edit_outlined, size: 18),
                                    onPressed: () =>
                                        _openEditorSheet(existing: note),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete',
                                    icon: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: scheme.error,
                                    ),
                                    onPressed: () => ref
                                        .read(notesProvider.notifier)
                                        .deleteNote(note.id),
                                  ),
                                ],
                              ),
                              if (note.content.trim().isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  note.content.trim(),
                                  style: textTheme.bodyMedium,
                                ),
                              ],
                              if (note.todos.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  'Tasks ($doneCount/${note.todos.length})',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: pulse.cyanTelemetry,
                                  ),
                                ),
                                for (final todo in note.todos)
                                  CheckboxListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    value: todo.done,
                                    title: Text(
                                      todo.text,
                                      style: textTheme.bodySmall?.copyWith(
                                        decoration: todo.done
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                    onChanged: (_) => ref
                                        .read(notesProvider.notifier)
                                        .toggleTodo(note, todo.id),
                                  ),
                              ],
                              const SizedBox(height: 4),
                              Text(
                                DateFormat('MMM d, HH:mm').format(note.updatedAt),
                                style: textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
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
