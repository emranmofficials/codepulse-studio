import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../models/agent_models.dart';

/// Inline file card inside the Agent timeline showing Created/Edited status,
/// line delta, and Edit / Preview / Diff quick action buttons.
class InlineFileCard extends StatelessWidget {
  const InlineFileCard({
    super.key,
    required this.card,
    required this.onEdit,
    required this.onPreview,
    required this.onDiff,
  });

  final FileCardAction card;
  final VoidCallback onEdit;
  final VoidCallback onPreview;
  final VoidCallback onDiff;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;
    final isCreate = card.operation.toLowerCase() == 'created';

    return Card(
      margin: const EdgeInsets.only(top: 8),
      color: pulse.obsidianElevated,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isCreate
                        ? scheme.secondaryContainer
                        : scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    isCreate
                        ? Icons.create_new_folder_outlined
                        : Icons.edit_note_rounded,
                    color: isCreate
                        ? pulse.emeraldSuccess
                        : scheme.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${card.operation}: ${card.relativePath}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text(
                            '+${card.addedLines} lines',
                            style: pulse.monoStyle(
                              context,
                              color: pulse.emeraldSuccess,
                            ),
                          ),
                          if (card.removedLines > 0) ...[
                            const SizedBox(width: 8),
                            Text(
                              '-${card.removedLines} lines',
                              style: pulse.monoStyle(
                                context,
                                color: scheme.error,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.code_rounded, size: 16),
                  label: const Text('Edit'),
                ),
                TextButton.icon(
                  onPressed: onPreview,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Preview'),
                ),
                TextButton.icon(
                  onPressed: onDiff,
                  icon: const Icon(Icons.compare_arrows_rounded, size: 16),
                  label: const Text('Diff'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
