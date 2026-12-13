import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';

class TerminalScreen extends ConsumerStatefulWidget {
  const TerminalScreen({super.key});

  @override
  ConsumerState<TerminalScreen> createState() => _TerminalScreenState();
}

class _TmuxPaneView extends StatelessWidget {
  const _TmuxPaneView({
    required this.state,
    required this.scrollController,
    required this.lastPane,
    required this.onPaneRendered,
    required this.onInstall,
    required this.onRefresh,
    required this.onRestart,
    required this.onSendKey,
    required this.onSend,
    required this.inputController,
    required this.pulseMono,
    required this.canvas,
    required this.cyan,
    required this.emerald,
    required this.errorColor,
  });

  final TmuxTerminalState state;
  final ScrollController scrollController;
  final String lastPane;
  final ValueChanged<String> onPaneRendered;
  final VoidCallback onInstall;
  final VoidCallback onRefresh;
  final VoidCallback onRestart;
  final ValueChanged<String> onSendKey;
  final VoidCallback onSend;
  final TextEditingController inputController;
  final TextStyle Function(BuildContext, {Color? color}) pulseMono;
  final Color canvas;
  final Color cyan;
  final Color emerald;
  final Color errorColor;

  static const _keys = [
    'Enter',
    'Tab',
    'Escape',
    'C-c',
    'C-d',
    'C-l',
    'Up',
    'Down',
    'BSpace',
  ];

