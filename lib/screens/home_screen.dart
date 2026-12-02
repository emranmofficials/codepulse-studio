import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../models/project_models.dart';
import '../providers/app_providers.dart';
import '../widgets/app_shell.dart';
import '../widgets/codepulse_logo.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loading = ref.watch(workspaceProvider.select((s) => s.loading));
    final projects = ref.watch(workspaceProvider.select((s) => s.projects));
    final sessionsMap =
        ref.watch(workspaceProvider.select((s) => s.sessionsByProject));
    final activeProjectId =
        ref.watch(workspaceProvider.select((s) => s.activeProjectId));
    final activeSessionId =
        ref.watch(workspaceProvider.select((s) => s.activeSessionId));
    final activeProvider =
        ref.watch(providersProvider.select((p) => p.activeProvider));

    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width >= 840
            ? const Padding(
                padding: EdgeInsets.all(10),
                child: CodePulseLogo(size: 32),
              )
            : IconButton(
                tooltip: 'Open Drawer',
                onPressed: () => appShellScaffoldKey.currentState?.openDrawer(),
                icon: const Icon(Icons.menu_rounded),
              ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('CodePulse Studio'),
            Text(
              '${activeProvider.name} · ${activeProvider.selectedModel}',
              style: pulse.monoStyle(context, color: pulse.cyanTelemetry),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Providers & API Keys',
            onPressed: () => context.go(AppRoutes.providers),
            icon: Icon(
              activeProvider.hasKey
                  ? Icons.verified_user_outlined
                  : Icons.key_off_outlined,
              color: activeProvider.hasKey
                  ? pulse.emeraldSuccess
                  : pulse.amberWarning,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showNewProjectSheet(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Project'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : projects.isEmpty
              ? Center(
                  child: Text(
                    'No projects yet. Tap New Project to begin.',
                    style: textTheme.bodyLarge,
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  itemCount: projects.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Text(
                              'All Projects (${projects.length})',
                              style: textTheme.titleMedium,
                            ),
                            const Spacer(),
                            TextButton.icon(
                              onPressed: () => context.go(AppRoutes.agent),
                              icon: const Icon(Icons.auto_awesome, size: 18),
                              label: const Text('Open Agent'),
                            ),
                          ],
                        ),
                      );
                    }

                    final proj = projects[index - 1];
                    final sessions = sessionsMap[proj.id] ?? const [];
                    final isCurrent = proj.id == activeProjectId;
                    final updated =
                        DateFormat('MMM d, HH:mm').format(proj.updatedAt);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: isCurrent
                              ? scheme.primary
                              : scheme.outlineVariant,
                          width: isCurrent ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => ref
                                .read(workspaceProvider.notifier)
                                .toggleProjectExpanded(proj.id),
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: isCurrent
                                          ? scheme.primaryContainer
                                          : scheme.surfaceContainerHigh,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      Icons.terminal_rounded,
                                      color: isCurrent
                                          ? scheme.primary
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                proj.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: textTheme.titleMedium,
                                              ),
                                            ),
                                            if (isCurrent)
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color:
                                                      scheme.secondaryContainer,
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                ),
                                                child: Text(
                                                  'Active',
                                                  style: textTheme.labelSmall
                                                      ?.copyWith(
                                                    color: pulse.emeraldSuccess,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${sessions.length} session(s) · $updated',
                                          style: textTheme.bodySmall?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete project',
                                    onPressed: () =>
                                        _confirmDeleteProject(context, ref, proj),
                                    icon: Icon(
                                      Icons.delete_outline,
                                      color: scheme.onSurfaceVariant,
                                      size: 20,
                                    ),
                                  ),
                                  Icon(
                                    proj.isExpanded
                                        ? Icons.expand_less
                                        : Icons.expand_more,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (proj.isExpanded) ...[
                            const Divider(height: 1),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                              child: Row(
                                children: [
                                  Text(
                                    'Chat Sessions',
                                    style: textTheme.labelMedium?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const Spacer(),
                                  TextButton.icon(
                                    onPressed: () async {
                                      await ref
                                          .read(workspaceProvider.notifier)
                                          .createSession(proj.id);
                                      if (context.mounted) {
                                        context.go(AppRoutes.agent);
                                      }
                                    },
                                    icon: const Icon(Icons.add, size: 16),
                                    label: const Text('New Session'),
                                  ),
                                ],
                              ),
                            ),
                            for (final sess in sessions)
                              ListTile(
                                dense: true,
                                leading: Icon(
                                  Icons.chat_bubble_outline_rounded,
                                  size: 18,
                                  color: sess.id == activeSessionId
                                      ? pulse.emeraldSuccess
                                      : scheme.onSurfaceVariant,
                                ),
                                title: Text(sess.title),
                                subtitle: Text(
                                  'Mode: ${sess.mode.label}',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                trailing: IconButton(
                                  tooltip: 'Delete session',
                                  onPressed: () => ref
                                      .read(workspaceProvider.notifier)
                                      .deleteSession(proj.id, sess.id),
                                  icon: const Icon(Icons.close, size: 16),
                                ),
                                onTap: () async {
                                  await ref
                                      .read(workspaceProvider.notifier)
                                      .selectProjectAndSession(
                                        proj.id,
                                        sessionId: sess.id,
                                      );
                                  if (context.mounted) {
                                    context.go(AppRoutes.agent);
                                  }
                                },
                              ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () async {
                                        await ref
                                            .read(workspaceProvider.notifier)
                                            .selectProjectAndSession(proj.id);
                                        if (context.mounted) {
                                          context.go(AppRoutes.files);
                                        }
                                      },
                                      icon: const Icon(Icons.folder_open, size: 16),
                                      label: const Text('Files'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton.tonalIcon(
                                      onPressed: () async {
                                        await ref
                                            .read(workspaceProvider.notifier)
                                            .selectProjectAndSession(proj.id);
                                        if (context.mounted) {
                                          context.push(AppRoutes.preview);
                                        }
                                      },
                                      icon: const Icon(Icons.play_arrow, size: 18),
                                      label: const Text('Preview'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
    );
  }

  Future<void> _confirmDeleteProject(
    BuildContext context,
    WidgetRef ref,
    Project project,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${project.name}"?'),
        content: const Text(
          'This removes the project sessions and database records.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(workspaceProvider.notifier).deleteProject(project.id);
    }
  }

  Future<void> _showNewProjectSheet(BuildContext context, WidgetRef ref) async {
    final nameCtrl = TextEditingController();
    var selected = ProjectTemplate.blankWeb;
    List<int>? zipBytes;
    String? zipName;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final textTheme = Theme.of(ctx).textTheme;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Create New Project', style: textTheme.titleLarge),
                  const SizedBox(height: 14),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Project Name',
                      hintText: 'e.g. Portfolio App',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Template', style: textTheme.labelLarge),
                  const SizedBox(height: 8),
                  for (final tpl in ProjectTemplate.values)
                    RadioListTile<ProjectTemplate>(
                      value: tpl,
                      groupValue: selected,
                      title: Text(tpl.label),
                      subtitle: Text(tpl.description),
                      onChanged: (val) async {
                        if (val == null) return;
                        if (val == ProjectTemplate.zipImport) {
                          final picked = await FilePicker.platform.pickFiles(
                            type: FileType.custom,
                            allowedExtensions: const ['zip'],
                          );
                          if (picked != null &&
                              picked.files.single.path != null) {
                            final bytes = await File(picked.files.single.path!)
                                .readAsBytes();
                            setModalState(() {
                              selected = val;
                              zipBytes = bytes;
                              zipName = picked.files.single.name;
                            });
                            return;
                          }
                        }
                        setModalState(() => selected = val);
                      },
                    ),
                  if (zipName != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Selected archive: $zipName',
                        style: textTheme.bodySmall,
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () async {
                        final name = nameCtrl.text.trim().isEmpty
                            ? selected.label
                            : nameCtrl.text.trim();
                        Navigator.of(ctx).pop();
                        await ref.read(workspaceProvider.notifier).createProject(
                              name: name,
                              template: selected,
                              zipBytes: zipBytes,
                            );
                        if (context.mounted) {
                          context.go(AppRoutes.agent);
                        }
                      },
                      child: const Text('Create & Open Agent'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
  }
}
