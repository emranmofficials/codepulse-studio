import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../services/skills_manager.dart';

class SkillsScreen extends ConsumerStatefulWidget {
  const SkillsScreen({super.key});

  @override
  ConsumerState<SkillsScreen> createState() => _SkillsScreenState();
}

class _SkillsScreenState extends ConsumerState<SkillsScreen> {
  String _search = '';

  Future<void> _openEditorSheet({AgentSkill? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final bodyCtrl = TextEditingController(text: existing?.instructions ?? '');

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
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
                existing == null
                    ? 'New SKILL.md'
                    : 'Edit ${existing.id}/SKILL.md',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Skill Name (frontmatter)',
                  hintText: 'react-performance, api-security…',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: descCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Trigger Description',
                  hintText: 'When should the agent activate this skill?',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: bodyCtrl,
                minLines: 5,
                maxLines: 10,
                decoration: const InputDecoration(
                  labelText: 'Markdown Instructions',
                  hintText: '1. Step-by-step instructions…',
                ),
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
                      if (nameCtrl.text.trim().isEmpty) return;
                      await ref
                          .read(skillsProvider.notifier)
                          .saveSkill(
                            existingId: existing?.id,
                            name: nameCtrl.text,
                            description: descCtrl.text,
                            instructions: bodyCtrl.text,
                            enabled: existing?.enabled ?? true,
                          );
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    child: const Text('Save SKILL.md'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    nameCtrl.dispose();
    descCtrl.dispose();
    bodyCtrl.dispose();
  }

  Future<void> _openGithubImportDialog() async {
    final repoCtrl = TextEditingController();
    List<RepoDiscoveredSkill> found = const [];
    bool searching = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Import SKILL.md from GitHub'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: repoCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'owner/repo (e.g. anthropics/skills)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: searching
                            ? null
                            : () async {
                                setDialogState(() {
                                  searching = true;
                                  err = null;
                                  found = const [];
                                });
                                try {
                                  final list = await ref
                                      .read(skillsProvider.notifier)
                                      .inspectGithubRepo(repoCtrl.text);
                                  setDialogState(() {
                                    searching = false;
                                    found = list;
                                    if (list.isEmpty) {
                                      err = 'No SKILL.md files found in repo.';
                                    }
                                  });
                                } catch (e) {
                                  setDialogState(() {
                                    searching = false;
                                    err = e.toString();
                                  });
                                }
                              },
                        child: searching
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Scan'),
                      ),
                    ],
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      err!,
                      style: Theme.of(ctx).textTheme.labelSmall
                          ?.copyWith(color: Theme.of(ctx).colorScheme.error),
                    ),
                  ],
                  if (found.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final item in found)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.id),
                        subtitle: Text(item.filePath),
                        trailing: FilledButton(
                          onPressed: () async {
                            try {
                              await ref
                                  .read(skillsProvider.notifier)
                                  .installFromGithub(item);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Installed skill "${item.id}"'),
                                ),
                              );
                            } catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Install failed: $e')),
                              );
                            }
                          },
                          child: const Text('Install'),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );

    repoCtrl.dispose();
  }

  Future<void> _useInChat(AgentSkill skill) async {
    if (!skill.enabled) {
      await ref.read(skillsProvider.notifier).toggleEnabled(skill, true);
    }
    await ref
        .read(agentSessionProvider.notifier)
        .sendPrompt(
          '/${skill.id} Apply skill "${skill.name}" to inspect and improve the active workspace.',
        );
    if (mounted) {
      context.go(AppRoutes.agent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skillsState = ref.watch(skillsProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    final q = _search.trim().toLowerCase();
    final filtered = skillsState.skills.where((s) {
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          s.description.toLowerCase().contains(q) ||
          s.id.toLowerCase().contains(q);
    }).toList();
    final activeCount = skillsState.skills.where((s) => s.enabled).length;

    return Scaffold(
      appBar: AppBar(
        title: Text('Agent Skills ($activeCount active)'),
        actions: [
          IconButton(
            tooltip: 'Import SKILL.md from GitHub',
            onPressed: _openGithubImportDialog,
            icon: const Icon(Icons.cloud_download_outlined),
          ),
          IconButton(
            tooltip: 'Refresh Skills',
            onPressed: () => ref.read(skillsProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditorSheet(),
        icon: const Icon(Icons.auto_fix_high_outlined),
        label: const Text('New SKILL.md'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Search skills (invoke with /skill-id in chat)…',
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
          ),
          Expanded(
            child: skillsState.loading && filtered.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                ? Center(
                    child: Text(
                      'No matching SKILL.md files.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final skill = filtered[index];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          skill.name,
                                          style: textTheme.titleSmall,
                                        ),
                                        Text(
                                          '/${skill.id}${skill.sourceRepo != null ? ' · ${skill.sourceRepo}' : ''}',
                                          style: pulse.monoStyle(
                                            context,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Switch(
                                    value: skill.enabled,
                                    onChanged: (v) => ref
                                        .read(skillsProvider.notifier)
                                        .toggleEnabled(skill, v),
                                  ),
                                ],
                              ),
                              if (skill.description.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  skill.description,
                                  style: textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  ActionChip(
                                    avatar: Icon(
                                      Icons.auto_awesome_outlined,
                                      size: 16,
                                      color: scheme.primary,
                                    ),
                                    label: const Text('Use in Chat'),
                                    onPressed: () => _useInChat(skill),
                                  ),
                                  ActionChip(
                                    avatar: const Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Edit SKILL.md'),
                                    onPressed: () =>
                                        _openEditorSheet(existing: skill),
                                  ),
                                  if (!skill.isBuiltIn)
                                    ActionChip(
                                      avatar: Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                        color: scheme.error,
                                      ),
                                      label: Text(
                                        'Delete',
                                        style: TextStyle(color: scheme.error),
                                      ),
                                      onPressed: () => ref
                                          .read(skillsProvider.notifier)
                                          .deleteSkill(skill.id),
                                    ),
                                ],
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
