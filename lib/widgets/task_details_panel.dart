import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../models/agent_models.dart';

/// Expandable real-time telemetry panel showing active phase, elapsed timer,
/// streaming file progress (KB & lines), touched file chips, and Console shortcut.
class TaskDetailsPanel extends StatefulWidget {
  const TaskDetailsPanel({
    super.key,
    required this.telemetry,
    required this.onTapFile,
  });

  final TaskDetailsTelemetry telemetry;
  final void Function(String relativePath) onTapFile;

  @override
  State<TaskDetailsPanel> createState() => _TaskDetailsPanelState();
}

class _TaskDetailsPanelState extends State<TaskDetailsPanel>
    with SingleTickerProviderStateMixin {
  bool _expanded = false;
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.telemetry;
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;

    if (!t.isRunning && t.recentSteps.isEmpty && t.touchedFiles.isEmpty) {
      return const SizedBox.shrink();
    }

    final kbText = (t.streamingBytes / 1024).toStringAsFixed(1);

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      color: pulse.obsidianPanel,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (t.isRunning)
                    RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _pulseCtrl,
                        builder: (ctx, _) => Transform.scale(
                          scale: 0.85 + (_pulseCtrl.value * 0.3),
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: pulse.emeraldSuccess,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Icon(
                      Icons.check_circle_outline,
                      size: 16,
                      color: pulse.emeraldSuccess,
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      t.streamingFile != null
                          ? 'Generating ${t.streamingFile}… ($kbText KB · ~${t.streamingLines} lines)'
                          : t.phase,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.labelLarge?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  Text(
                    '${t.elapsedSeconds}s',
                    style: pulse.monoStyle(
                      context,
                      color: pulse.cyanTelemetry,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
              if (_expanded) ...[
                const SizedBox(height: 10),
                if (t.touchedFiles.isNotEmpty) ...[
                  Text(
                    'Files Touched',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final file in t.touchedFiles)
                        ActionChip(
                          label: Text(
                            file,
                            style: pulse.monoStyle(context),
                          ),
                          avatar: Icon(
                            Icons.description_outlined,
                            size: 14,
                            color: scheme.primary,
                          ),
                          onPressed: () => widget.onTapFile(file),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                if (t.recentSteps.isNotEmpty) ...[
                  Text(
                    'Recent Steps',
                    style: textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final step in t.recentSteps.take(4))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Text(
                        '• $step',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: pulse.monoStyle(
                          context,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => context.push(AppRoutes.terminal),
                    icon: const Icon(Icons.terminal, size: 16),
                    label: const Text('Open Shell & Activity Log'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
