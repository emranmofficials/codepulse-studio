import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../services/linux_env_service.dart';
import '../widgets/bootstrap_install_dialog.dart';

class LinuxEnvScreen extends ConsumerStatefulWidget {
  const LinuxEnvScreen({super.key});

  @override
  ConsumerState<LinuxEnvScreen> createState() => _LinuxEnvScreenState();
}

class _LinuxEnvScreenState extends ConsumerState<LinuxEnvScreen> {
  final _urlCtrl = TextEditingController();
  String? _localZipPath;
  String? _urlError;
  String? _lastVerifyOutput;
  bool _verifying = false;

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickLocalZip() async {
    final pf = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    final path = pf?.path;
    if (path != null && mounted) {
      setState(() {
        _localZipPath = path;
      });
    }
  }

  Future<void> _startInstall(BootstrapSourceType source) async {
    if (source == BootstrapSourceType.directUrl) {
      final err = LinuxEnvService.validateDirectUrl(_urlCtrl.text);
      setState(() => _urlError = err);
      if (err != null) return;
    } else if (source == BootstrapSourceType.localZip &&
        (_localZipPath == null || _localZipPath!.trim().isEmpty)) {
      await _pickLocalZip();
      if (!mounted) return;
      if (_localZipPath == null || _localZipPath!.trim().isEmpty) return;
    }

    final customUrl = source == BootstrapSourceType.directUrl
        ? _urlCtrl.text.trim()
        : null;
    final localPath = source == BootstrapSourceType.localZip
        ? _localZipPath
        : null;

    final confirmed = await showBootstrapInstallConfirmDialog(
      context,
      source: source,
      hardware: ref.read(linuxEnvProvider).status.hardware,
      customUrl: customUrl,
      localPath: localPath,
    );
    if (!confirmed || !mounted) return;

    final ok = await ref
        .read(linuxEnvProvider.notifier)
        .startInstall(
          sourceType: source,
          customUrl: customUrl,
          localPath: localPath,
        );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Unable to start installer (already running or Android native channel unavailable).',
          ),
        ),
      );
    }
  }

  Future<void> _verifyShellNow() async {
    if (_verifying) return;
    setState(() {
      _verifying = true;
      _lastVerifyOutput = null;
    });
    try {
      final res = await ref
          .read(linuxEnvServiceProvider)
          .executeCommand(
            command: 'uname -m && echo "PREFIX=\$PREFIX" && (which bash || which dash || which sh)',
            timeoutSeconds: 15,
          );
      if (mounted) {
        setState(() {
          _lastVerifyOutput =
              '[${res.shellUsed} · exit ${res.exitCode} · ${res.durationMs}ms]\n${res.output}';
        });
      }
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  Future<void> _confirmReset({required bool wipeHome}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          wipeHome
              ? 'Wipe Full Environment (\$PREFIX + \$HOME)?'
              : 'Reset System Prefix (\$PREFIX Only)?',
        ),
        content: Text(
          wipeHome
              ? 'This permanently deletes both installed Linux packages (/usr) and your Termux home directory (/home).'
              : 'This deletes installed Linux packages (/usr) while keeping your files in \$HOME.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(wipeHome ? 'Wipe All' : 'Reset Prefix'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref
          .read(linuxEnvProvider.notifier)
          .resetEnvironment(wipeHome: wipeHome);
    }
  }

  Future<void> _copyText(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$label copied to clipboard.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final envState = ref.watch(linuxEnvProvider);
    final status = envState.status;
    final hw = status.hardware;
    final selectedSource = envState.selectedSource;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    final statusColor = status.installed
        ? pulse.emeraldSuccess
        : (status.phase.isActive ? scheme.primary : scheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Linux / Termux Environment'),
        actions: [
          IconButton(
            tooltip: 'Open Terminal Shell',
            onPressed: () => context.push(AppRoutes.terminal),
            icon: const Icon(Icons.terminal_rounded),
          ),
          IconButton(
            tooltip: 'Refresh Environment Status',
            onPressed: () => ref.read(linuxEnvProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Environment Status Header Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          status.installed
                              ? Icons.verified_rounded
                              : Icons.terminal_rounded,
                          color: statusColor,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                status.installed
                                    ? 'Bootstrap Rootfs Installed'
                                    : 'Bootstrap Environment Not Installed',
                                style: textTheme.titleMedium,
                              ),
                              Text(
                                status.installed
                                    ? 'Shell: ${status.installedShell ?? "sh"} · Used: ${status.diskUsageFormatted}'
                                    : 'Optional on-device Linux/Termux userspace & CLI runtime',
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Chip(
                          label: Text(
                            status.phase.isActive
                                ? status.phase.label
                                : (status.installed ? 'Ready' : 'Not Setup'),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    if (status.channelUnavailable) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          status.errorMessage ?? 'Native Android runtime unavailable on this platform.',
                          style: textTheme.bodySmall,
                        ),
                      ),
                    ],
                    if (status.prefixPath.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        '\$PREFIX: ${status.prefixPath}',
                        style: pulse.monoStyle(
                          context,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '\$HOME: ${status.homePath}',
                        style: pulse.monoStyle(
                          context,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: _verifying ? null : _verifyShellNow,
                          icon: _verifying
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.play_arrow_rounded),
                          label: const Text('Run Shell Check'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => context.push(AppRoutes.terminal),
                          icon: const Icon(Icons.terminal_rounded),
                          label: const Text('Open Shell Console'),
                        ),
                      ],
                    ),
                    if (_lastVerifyOutput != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: pulse.obsidianCanvas,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: pulse.borderSubtle),
                        ),
                        child: SelectableText(
                          _lastVerifyOutput!,
                          style: pulse.monoStyle(
                            context,
                            color: pulse.emeraldSuccess,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 2. Device Hardware Telemetry Pills (AntiGem-style diagnostics)
            Text(
              'Device Hardware & Compatibility',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _TelemetryPill(
                            label: 'CPU Arch',
                            value: hw.arch,
                            accent: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _TelemetryPill(
                            label: 'VA Space',
                            value: hw.vaBits != null
                                ? '${hw.vaBits}-bit'
                                : 'N/A',
                            accent: hw.vaBits == 48
                                ? pulse.emeraldSuccess
                                : scheme.secondary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _TelemetryPill(
                            label: 'Atomics',
                            value: switch (hw.hasAtomics) {
                              true => 'Supported',
                              false => 'None',
                              null => 'N/A',
                            },
                            accent: hw.hasAtomics == true
                                ? pulse.emeraldSuccess
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Free Storage: ${hw.freeSpaceFormatted} · Relocation: ${hw.relocationMode == 'exact_binary_patch' ? 'Exact Binary' : 'Env + Script Paths'}',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 3. Installed Toolchain Badges
            if (status.availableTools.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('Detected PREFIX Binaries', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in status.availableTools.entries)
                        Chip(
                          avatar: Icon(
                            entry.value
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 16,
                            color: entry.value
                                ? pulse.emeraldSuccess
                                : scheme.onSurfaceVariant,
                          ),
                          label: Text(
                            entry.key,
                            style: pulse.monoStyle(context),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 16),

            // 4. Bootstrap Source Selector & Installer
            Text('Bootstrap Archive Source', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final source in BootstrapSourceType.values)
                      _SourceOptionTile(
                        source: source,
                        selected: selectedSource == source,
                        enabled:
                            !status.phase.isActive &&
                            !(source == BootstrapSourceType.fullHuggingFace &&
                                !hw.huggingFaceAvailable),
                        subtitleOverride:
                            source == BootstrapSourceType.fullHuggingFace &&
                                !hw.huggingFaceAvailable
                            ? 'Hugging Face mirror only hosts ARM64 builds (use GitHub on x86_64).'
                            : null,
                        onTap: () => ref
                            .read(linuxEnvProvider.notifier)
                            .selectSource(source),
                      ),

                    if (selectedSource == BootstrapSourceType.directUrl) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: _urlCtrl,
                        keyboardType: TextInputType.url,
                        enabled: !status.phase.isActive,
                        decoration: InputDecoration(
                          labelText: 'Bootstrap HTTPS URL',
                          hintText:
                              'https://github.com/.../bootstrap-aarch64.zip',
                          errorText: _urlError,
                        ),
                      ),
                    ],

                    if (selectedSource == BootstrapSourceType.localZip) ...[
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: status.phase.isActive ? null : _pickLocalZip,
                        icon: const Icon(Icons.folder_zip_outlined),
                        label: Text(
                          _localZipPath == null
                              ? 'Choose Rootfs / Bootstrap .zip File'
                              : 'Selected: ${_localZipPath!.split('/').last}',
                        ),
                      ),
                    ],

                    const SizedBox(height: 12),

                    if (status.phase.isActive) ...[
                      LinearProgressIndicator(
                        value: status.progressFraction > 0
                            ? status.progressFraction
                            : null,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '${status.phase.label}: ${status.currentItem}',
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodySmall,
                            ),
                          ),
                          Text(
                            status.speedText,
                            style: pulse.monoStyle(
                              context,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                      if (status.totalBytes > 0) ...[
                        const SizedBox(height: 2),
                        Text(
                          '${LinuxEnvService.formatBytes(status.bytesDownloaded)} / ${LinuxEnvService.formatBytes(status.totalBytes)}',
                          style: pulse.monoStyle(
                            context,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () =>
                            ref.read(linuxEnvProvider.notifier).cancelInstall(),
                        icon: Icon(
                          Icons.stop_circle_outlined,
                          color: scheme.error,
                        ),
                        label: Text(
                          'Cancel Installation',
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                    ] else ...[
                      if (status.phase == EnvInstallerPhase.error &&
                          status.errorMessage != null) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            status.errorMessage!,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                      FilledButton.icon(
                        onPressed: () => _startInstall(selectedSource),
                        icon: Icon(
                          status.installed
                              ? Icons.sync_rounded
                              : Icons.download_rounded,
                        ),
                        label: Text(
                          status.installed
                              ? 'Reinstall Environment'
                              : 'Download & Install Environment',
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 5. Verified Archive Metadata & Manual Mirrors
            Text(
              'SHA-256 Digest & Manual Release Pages',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Asset: ${hw.expectedRootfsAsset} (${LinuxEnvService.formatBytes(hw.expectedRootfsSizeBytes)})',
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      'SHA-256: ${hw.expectedRootfsSha256}',
                      style: pulse.monoStyle(
                        context,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () =>
                              _copyText('SHA-256', hw.expectedRootfsSha256),
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('Copy SHA-256'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => ref
                              .read(appUpdateServiceProvider)
                              .openExternalUrl(hw.githubRootfsPage),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: const Text('GitHub rootfs-v2'),
                        ),
                        if (hw.huggingFaceAvailable)
                          OutlinedButton.icon(
                            onPressed: () => ref
                                .read(appUpdateServiceProvider)
                                .openExternalUrl(hw.huggingFaceRootfsPage),
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 16,
                            ),
                            label: const Text('Hugging Face'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 6. Installer Console Logs
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Installer Logs (${status.logs.length})',
                  style: textTheme.titleMedium,
                ),
                Row(
                  children: [
                    TextButton(
                      onPressed: status.logs.isEmpty
                          ? null
                          : () => _copyText('Logs', status.logs.join('\n')),
                      child: const Text('Copy'),
                    ),
                    TextButton(
                      onPressed: status.logs.isEmpty
                          ? null
                          : () =>
                                ref.read(linuxEnvProvider.notifier).clearLogs(),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              ],
            ),
            Card(
              child: Container(
                height: 200,
                decoration: BoxDecoration(
                  color: pulse.obsidianCanvas,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: status.logs.isEmpty
                    ? Center(
                        child: Text(
                          'No installer events yet.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(10),
                        itemCount: status.logs.length,
                        itemBuilder: (ctx, i) => Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: SelectableText(
                            status.logs[i],
                            style: pulse.monoStyle(
                              context,
                              color: status.logs[i].contains('ERROR')
                                  ? scheme.error
                                  : pulse.emeraldSuccess,
                            ),
                          ),
                        ),
                      ),
              ),
            ),

            const SizedBox(height: 16),

            // 7. Reset & Wipe Actions
            Text('Maintenance & Reset', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.cleaning_services_outlined),
                    title: const Text('Reset System Prefix (\$PREFIX Only)'),
                    subtitle: const Text(
                      'Removes installed packages in /usr while keeping \$HOME',
                    ),
                    onTap: () => _confirmReset(wipeHome: false),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(
                      Icons.delete_forever_outlined,
                      color: scheme.error,
                    ),
                    title: Text(
                      'Wipe Complete Environment (\$PREFIX + \$HOME)',
                      style: TextStyle(color: scheme.error),
                    ),
                    subtitle: const Text(
                      'Frees all rootfs disk space inside CodePulse',
                    ),
                    onTap: () => _confirmReset(wipeHome: true),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _TelemetryPill extends StatelessWidget {
  const _TelemetryPill({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelLarge?.copyWith(
              color: accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceOptionTile extends StatelessWidget {
  const _SourceOptionTile({
    required this.source,
    required this.selected,
    required this.enabled,
    required this.onTap,
    this.subtitleOverride,
  });

  final BootstrapSourceType source;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;
  final String? subtitleOverride;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        selected: selected,
        button: true,
        enabled: enabled,
        label: '${source.title}. ${subtitleOverride ?? source.subtitle}',
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 1.5 : 1.0,
              ),
              color: selected ? scheme.primaryContainer.withAlpha(45) : null,
            ),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: !enabled
                        ? scheme.onSurfaceVariant.withAlpha(110)
                        : (selected ? scheme.primary : scheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              source.title,
                              style: textTheme.titleSmall?.copyWith(
                                color: enabled
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Chip(
                            label: Text(source.badge),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitleOverride ?? source.subtitle,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
