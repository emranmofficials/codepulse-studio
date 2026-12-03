import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../models/agent_models.dart';
import '../providers/app_providers.dart';
import 'codepulse_logo.dart';

final GlobalKey<ScaffoldState> appShellScaffoldKey = GlobalKey<ScaffoldState>();

/// AntiGem-style drawer-first workspace shell:
/// - Slide-out sidebar drawer on mobile (<840dp)
/// - Pinned split sidebar on tablets/desktops (>=840dp)
/// - Root PopScope back handling
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final scaffoldState = appShellScaffoldKey.currentState;
        if (scaffoldState?.isDrawerOpen ?? false) {
          scaffoldState?.closeDrawer();
          return;
        }
        if (navigationShell.currentIndex != 1) {
          navigationShell.goBranch(1);
          return;
        }
        final shouldExit = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Exit CodePulse?'),
            content: const Text(
              'Your projects and sessions are saved automatically.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Exit'),
              ),
            ],
          ),
        );
        if (shouldExit == true) {
          await SystemNavigator.pop();
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 840;
          if (isWide) {
            return Scaffold(
              body: Row(
                children: [
                  SizedBox(
                    width: 296,
                    child: _AntiGemSidebar(
                      navigationShell: navigationShell,
                      isDrawer: false,
                    ),
                  ),
                  VerticalDivider(width: 1, color: scheme.outlineVariant),
                  Expanded(child: navigationShell),
                ],
              ),
            );
          }

          return Scaffold(
            key: appShellScaffoldKey,
            drawer: Drawer(
              width: 308,
              child: _AntiGemSidebar(
                navigationShell: navigationShell,
                isDrawer: true,
              ),
            ),
            body: navigationShell,
          );
        },
      ),
    );
  }
}

class _AntiGemSidebar extends ConsumerStatefulWidget {
  const _AntiGemSidebar({
    required this.navigationShell,
    required this.isDrawer,
  });

  final StatefulNavigationShell navigationShell;
  final bool isDrawer;

  @override
  ConsumerState<_AntiGemSidebar> createState() => _AntiGemSidebarState();
}

class _AntiGemSidebarState extends ConsumerState<_AntiGemSidebar> {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _closeIfDrawer(BuildContext context) {
    if (widget.isDrawer) {
      Navigator.of(context).pop();
    }
  }

  String _dateSectionLabel(AgentSession s) {
    if (s.isPinned) return 'Pinned';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(s.updatedAt.year, s.updatedAt.month, s.updatedAt.day);
    final diff = today.difference(day).inDays;
    if (diff <= 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff <= 7) return 'Last 7 Days';
    return 'Older';
  }

