import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../services/cli_agents_service.dart';

import '../../screens/agent_screen.dart';
import '../../screens/bootstrap_gate_screen.dart';
import '../../screens/bridge_screen.dart';
import '../../screens/browser_screen.dart';
import '../../screens/cli_agents_screen.dart';
import '../../screens/code_editor_screen.dart';
import '../../screens/diff_viewer_screen.dart';
import '../../screens/files_screen.dart';
import '../../screens/github_screen.dart';
import '../../screens/home_screen.dart';
import '../../screens/linux_env_screen.dart';
import '../../screens/memory_checkpoints_screen.dart';
import '../../screens/mini_apps_screen.dart';
import '../../screens/network_inspector_screen.dart';
import '../../screens/notes_screen.dart';
import '../../screens/onboarding_screen.dart';
import '../../screens/preview_screen.dart';
import '../../screens/providers_screen.dart';
import '../../screens/settings_screen.dart';
import '../../screens/skills_screen.dart';
import '../../screens/terminal_screen.dart';
import '../../screens/theme_studio_screen.dart';
import '../../widgets/app_shell.dart';

class AppRoutes {
  AppRoutes._();

  static const home = '/home';
  static const agent = '/agent';
  static const files = '/files';
  static const providers = '/providers';
  static const settings = '/settings';
  static const editor = '/editor';
  static const diff = '/diff';
  static const preview = '/preview';
  static const terminal = '/terminal';
  static const notes = '/notes';
  static const memory = '/memory';
  static const themeStudio = '/themes';
  static const bridge = '/bridge';
  static const networkInspector = '/network-inspector';
  static const miniApps = '/mini-apps';
  static const browser = '/browser';
  static const github = '/github';
  static const skills = '/skills';
  static const linuxEnv = '/linux-env';
  static const bootstrapGate = '/bootstrap-gate';
  static const cliAgents = '/cli-agents';
  static const onboarding = '/onboarding';
}

class DiffViewerArgs {
  const DiffViewerArgs({
    required this.relativePath,
    required this.unifiedDiff,
    this.backupId,
  });

  final String relativePath;
  final String unifiedDiff;
  final String? backupId;
}

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: AppRoutes.agent,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) =>
          AppShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.home,
              builder: (context, state) => const HomeScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.agent,
              builder: (context, state) => const AgentScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.files,
              builder: (context, state) => const FilesScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.providers,
              builder: (context, state) => const ProvidersScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.settings,
              builder: (context, state) => const SettingsScreen(),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.editor,
      builder: (context, state) {
        final path = (state.extra as String?) ?? 'index.html';
        return CodeEditorScreen(relativePath: path);
      },
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.diff,
      builder: (context, state) {
        final args = state.extra as DiffViewerArgs?;
        return DiffViewerScreen(
          relativePath: args?.relativePath ?? 'file',
          unifiedDiff: args?.unifiedDiff ?? '',
          backupId: args?.backupId,
        );
      },
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.preview,
      builder: (context, state) => const PreviewScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.terminal,
      builder: (context, state) => const TerminalScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.notes,
      builder: (context, state) => const NotesScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.memory,
      builder: (context, state) => const MemoryCheckpointsScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.themeStudio,
      builder: (context, state) => const ThemeStudioScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.bridge,
      builder: (context, state) => const BridgeScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.networkInspector,
      builder: (context, state) => const NetworkInspectorScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.miniApps,
      builder: (context, state) => const MiniAppsScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.browser,
      builder: (context, state) {
        final extra = state.extra;
        if (extra is BrowserRouteArgs) {
          return BrowserScreen(initialUrl: extra.initialUrl, oauthArgs: extra);
        }
        return BrowserScreen(initialUrl: extra as String?);
      },
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.github,
      builder: (context, state) => const GitHubScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.skills,
      builder: (context, state) => const SkillsScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.linuxEnv,
      builder: (context, state) => const LinuxEnvScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.bootstrapGate,
      builder: (context, state) => const BootstrapGateScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.cliAgents,
      builder: (context, state) =>
          CliAgentsScreen(initialTab: (state.extra as int?) ?? 0),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: AppRoutes.onboarding,
      builder: (context, state) => const OnboardingScreen(),
    ),
  ],
);
