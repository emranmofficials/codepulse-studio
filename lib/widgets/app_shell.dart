import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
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
            title: const Text('Exit CodePulse Studio?'),
            content: const Text('Your projects and sessions are saved automatically.'),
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
                    width: 288,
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
              width: 300,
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

class _AntiGemSidebar extends ConsumerWidget {
  const _AntiGemSidebar({
    required this.navigationShell,
    required this.isDrawer,
  });

  final StatefulNavigationShell navigationShell;
  final bool isDrawer;

  void _closeIfDrawer(BuildContext context) {
    if (isDrawer) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(workspaceProvider.select((s) => s.projects));
    final sessionsMap =
        ref.watch(workspaceProvider.select((s) => s.sessionsByProject));
    final activeProject =
        ref.watch(workspaceProvider.select((s) => s.activeProject));
    final activeSessionId =
        ref.watch(workspaceProvider.select((s) => s.activeSessionId));
    final activeProvider =
        ref.watch(providersProvider.select((p) => p.activeProvider));
    final themeMode =
        ref.watch(appSettingsProvider.select((s) => s.themeMode));

    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: Column(
        children: [
          // Top Brand Header + Quick Light/Dark Toggle
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
            child: Row(
              children: [
                const CodePulseLogo(size: 30),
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

          // AntiGem New Chat + All Projects Row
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
                              navigationShell.goBranch(1);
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
                    navigationShell.goBranch(0);
                  },
                  icon: const Icon(Icons.create_new_folder_outlined, size: 20),
                ),
              ],
            ),
          ),

          const SizedBox(height: 6),

          // Projects & Chat History List (like AntiGem Sidebar Chats)
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              itemCount: projects.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                    child: Text(
                      'PROJECTS & SESSIONS',
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        letterSpacing: 0.8,
                      ),
                    ),
                  );
                }

                final proj = projects[index - 1];
                final sessions = sessionsMap[proj.id] ?? const [];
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
                          color: isActiveProj ? scheme.primary : scheme.onSurface,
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
                          padding: const EdgeInsets.only(left: 14),
                          child: ListTile(
                            dense: true,
                            selected: sess.id == activeSessionId,
                            selectedTileColor: scheme.primaryContainer,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            leading: Icon(
                              Icons.chat_bubble_outline_rounded,
                              size: 15,
                              color: sess.id == activeSessionId
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                            title: Text(
                              sess.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall,
                            ),
                            onTap: () async {
                              await ref
                                  .read(workspaceProvider.notifier)
                                  .selectProjectAndSession(
                                    proj.id,
                                    sessionId: sess.id,
                                  );
                              if (context.mounted) {
                                _closeIfDrawer(context);
                                navigationShell.goBranch(1);
                              }
                            },
                          ),
                        ),
                  ],
                );
              },
            ),
          ),

          const Divider(height: 1),

          // Workspace Tools Section (AntiGem Style)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(
              children: [
                _SidebarNavTile(
                  icon: Icons.folder_copy_outlined,
                  label: 'Files & Code Editor',
                  selected: navigationShell.currentIndex == 2,
                  onTap: () {
                    _closeIfDrawer(context);
                    navigationShell.goBranch(2);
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
                  icon: Icons.hub_outlined,
                  label: 'AI Providers & MCP',
                  selected: navigationShell.currentIndex == 3,
                  onTap: () {
                    _closeIfDrawer(context);
                    navigationShell.goBranch(3);
                  },
                ),
                _SidebarNavTile(
                  icon: Icons.palette_outlined,
                  label: 'Themes & Settings',
                  selected: navigationShell.currentIndex == 4,
                  onTap: () {
                    _closeIfDrawer(context);
                    navigationShell.goBranch(4);
                  },
                ),
              ],
            ),
          ),

          // Active Model & Keystore Footer
          InkWell(
            onTap: () {
              _closeIfDrawer(context);
              navigationShell.goBranch(3);
            },
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
      selected: selected,
      selectedTileColor: scheme.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: Icon(
        icon,
        size: 19,
        color: selected ? scheme.primary : scheme.onSurfaceVariant,
      ),
      title: Text(
        label,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: selected ? scheme.primary : scheme.onSurface,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
      ),
      onTap: onTap,
    );
  }
}