  @override
  Widget build(BuildContext context) {
    if (state.available == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.available == false) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.memory_rounded, size: 42),
              const SizedBox(height: 12),
              Text(
                'tmux is not installed in the Linux environment.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'A persistent PTY session needs tmux (~1 MB). Install it once '
                'and the terminal survives tab switches and app backgrounding.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              if (state.installing)
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 10),
                    Text('Installing tmux…'),
                  ],
                )
              else
                FilledButton.icon(
                  onPressed: onInstall,
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Install tmux'),
                ),
              if (state.message != null) ...[
                const SizedBox(height: 12),
                SelectableText(
                  state.message!,
                  textAlign: TextAlign.center,
                  style: pulseMono(context, color: errorColor),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (lastPane != state.pane && state.pane.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onPaneRendered(state.pane);
        if (scrollController.hasClients) {
          scrollController.jumpTo(scrollController.position.maxScrollExtent);
        }
      });
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
          child: Row(
            children: [
              Icon(Icons.circle, size: 9, color: emerald),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  state.session ?? 'session',
                  overflow: TextOverflow.ellipsis,
                  style: pulseMono(context, color: cyan),
                ),
              ),
              IconButton(
                tooltip: 'Refresh pane',
                visualDensity: VisualDensity.compact,
                onPressed: state.busy ? null : onRefresh,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
              IconButton(
                tooltip: 'Restart session',
                visualDensity: VisualDensity.compact,
                onPressed: state.busy ? null : onRestart,
                icon: const Icon(Icons.restart_alt_rounded, size: 20),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(10, 4, 10, 0),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: canvas,
              borderRadius: BorderRadius.circular(8),
            ),
            child: state.pane.isEmpty
                ? Center(
                    child: Text(
                      'Empty session. Type a command below.',
                      style: pulseMono(context, color: emerald),
                    ),
                  )
                : SingleChildScrollView(
                    controller: scrollController,
                    child: SelectableText(
                      state.pane,
                      style: pulseMono(context, color: emerald),
                    ),
                  ),
          ),
        ),
        if (state.message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: SelectableText(
              state.message!,
              style: pulseMono(context, color: errorColor),
            ),
          ),
        SizedBox(
          height: 44,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            scrollDirection: Axis.horizontal,
            itemCount: _keys.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (ctx, i) => ActionChip(
              label: Text(_keys[i], style: pulseMono(context)),
              onPressed: state.busy ? null : () => onSendKey(_keys[i]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: inputController,
                  style: pulseMono(context),
                  decoration: const InputDecoration(
                    hintText: 'Type into the live shell session…',
                    isDense: true,
                  ),
                  onSubmitted: (_) => onSend(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: state.busy ? null : onSend,
                icon: state.busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TerminalScreenState extends ConsumerState<TerminalScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _cmdCtrl = TextEditingController();
  final _nativeCmdCtrl = TextEditingController();
  final _tmuxCtrl = TextEditingController();
  final _tmuxScroll = ScrollController();
  String _lastPane = '';

  static const _quickChips = [
    'commands',
    'tree',
    'ls',
    'validate',
    'check-html',
    'check-css',
    'check-js',
    'check-json',
    'wc',
    'clear',
  ];

  static const _nativeQuickChips = [
    'uname -a',
    'pwd',
    'ls -la',
    'which bash',
    'env',
    'pkg --version',
    'clear',
  ];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _cmdCtrl.dispose();
    _nativeCmdCtrl.dispose();
    _tmuxCtrl.dispose();
    _tmuxScroll.dispose();
    super.dispose();
  }

  void _sendTmux([String? override]) {
    final text = override ?? _tmuxCtrl.text;
    if (text.trim().isEmpty) return;
    if (override == null) _tmuxCtrl.clear();
    ref.read(tmuxTerminalProvider.notifier).send(text);
  }

  void _runWorkspaceCommand([String? override]) {
    final cmd = override ?? _cmdCtrl.text;
    if (cmd.trim().isEmpty) return;
    if (override == null) _cmdCtrl.clear();
    ref.read(terminalShellProvider.notifier).run(cmd);
  }

  Future<void> _runNativeCommand([String? override]) async {
    final cmd = override ?? _nativeCmdCtrl.text;
    if (cmd.trim().isEmpty) return;
    if (override == null) _nativeCmdCtrl.clear();
    await ref.read(nativeShellProvider.notifier).run(cmd);
  }

  @override
  Widget build(BuildContext context) {
    final shellLines = ref.watch(terminalShellProvider);
    final nativeLines = ref.watch(nativeShellProvider);
    final tmux = ref.watch(tmuxTerminalProvider);
    final envStatus = ref.watch(linuxEnvProvider.select((e) => e.status));
    final activityLogs = ref.watch(
      agentSessionProvider.select((s) => s.activityLogs),
    );
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Agent Activity & Shell'),
        actions: [
          IconButton(
            tooltip: 'Linux / Termux Bootstrap Manager',
            onPressed: () => context.push(AppRoutes.linuxEnv),
            icon: const Icon(Icons.layers_outlined),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: [
            const Tab(icon: Icon(Icons.code_rounded), text: 'Workspace'),
            const Tab(icon: Icon(Icons.terminal_rounded), text: 'Linux Shell'),
            const Tab(icon: Icon(Icons.memory_rounded), text: 'Tmux PTY'),
            Tab(
              icon: const Icon(Icons.analytics_outlined),
              text: 'Activity (${activityLogs.length})',
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          // Tab 1: Interactive Workspace Shell
          Column(
            children: [
              SizedBox(
                height: 46,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  scrollDirection: Axis.horizontal,
                  itemCount: _quickChips.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (ctx, i) {
                    final chip = _quickChips[i];
                    return ActionChip(
                      label: Text(chip, style: pulse.monoStyle(context)),
                      onPressed: () => _runWorkspaceCommand(chip),
                    );
                  },
                ),
              ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  color: pulse.obsidianCanvas,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: shellLines.length,
                    itemBuilder: (ctx, i) {
                      final line = shellLines[i];
                      final color = line.isCommand
                          ? pulse.cyanTelemetry
                          : (line.isError
                                ? scheme.error
                                : pulse.emeraldSuccess);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: SelectableText(
                          line.text,
                          style: pulse.monoStyle(context, color: color),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _cmdCtrl,
                        style: pulse.monoStyle(context),
                        decoration: const InputDecoration(
                          hintText:
                              'Enter shell command (e.g. tree, validate)…',
                          isDense: true,
                        ),
                        onSubmitted: (_) => _runWorkspaceCommand(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () => _runWorkspaceCommand(),
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Tab 2: Native Termux / Linux Bootstrap Shell
          Column(
            children: [
              if (!envStatus.installed)
                MaterialBanner(
                  content: const Text(
                    'Termux / Linux Bootstrap is not installed yet (commands fall back to /system/bin/sh).',
                  ),
                  leading: const Icon(Icons.layers_outlined),
                  actions: [
                    TextButton(
                      onPressed: () => context.push(AppRoutes.linuxEnv),
                      child: const Text('Setup Environment'),
                    ),
                  ],
                ),
              SizedBox(
                height: 46,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  scrollDirection: Axis.horizontal,
                  itemCount: _nativeQuickChips.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (ctx, i) {
                    final chip = _nativeQuickChips[i];
                    return ActionChip(
                      label: Text(chip, style: pulse.monoStyle(context)),
                      onPressed: () => _runNativeCommand(chip),
                    );
                  },
                ),
              ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  color: pulse.obsidianCanvas,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: nativeLines.length,
                    itemBuilder: (ctx, i) {
                      final line = nativeLines[i];
                      final color = line.isCommand
                          ? pulse.cyanTelemetry
                          : (line.isError
                                ? scheme.error
                                : pulse.emeraldSuccess);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: SelectableText(
                          line.text,
                          style: pulse.monoStyle(context, color: color),
                        ),
                      );
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _nativeCmdCtrl,
                        style: pulse.monoStyle(context),
                        decoration: InputDecoration(
                          hintText: envStatus.installed
                              ? 'Run ${envStatus.installedShell ?? "bash"} command in \$PREFIX…'
                              : 'Run shell command (or install Bootstrap Env)…',
                          isDense: true,
                        ),
                        onSubmitted: (_) => _runNativeCommand(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () => _runNativeCommand(),
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Tab 3: Persistent tmux-backed PTY session
          _TmuxPaneView(
            state: tmux,
            scrollController: _tmuxScroll,
            lastPane: _lastPane,
            onPaneRendered: (pane) => _lastPane = pane,
            onInstall: () => ref.read(tmuxTerminalProvider.notifier).install(),
            onRefresh: () =>
                ref.read(tmuxTerminalProvider.notifier).refreshPane(),
            onRestart: () =>
                ref.read(tmuxTerminalProvider.notifier).restartSession(),
            onSendKey: (key) =>
                ref.read(tmuxTerminalProvider.notifier).sendKey(key),
            onSend: _sendTmux,
            inputController: _tmuxCtrl,
            pulseMono: pulse.monoStyle,
            canvas: pulse.obsidianCanvas,
            cyan: pulse.cyanTelemetry,
            emerald: pulse.emeraldSuccess,
            errorColor: scheme.error,
          ),

          // Tab 4: Agent Activity Log
          activityLogs.isEmpty
              ? Center(
                  child: Text(
                    'No agent activity recorded in this session yet.',
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: activityLogs.length,
                  itemBuilder: (ctx, i) {
                    final log = activityLogs[i];
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Chip(
                          label: Text(log.category),
                          visualDensity: VisualDensity.compact,
                        ),
                        title: Text(log.title),
                        subtitle: Text(
                          log.detail,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: pulse.monoStyle(
                            context,
                            color: log.isError
                                ? scheme.error
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ],
      ),
    );
  }
}
