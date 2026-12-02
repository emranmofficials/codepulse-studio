import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';

class DiffViewerScreen extends ConsumerWidget {
  const DiffViewerScreen({
    super.key,
    required this.relativePath,
    required this.unifiedDiff,
    this.backupId,
  });

  final String relativePath;
  final String unifiedDiff;
  final String? backupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = unifiedDiff.isEmpty
        ? const ['(No diff available for this file)']
        : unifiedDiff.split('\n');
    final pulse = context.pulseColors;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text('Diff · $relativePath', overflow: TextOverflow.ellipsis),
        actions: [
          if (backupId != null)
            TextButton.icon(
              onPressed: () async {
                await ref
                    .read(agentSessionProvider.notifier)
                    .rollbackBackup(backupId!);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Restored $relativePath')),
                  );
                  context.pop();
                }
              },
              icon: const Icon(Icons.restore_rounded),
              label: const Text('Restore'),
            ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: lines.length,
        itemBuilder: (context, index) {
          final line = lines[index];
          Color? bg;
          Color fg = scheme.onSurface;
          if (line.startsWith('+') && !line.startsWith('+++')) {
            bg = pulse.diffAddedBg;
            fg = pulse.diffAddedFg;
          } else if (line.startsWith('-') && !line.startsWith('---')) {
            bg = pulse.diffRemovedBg;
            fg = pulse.diffRemovedFg;
          } else if (line.startsWith('@@')) {
            fg = pulse.cyanTelemetry;
          }
          return Container(
            color: bg,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: SelectableText(
              line,
              style: pulse.monoStyle(context, color: fg),
            ),
          );
        },
      ),
    );
  }
}
