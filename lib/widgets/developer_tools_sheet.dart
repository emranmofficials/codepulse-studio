import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';

/// Categorized quick-access hub for CodePulse IDE & developer modules so the
/// sidebar drawer and chat top bar stay clean and uncluttered.
class DeveloperToolsSheet extends StatelessWidget {
  const DeveloperToolsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => const DeveloperToolsSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.68,
        minChildSize: 0.45,
        maxChildSize: 0.9,
        builder: (context, scrollCtrl) => SingleChildScrollView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.widgets_outlined, color: scheme.primary),
                  const SizedBox(width: 10),
                  Text(
                    'Developer Tools Hub',
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _ToolGroupCard(
                title: 'Run & Inspect',
                items: [
                  _ToolItem(
                    icon: Icons.play_circle_outline_rounded,
                    title: 'Live WebView Preview',
                    subtitle: 'Preview workspace web output',
                    route: AppRoutes.preview,
                  ),
                  _ToolItem(
                    icon: Icons.terminal_rounded,
                    title: 'Shell & Activity Console',
                    subtitle: 'Termux bash & live agent logs',
                    route: AppRoutes.terminal,
                  ),
                  _ToolItem(
                    icon: Icons.public_rounded,
                    title: 'Developer Browser',
                    subtitle: 'In-app WebView with Eruda DevTools',
                    route: AppRoutes.browser,
                  ),
                  _ToolItem(
                    icon: Icons.network_check_rounded,
                    title: 'API Network Inspector',
                    subtitle: 'Inspect masked HTTP / MCP calls',
                    route: AppRoutes.networkInspector,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _ToolGroupCard(
                title: 'Code, Memory & Skills',
                items: [
                  _ToolItem(
                    icon: Icons.account_tree_outlined,
                    title: 'GitHub & Source Control',
                    subtitle: 'Repo status, diffs & commits',
                    route: AppRoutes.github,
                  ),
                  _ToolItem(
                    icon: Icons.auto_fix_high_outlined,
                    title: 'Agent Skills (SKILL.md)',
                    subtitle: 'Manage reusable instruction skills',
                    route: AppRoutes.skills,
                  ),
                  _ToolItem(
                    icon: Icons.psychology_outlined,
                    title: 'Memory & Checkpoints',
                    subtitle: 'Saved agent memory & rollbacks',
                    route: AppRoutes.memory,
                  ),
                  _ToolItem(
                    icon: Icons.checklist_rtl_rounded,
                    title: 'Notes & To-Do Manager',
                    subtitle: 'Project scratchpads & checklists',
                    route: AppRoutes.notes,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _ToolGroupCard(
                title: 'Workspace Studio',
                items: [
                  _ToolItem(
                    icon: Icons.apps_rounded,
                    title: 'Mini-Apps Studio',
                    subtitle: 'Build & run sandboxed HTML mini-apps',
                    route: AppRoutes.miniApps,
                  ),
                  _ToolItem(
                    icon: Icons.memory_rounded,
                    title: 'Go IDE Engine & SSH',
                    subtitle: 'Local bridge ports, flags & tunnels',
                    route: AppRoutes.bridge,
                  ),
                  _ToolItem(
                    icon: Icons.color_lens_outlined,
                    title: 'Theme Studio',
                    subtitle: 'Create & export custom palettes',
                    route: AppRoutes.themeStudio,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolItem {
  const _ToolItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.route,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String route;
}

class _ToolGroupCard extends StatelessWidget {
  const _ToolGroupCard({required this.title, required this.items});

  final String title;
  final List<_ToolItem> items;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 6),
          child: Text(
            title,
            style: textTheme.labelLarge?.copyWith(
              color: scheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Card(
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                ListTile(
                  leading: Icon(items[i].icon, color: scheme.primary),
                  title: Text(items[i].title),
                  subtitle: Text(
                    items[i].subtitle,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).pop();
                    context.push(items[i].route);
                  },
                ),
                if (i < items.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