  Future<void> _showRenameDialog(AgentSession session) async {
    final ctrl = TextEditingController(text: session.title);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Chat'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Chat Title'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              await ref
                  .read(workspaceProvider.notifier)
                  .renameSession(session.projectId, session.id, ctrl.text);
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _showChatActionsSheet(AgentSession session) async {
    final scheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  session.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
              ),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        session.isPinned
                            ? Icons.push_pin_rounded
                            : Icons.push_pin_outlined,
                      ),
                      title: Text(session.isPinned ? 'Unpin Chat' : 'Pin Chat'),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await ref
                            .read(workspaceProvider.notifier)
                            .togglePinSession(session.projectId, session.id);
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.drive_file_rename_outline),
                      title: const Text('Rename'),
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _showRenameDialog(session);
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.fork_right_rounded),
                      title: const Text('Fork Conversation'),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await ref
                            .read(workspaceProvider.notifier)
                            .forkSession(session.projectId, session.id);
                        if (mounted) {
                          _closeIfDrawer(context);
                          widget.navigationShell.goBranch(1);
                        }
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(
                        session.isArchived
                            ? Icons.unarchive_outlined
                            : Icons.archive_outlined,
                      ),
                      title: Text(
                        session.isArchived ? 'Unarchive' : 'Archive Chat',
                      ),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await ref
                            .read(workspaceProvider.notifier)
                            .toggleArchiveSession(
                              session.projectId,
                              session.id,
                            );
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.ios_share_rounded),
                      title: const Text('Export Chat JSON'),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        final exported = await ref
                            .read(workspaceProvider.notifier)
                            .exportSessionJson(session.id);
                        if (exported != null && mounted) {
                          await Clipboard.setData(
                            ClipboardData(text: exported),
                          );
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Copied shared chat JSON'),
                            ),
                          );
                        }
                      },
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(
                        Icons.delete_outline_rounded,
                        color: scheme.error,
                      ),
                      title: Text(
                        'Delete Chat',
                        style: TextStyle(color: scheme.error),
                      ),
                      onTap: () async {
                        Navigator.of(ctx).pop();
                        await ref
                            .read(workspaceProvider.notifier)
                            .deleteSession(session.projectId, session.id);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSessionTile(
    AgentSession sess,
    String? subtitleLabel,
    String? activeSessionId,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final selected = sess.id == activeSessionId;

    return ListTile(
      dense: true,
      selected: selected,
      selectedTileColor: scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: Icon(
        sess.isPinned
            ? Icons.push_pin_rounded
            : (sess.parentSessionId != null
                  ? Icons.fork_right_rounded
                  : Icons.chat_bubble_outline_rounded),
        size: 15,
        color: selected ? scheme.primary : scheme.onSurfaceVariant,
      ),
      title: Text(
        sess.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textTheme.bodySmall?.copyWith(
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      subtitle: subtitleLabel == null
          ? null
          : Text(
              subtitleLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
      trailing: IconButton(
        tooltip: 'Chat actions',
        icon: const Icon(Icons.more_horiz_rounded, size: 16),
        onPressed: () => _showChatActionsSheet(sess),
      ),
      onLongPress: () => _showChatActionsSheet(sess),
      onTap: () async {
        await ref
            .read(workspaceProvider.notifier)
            .selectProjectAndSession(sess.projectId, sessionId: sess.id);
        if (mounted) {
          _closeIfDrawer(context);
          widget.navigationShell.goBranch(1);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final projects = ref.watch(workspaceProvider.select((s) => s.projects));
    final sessionsMap = ref.watch(
      workspaceProvider.select((s) => s.sessionsByProject),
    );
    final activeProject = ref.watch(
      workspaceProvider.select((s) => s.activeProject),
    );
    final activeSessionId = ref.watch(
      workspaceProvider.select((s) => s.activeSessionId),
    );
    final activeProvider = ref.watch(
      providersProvider.select((p) => p.activeProvider),
    );
    final themeMode = ref.watch(appSettingsProvider.select((s) => s.themeMode));
    final groupByWorkspace = ref.watch(
      appSettingsProvider.select((s) => s.groupByWorkspace),
    );
    final showArchived = ref.watch(
      appSettingsProvider.select((s) => s.showArchivedChats),
    );

    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;

    final q = _searchQuery.trim().toLowerCase();
    final projectNames = {for (final p in projects) p.id: p.name};

    final flatVisibleSessions = <AgentSession>[];
    for (final list in sessionsMap.values) {
      for (final s in list) {
        if (!showArchived && s.isArchived) continue;
        if (q.isNotEmpty &&
            !s.title.toLowerCase().contains(q) &&
            !(projectNames[s.projectId]?.toLowerCase().contains(q) ?? false)) {
          continue;
        }
        flatVisibleSessions.add(s);
      }
    }
    flatVisibleSessions.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });

    // Build chronological date-grouped entries when groupByWorkspace == false
    final dateRows = <_DrawerRow>[];
    if (!groupByWorkspace) {
      String? lastSection;
      for (final s in flatVisibleSessions) {
        final sec = _dateSectionLabel(s);
        if (sec != lastSection) {
          dateRows.add(_DrawerRow.header(sec));
          lastSection = sec;
        }
        dateRows.add(_DrawerRow.session(s, projectNames[s.projectId]));
      }
    }

    return SafeArea(
      child: Column(
        children: [
          // Top Brand Header + Quick Light/Dark Toggle
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
            child: Row(
              children: [
                const CodePulseLogo(size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'CodePulse',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Toggle Light / Dark',
                  onPressed: () {
                    final next = themeMode == ThemeMode.dark
                        ? ThemeMode.light
                        : ThemeMode.dark;
                    ref.read(appSettingsProvider.notifier).setThemeMode(next);
                  },
                  icon: Icon(
                    themeMode == ThemeMode.light
                        ? Icons.dark_mode_outlined
                        : Icons.light_mode_outlined,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),

          // AntiGem New Chat + Projects Row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: activeProject == null
                        ? null
                        : () async {
                            await ref
                                .read(workspaceProvider.notifier)
                                .createSession(activeProject.id);
                            if (context.mounted) {
                              _closeIfDrawer(context);
                              widget.navigationShell.goBranch(1);
                            }
                          },
                    icon: const Icon(Icons.edit_square, size: 18),
                    label: const Text('New Chat'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'All Projects & Templates',
                  onPressed: () {
                    _closeIfDrawer(context);
                    widget.navigationShell.goBranch(0);
                  },
                  icon: const Icon(Icons.create_new_folder_outlined, size: 20),
                ),
              ],
            ),
          ),

          // AntiGem Chat Search + Grouping / Archive toggles
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 10, 2),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search chats…',
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    onChanged: (v) => setState(() => _searchQuery = v),
                  ),
                ),
                IconButton(
                  tooltip: groupByWorkspace
                      ? 'Switch to Date Grouping'
                      : 'Switch to Workspace Grouping',
                  icon: Icon(
                    groupByWorkspace
                        ? Icons.workspaces_outlined
                        : Icons.calendar_today_outlined,
                    size: 18,
                  ),
                  onPressed: () => ref
                      .read(appSettingsProvider.notifier)
                      .setGroupByWorkspace(!groupByWorkspace),
                ),
                IconButton(
                  tooltip: showArchived ? 'Hide Archived' : 'Show Archived',
                  icon: Icon(
                    showArchived
                        ? Icons.inventory_2_rounded
                        : Icons.inventory_2_outlined,
                    size: 18,
                    color: showArchived ? scheme.primary : null,
                  ),
                  onPressed: () => ref
                      .read(appSettingsProvider.notifier)
                      .setShowArchivedChats(!showArchived),
                ),
              ],
            ),
          ),

          // Chat History List
          Expanded(
            child: groupByWorkspace && q.isEmpty
                ? ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    itemCount: projects.length,
                    itemBuilder: (context, index) {
                      final proj = projects[index];
                      final rawSessions = sessionsMap[proj.id] ?? const [];
                      final sessions =
                          rawSessions
                              .where((s) => showArchived || !s.isArchived)
                              .toList()
                            ..sort((a, b) {
                              if (a.isPinned != b.isPinned) {
                                return a.isPinned ? -1 : 1;
                              }
                              return b.updatedAt.compareTo(a.updatedAt);
                            });
                      final isActiveProj = proj.id == activeProject?.id;

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            leading: Icon(
                              proj.isExpanded
                                  ? Icons.folder_open_rounded
                                  : Icons.folder_outlined,
                              size: 18,
                              color: isActiveProj
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                            title: Text(
                              proj.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.labelLarge?.copyWith(
                                color: isActiveProj
                                    ? scheme.primary
                                    : scheme.onSurface,
                              ),
                            ),
                            trailing: Icon(
                              proj.isExpanded
                                  ? Icons.keyboard_arrow_down
                                  : Icons.keyboard_arrow_right,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                            onTap: () => ref
                                .read(workspaceProvider.notifier)
                                .toggleProjectExpanded(proj.id),
                          ),
                          if (proj.isExpanded)
                            for (final sess in sessions)
                              Padding(
                                padding: const EdgeInsets.only(left: 12),
                                child: _buildSessionTile(
                                  sess,
                                  sess.isArchived ? 'Archived' : null,
                                  activeSessionId,
                                ),
                              ),
                        ],
                      );
                    },
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    itemCount: q.isNotEmpty
                        ? flatVisibleSessions.length
                        : dateRows.length,
                    itemBuilder: (context, index) {
                      if (q.isNotEmpty) {
                        final sess = flatVisibleSessions[index];
                        return _buildSessionTile(
                          sess,
                          projectNames[sess.projectId],
                          activeSessionId,
                        );
                      }
                      final row = dateRows[index];
                      if (row.headerLabel != null) {
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                          child: Text(
                            row.headerLabel!,
                            style: textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              letterSpacing: 0.7,
                            ),
                          ),
                        );
                      }
                      return _buildSessionTile(
                        row.session!,
                        row.subtitle,
                        activeSessionId,
                      );
                    },
                  ),
          ),

          const Divider(height: 1),

          // Workspace Tools Section (Scrollable compact navigation)
          SizedBox(
            height: 224,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              children: [
                _SidebarNavTile(
                  icon: Icons.folder_copy_outlined,
                  label: 'Files & Code Editor',
                  selected: widget.navigationShell.currentIndex == 2,
                  onTap: () {
                    _closeIfDrawer(context);
                    widget.navigationShell.goBranch(2);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.play_circle_outline_rounded,
                  label: 'Live WebView Preview',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.preview);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.terminal_rounded,
                  label: 'Shell & Activity Console',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.terminal);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.smart_toy_outlined,
                  label: 'CLI Agents & OAuth',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.cliAgents);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.layers_outlined,
                  label: 'Linux / Termux Env',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.linuxEnv);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.apps_rounded,
                  label: 'Mini-Apps Studio',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.miniApps);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.public_rounded,
                  label: 'Developer Browser',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.browser);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.account_tree_outlined,
                  label: 'GitHub & Source Control',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.github);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.auto_fix_high_outlined,
                  label: 'Agent Skills (SKILL.md)',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.skills);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.checklist_rtl_rounded,
                  label: 'Notes & To-Do',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.notes);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.psychology_outlined,
                  label: 'Memory & Checkpoints',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.memory);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.color_lens_outlined,
                  label: 'Theme Studio (Custom)',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.themeStudio);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.memory_rounded,
                  label: 'Go IDE Engine & SSH',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.bridge);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.network_check_rounded,
                  label: 'API Network Inspector',
                  selected: false,
                  onTap: () {
                    _closeIfDrawer(context);
                    context.push(AppRoutes.networkInspector);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.hub_outlined,
                  label: 'AI Providers & MCP',
                  selected: widget.navigationShell.currentIndex == 3,
                  onTap: () {
                    _closeIfDrawer(context);
                    widget.navigationShell.goBranch(3);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.settings_outlined,
                  label: 'Themes & Settings',
                  selected: widget.navigationShell.currentIndex == 4,
                  onTap: () {
                    _closeIfDrawer(context);
                    widget.navigationShell.goBranch(4);
                  },
                ),
              ],
            ),
          ),

          // Active Model & Keystore Footer
          InkWell(
            onTap: () {
              _closeIfDrawer(context);
              widget.navigationShell.goBranch(3);
            },
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: pulse.obsidianElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: pulse.borderSubtle),
              ),
              child: Row(
                children: [
                  Icon(
                    activeProvider.hasKey
                        ? Icons.verified_user_outlined
                        : Icons.key_outlined,
                    size: 18,
                    color: activeProvider.hasKey
                        ? pulse.emeraldSuccess
                        : pulse.amberWarning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeProvider.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.labelMedium,
                        ),
                        Text(
                          activeProvider.selectedModel.isEmpty
                              ? 'Tap to configure'
                              : activeProvider.selectedModel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: pulse.monoStyle(
                            context,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DrawerRow {
  const _DrawerRow.header(this.headerLabel) : session = null, subtitle = null;

  const _DrawerRow.session(this.session, this.subtitle) : headerLabel = null;

  final String? headerLabel;
  final AgentSession? session;
  final String? subtitle;
}

class _SidebarNavTile extends StatelessWidget {
  const _SidebarNavTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      selected: selected,
      selectedTileColor: scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: Icon(
        icon,
        size: 18,
        color: selected ? scheme.primary : scheme.onSurfaceVariant,
      ),
      title: Text(
        label,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: selected ? scheme.primary : scheme.onSurface,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
      onTap: onTap,
    );
  }
}
