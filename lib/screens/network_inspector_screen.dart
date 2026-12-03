import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme/app_theme.dart';
import '../models/feature_models.dart';
import '../providers/app_providers.dart';

class NetworkInspectorScreen extends ConsumerStatefulWidget {
  const NetworkInspectorScreen({super.key});

  @override
  ConsumerState<NetworkInspectorScreen> createState() =>
      _NetworkInspectorScreenState();
}

class _NetworkInspectorScreenState
    extends ConsumerState<NetworkInspectorScreen> {
  String _filter = 'ALL';
  String _query = '';

  void _showDetails(NetworkLogEntry entry) {
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Chip(label: Text('${entry.source} · ${entry.method}')),
                  const SizedBox(width: 8),
                  Chip(
                    label: Text(
                      entry.error != null
                          ? 'ERR'
                          : 'HTTP ${entry.statusCode ?? 0}',
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Copy summary',
                    icon: const Icon(Icons.copy_rounded),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(
                          text:
                              '${entry.method} ${entry.url}\nStatus: ${entry.statusCode ?? entry.error}\nDuration: ${entry.durationMs}ms\n\nRequest:\n${entry.requestPreview}\n\nResponse:\n${entry.responsePreview}',
                        ),
                      );
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('Copied log entry')),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SelectableText(entry.url, style: pulse.monoStyle(ctx)),
              const SizedBox(height: 12),
              if (entry.requestHeaders.isNotEmpty) ...[
                Text('Headers (Redacted)', style: textTheme.labelLarge),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: pulse.codeBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    entry.requestHeaders.entries
                        .map((e) => '${e.key}: ${e.value}')
                        .join('\n'),
                    style: pulse.monoStyle(ctx, color: pulse.codeText),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (entry.requestPreview.isNotEmpty) ...[
                Text('Request Payload', style: textTheme.labelLarge),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: pulse.codeBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    entry.requestPreview,
                    style: pulse.monoStyle(ctx, color: pulse.codeText),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (entry.error != null || entry.responsePreview.isNotEmpty) ...[
                Text('Response / Error', style: textTheme.labelLarge),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: pulse.codeBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SelectableText(
                    entry.error ?? entry.responsePreview,
                    style: pulse.monoStyle(ctx, color: pulse.codeText),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(
      appSettingsProvider.select((s) => s.networkInspectorEnabled),
    );
    final inspector = ref.watch(networkInspectorProvider);
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Network Inspector'),
        actions: [
          Switch(
            value: enabled,
            onChanged: (v) => ref
                .read(appSettingsProvider.notifier)
                .setNetworkInspectorEnabled(v),
          ),
          IconButton(
            tooltip: 'Clear Logs',
            onPressed: inspector.clear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Filter by URL or payload…',
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                for (final tag in const [
                  'ALL',
                  'ENGINE',
                  'GITHUB',
                  'LLM',
                  'MCP',
                  'ERR',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(tag),
                      selected: _filter == tag,
                      onSelected: (_) => setState(() => _filter = tag),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<List<NetworkLogEntry>>(
              valueListenable: inspector.entriesNotifier,
              builder: (context, allEntries, _) {
                final filtered = allEntries.where((e) {
                  if (_filter == 'ERR' && !e.isError) return false;
                  if (_filter != 'ALL' &&
                      _filter != 'ERR' &&
                      e.source != _filter) {
                    return false;
                  }
                  if (_query.trim().isNotEmpty) {
                    final q = _query.toLowerCase();
                    return e.url.toLowerCase().contains(q) ||
                        e.responsePreview.toLowerCase().contains(q) ||
                        e.requestPreview.toLowerCase().contains(q);
                  }
                  return true;
                }).toList();

                if (filtered.isEmpty) {
                  return Center(
                    child: Text(
                      enabled ? 'No captured HTTP/API calls yet.' : 'Network Inspector is paused (toggle switch above).',
                      style: textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final entry = filtered[index];
                    final statusColor = entry.isError
                        ? scheme.error
                        : pulse.emeraldSuccess;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () => _showDetails(entry),
                        leading: CircleAvatar(
                          backgroundColor: statusColor.withValues(alpha: 0.16),
                          child: Text(
                            entry.statusCode?.toString() ?? 'ERR',
                            style: textTheme.labelSmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        title: Text(
                          '${entry.method} · ${entry.url}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: pulse.monoStyle(context),
                        ),
                        subtitle: Text(
                          '${entry.source} · ${entry.durationMs}ms · ${DateFormat('HH:mm:ss').format(entry.timestamp)}',
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
