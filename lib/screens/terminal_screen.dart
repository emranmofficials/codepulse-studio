import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';

class TerminalScreen extends ConsumerStatefulWidget {
  const TerminalScreen({super.key});

  @override
  ConsumerState<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends ConsumerState<TerminalScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _cmdCtrl = TextEditingController();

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

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _cmdCtrl.dispose();
    super.dispose();
  }

  void _runCommand([String? override]) {
    final cmd = override ?? _cmdCtrl.text;
    if (cmd.trim().isEmpty) return;
    if (override == null) _cmdCtrl.clear();
    ref.read(terminalShellProvider.notifier).run(cmd);
  }

  @override
  Widget build(BuildContext context) {
    final shellLines = ref.watch(terminalShellProvider);
    final activityLogs =
        ref.watch(agentSessionProvider.select((s) => s.activityLogs));
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Agent Activity & Shell'),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: [
            const Tab(icon: Icon(Icons.terminal_rounded), text: 'Shell'),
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
                      onPressed: () => _runCommand(chip),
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
                          hintText: 'Enter shell command (e.g. tree, validate)…',
                          isDense: true,
                        ),
                        onSubmitted: (_) => _runCommand(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: () => _runCommand(),
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Tab 2: Agent Activity Log
          activityLogs.isEmpty
              ? Center(
                  child: Text(
                    'No agent activity recorded in this session yet.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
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
