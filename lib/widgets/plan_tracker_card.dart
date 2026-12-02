import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../models/agent_models.dart';

/// Collapsible step-by-step plan checklist driven by todo_write tool calls.
class PlanTrackerCard extends StatefulWidget {
  const PlanTrackerCard({super.key, required this.todos});

  final List<PlanTodo> todos;

  @override
  State<PlanTrackerCard> createState() => _PlanTrackerCardState();
}

class _PlanTrackerCardState extends State<PlanTrackerCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (widget.todos.isEmpty) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;
    final doneCount = widget.todos
        .where((t) => t.status == TodoStatus.completed)
        .length;
    final active = widget.todos.firstWhere(
      (t) => t.status == TodoStatus.inProgress,
      orElse: () => widget.todos.first,
    );

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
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
                  Icon(Icons.checklist_rounded, size: 18, color: pulse.cyanTelemetry),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Plan · $doneCount/${widget.todos.length} done',
                              style: textTheme.labelLarge,
                            ),
                            const Spacer(),
                            Text(
                              active.status == TodoStatus.completed
                                  ? 'Completed'
                                  : 'In Progress',
                              style: textTheme.labelSmall?.copyWith(
                                color: active.status == TodoStatus.completed
                                    ? pulse.emeraldSuccess
                                    : pulse.cyanTelemetry,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          active.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
              if (_expanded) ...[
                const Divider(height: 16),
                for (final todo in widget.todos)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          switch (todo.status) {
                            TodoStatus.completed => Icons.check_circle,
                            TodoStatus.inProgress => Icons.timelapse,
                            TodoStatus.blocked => Icons.error_outline,
                            TodoStatus.pending => Icons.radio_button_unchecked,
                          },
                          size: 16,
                          color: switch (todo.status) {
                            TodoStatus.completed => pulse.emeraldSuccess,
                            TodoStatus.inProgress => pulse.cyanTelemetry,
                            TodoStatus.blocked => scheme.error,
                            TodoStatus.pending => scheme.onSurfaceVariant,
                          },
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            todo.title,
                            style: textTheme.bodySmall?.copyWith(
                              decoration: todo.status == TodoStatus.completed
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                      ],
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
