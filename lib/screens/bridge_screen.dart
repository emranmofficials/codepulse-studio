import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/theme/app_theme.dart';
import '../models/feature_models.dart';
import '../providers/app_providers.dart';
import '../services/bridge_client.dart';

class BridgeScreen extends ConsumerStatefulWidget {
  const BridgeScreen({super.key});

  @override
  ConsumerState<BridgeScreen> createState() => _BridgeScreenState();
}

class _BridgeScreenState extends ConsumerState<BridgeScreen> {
  static const _uuid = Uuid();
  Map<String, Object?>? _remoteInfo;

  Future<void> _openProfileDialog({BridgeProfile? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final urlCtrl = TextEditingController(
      text: existing?.baseUrl ?? 'http://127.0.0.1:41925',
    );
    final keyCtrl = TextEditingController();
    final sshHostCtrl = TextEditingController(text: existing?.sshHost ?? '');
    final sshPortCtrl = TextEditingController(
      text: '${existing?.sshPort ?? 22}',
    );
    final sshUserCtrl = TextEditingController(text: existing?.sshUser ?? '');
    var mode = existing?.mode ?? 'bridge';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Add Remote Server' : 'Edit Profile'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'bridge', label: Text('HTTP Server')),
                    ButtonSegment(
                      value: 'ssh_tunnel',
                      label: Text('SSH Tunnel'),
                    ),
                  ],
                  selected: {mode},
                  onSelectionChanged: (s) =>
                      setDialogState(() => mode = s.first),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Profile Name',
                    hintText: 'My VPS / Dev Workstation',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Server HTTP URL',
                    hintText: 'http://127.0.0.1:41925',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: keyCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: existing?.hasKey == true
                        ? 'Bearer Key (leave blank to keep)'
                        : 'Bearer Key (Optional)',
                  ),
                ),
                if (mode == 'ssh_tunnel') ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: sshUserCtrl,
                    decoration: const InputDecoration(labelText: 'SSH User'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: sshHostCtrl,
                    decoration: const InputDecoration(
                      labelText: 'SSH Host / IP',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: sshPortCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'SSH Port'),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final profile = BridgeProfile(
                  id: existing?.id ?? _uuid.v4(),
                  name: nameCtrl.text.trim().isEmpty
                      ? 'Remote Server'
                      : nameCtrl.text.trim(),
                  baseUrl: urlCtrl.text.trim().isEmpty
                      ? 'http://127.0.0.1:41925'
                      : urlCtrl.text.trim(),
                  mode: mode,
                  sshHost: sshHostCtrl.text.trim(),
                  sshPort: int.tryParse(sshPortCtrl.text.trim()) ?? 22,
                  sshUser: sshUserCtrl.text.trim(),
                  isActive: existing?.isActive ?? true,
                  hasKey: existing?.hasKey ?? false,
                  lastStatus: existing?.lastStatus ?? 'Ready to test',
                );
                await ref
                    .read(bridgeProvider.notifier)
                    .saveProfile(
                      profile,
                      apiKey: keyCtrl.text.trim().isEmpty
                          ? null
                          : keyCtrl.text.trim(),
                    );
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    urlCtrl.dispose();
    keyCtrl.dispose();
    sshHostCtrl.dispose();
    sshPortCtrl.dispose();
    sshUserCtrl.dispose();
  }

  Future<void> _testAndFetch(BridgeProfile profile) async {
    final res = await ref.read(bridgeProvider.notifier).testProfile(profile);
    if (!mounted) return;
    setState(() => _remoteInfo = res.rawJson);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(res.message)));
  }

  @override
  Widget build(BuildContext context) {
    final engineUi = ref.watch(localEngineProvider);
    final engine = engineUi.status;
    final bridgeState = ref.watch(bridgeProvider);
    final active = bridgeState.activeProfile;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Go IDE Engine & Remote SSH'),
        actions: [
          IconButton(
            tooltip: 'Refresh Engine Status & Logs',
            onPressed: () => ref.read(localEngineProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openProfileDialog(),
        icon: const Icon(Icons.add_link_rounded),
        label: const Text('Add Remote Server'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
        children: [
          // Built-in Native Android Go Server Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        engine.running
                            ? Icons.memory_rounded
                            : Icons.power_settings_new_rounded,
                        color: engine.running
                            ? pulse.emeraldSuccess
                            : scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Built-in Go IDE Server Engine',
                          style: textTheme.titleMedium,
                        ),
                      ),
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          engine.running
                              ? 'Running :${engine.port}'
                              : (engine.bundled ? 'Stopped' : 'Unavailable'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    engine.bundled
                        ? 'Native Android Go binary (${engine.binaryPath}) runs locally inside CodePulse Studio.'
                        : 'Binary path not detected on this runtime (${engine.error ?? 'non-Android or debug desktop'}).',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (engine.error != null && engine.bundled) ...[
                    const SizedBox(height: 6),
                    Text(
                      engine.error!,
                      style: textTheme.labelSmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ],
                  if (engineUi.probeResult != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'API Probe: ${engineUi.probeResult!.message}',
                      style: textTheme.labelSmall?.copyWith(
                        color: engineUi.probeResult!.ok
                            ? pulse.emeraldSuccess
                            : scheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!engine.running)
                        FilledButton.icon(
                          onPressed: engineUi.busy
                              ? null
                              : () => ref
                                    .read(localEngineProvider.notifier)
                                    .start(),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Start Go Engine'),
                        )
                      else ...[
                        FilledButton.tonalIcon(
                          onPressed: engineUi.busy
                              ? null
                              : () => ref
                                    .read(localEngineProvider.notifier)
                                    .stop(),
                          icon: const Icon(Icons.stop_rounded, size: 18),
                          label: const Text('Stop'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: engineUi.busy
                              ? null
                              : () => ref
                                    .read(localEngineProvider.notifier)
                                    .restart(),
                          icon: const Icon(Icons.restart_alt_rounded, size: 18),
                          label: const Text('Restart'),
                        ),
                        FilledButton.icon(
                          onPressed: () async {
                            final res = await ref
                                .read(localEngineProvider.notifier)
                                .probeApi();
                            if (!context.mounted) return;
                            setState(() => _remoteInfo = res.rawJson);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(res.message)),
                            );
                          },
                          icon: const Icon(
                            Icons.health_and_safety_outlined,
                            size: 18,
                          ),
                          label: const Text('Probe Built-in API'),
                        ),
                      ],
                    ],
                  ),
                  if (engine.logs.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Go Engine Live Logs (${engine.logs.length})',
                      style: textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    Container(
                      height: 170,
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: pulse.codeBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: pulse.borderSubtle),
                      ),
                      child: ListView.builder(
                        itemCount: engine.logs.length,
                        itemBuilder: (c, i) => Text(
                          engine.logs[i],
                          style: pulse.monoStyle(c, color: pulse.codeText),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),
          Text(
            'Optional Remote Servers & SSH Tunnels',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          if (active != null &&
              active.mode == 'ssh_tunnel' &&
              active.sshHost.isNotEmpty) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        BridgeClient.buildSshTunnelCommand(
                          sshUser: active.sshUser,
                          sshHost: active.sshHost,
                          sshPort: active.sshPort,
                        ),
                        style: pulse.monoStyle(context),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy SSH Tunnel Command',
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(
                            text: BridgeClient.buildSshTunnelCommand(
                              sshUser: active.sshUser,
                              sshHost: active.sshHost,
                              sshPort: active.sshPort,
                            ),
                          ),
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Copied SSH tunnel command'),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],

          for (final profile in bridgeState.profiles)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          profile.isActive
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          color: profile.isActive
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: InkWell(
                            onTap: () => ref
                                .read(bridgeProvider.notifier)
                                .setActive(profile.id),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(profile.name, style: textTheme.titleSmall),
                                Text(
                                  profile.baseUrl,
                                  style: pulse.monoStyle(
                                    context,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit',
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: () =>
                              _openProfileDialog(existing: profile),
                        ),
                        if (bridgeState.profiles.length > 1)
                          IconButton(
                            tooltip: 'Delete',
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: scheme.error,
                            ),
                            onPressed: () => ref
                                .read(bridgeProvider.notifier)
                                .deleteProfile(profile.id),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            profile.lastStatus,
                            style: textTheme.labelSmall?.copyWith(
                              color:
                                  profile.lastStatus.startsWith('Go IDE') ||
                                      profile.lastStatus.startsWith('Connected')
                                  ? pulse.emeraldSuccess
                                  : scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: bridgeState.testing
                              ? null
                              : () => _testAndFetch(profile),
                          icon: bridgeState.testing
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.health_and_safety_outlined,
                                  size: 16,
                                ),
                          label: const Text('Test Health'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (_remoteInfo != null) ...[
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Engine / Server Info Payload',
                      style: textTheme.labelLarge,
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      _remoteInfo.toString(),
                      style: pulse.monoStyle(context),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
