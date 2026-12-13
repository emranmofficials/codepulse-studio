import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../services/cli_agents_service.dart';
import '../services/linux_env_service.dart';
import '../widgets/bootstrap_install_dialog.dart';
import '../widgets/codepulse_logo.dart';

/// Focused first-launch & upgrade startup gate mirroring AntiGem's bootstrap
/// flow so users install Termux/Linux rootfs before running local CLI agents,
/// or explicitly defer to Direct API Engine mode.
class BootstrapGateScreen extends ConsumerStatefulWidget {
  const BootstrapGateScreen({super.key});

  @override
  ConsumerState<BootstrapGateScreen> createState() =>
      _BootstrapGateScreenState();
}

class _BootstrapGateScreenState extends ConsumerState<BootstrapGateScreen> {
  final _urlCtrl = TextEditingController();
  final _logScrollCtrl = ScrollController();

  BootstrapSourceType _selectedSource = BootstrapSourceType.fullGithub;
  String? _localZipPath;
  String? _localZipName;
  bool _showLogs = true;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _logScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickLocalZip() async {
    final pf = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['zip'],
    );
    final path = pf?.path;
    if (path == null || path.trim().isEmpty || !mounted) return;
    setState(() {
      _selectedSource = BootstrapSourceType.localZip;
      _localZipPath = path;
      _localZipName = pf?.name;
    });
  }

  Future<void> _startDownload([BootstrapSourceType? overrideSource]) async {
    final source = overrideSource ?? _selectedSource;
    if (overrideSource != null) {
      setState(() => _selectedSource = overrideSource);
    }

    String? customUrl;
    String? localPath;

    if (source == BootstrapSourceType.directUrl) {
      final url = _urlCtrl.text.trim();
      if (!url.startsWith('https://')) {
        _showNotice('Enter a valid https:// bootstrap archive URL.');
        return;
      }
      customUrl = url;
    }

    if (source == BootstrapSourceType.localZip) {
      if (_localZipPath == null || _localZipPath!.isEmpty) {
        await _pickLocalZip();
        if (!mounted || _localZipPath == null || _localZipPath!.isEmpty) {
          return;
        }
      }
      localPath = _localZipPath;
    }

    final confirmed = await showBootstrapInstallConfirmDialog(
      context,
      source: source,
      hardware: ref.read(linuxEnvProvider).status.hardware,
      customUrl: customUrl,
      localPath: localPath,
    );
    if (!confirmed || !mounted) return;

    await ref
        .read(linuxEnvProvider.notifier)
        .startInstall(
          sourceType: source,
          customUrl: customUrl,
          localPath: localPath,
        );
  }

  Future<void> _skipToApiOnly() async {
    await ref.read(appSettingsProvider.notifier).setBootstrapGateDeferred(true);
    await ref.read(appSettingsProvider.notifier).setOnboardingCompleted(true);
    await ref.read(cliAgentsProvider.notifier).setActiveAgent(CliAgentKind.api);
    if (!mounted) return;
    if (GoRouter.of(context).canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.agent);
    }
  }

  Future<void> _enterDestination(String route) async {
    await ref
        .read(appSettingsProvider.notifier)
        .setBootstrapGateDeferred(false);
    await ref.read(appSettingsProvider.notifier).setOnboardingCompleted(true);
    if (!mounted) return;
    context.go(route);
  }

  void _showNotice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    final envState = ref.watch(linuxEnvProvider);
    final status = envState.status;
    final hw = status.hardware;

    final enoughSpace = StartupGatePolicy.hasEnoughSpaceFor(
      freeSpaceBytes: hw.freeSpaceBytes,
      source: _selectedSource,
    );

    final options = <BootstrapSourceType>[
      BootstrapSourceType.fullGithub,
      if (hw.huggingFaceAvailable) BootstrapSourceType.fullHuggingFace,
      BootstrapSourceType.baseMinimum,
      BootstrapSourceType.directUrl,
      BootstrapSourceType.localZip,
    ];

    return PopScope(
      canPop: GoRouter.of(context).canPop() && !status.phase.isActive,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (status.phase.isActive) {
          _showNotice(
            'Bootstrap install is running. Tap "Continue in Background" or "Cancel".',
          );
        }
      },
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.32, 1.0],
              colors: [
                scheme.primary.withAlpha(24),
                scheme.surface,
                scheme.surface,
              ],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 16, 8),
                      child: Row(
                        children: [
                          const CodePulseLogo(size: 38),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'CodePulse',
                                  style: textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  'LOCAL LINUX & CLI BOOTSTRAP',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: scheme.primary,
                                    letterSpacing: 1.0,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (GoRouter.of(context).canPop() &&
                              !status.phase.isActive)
                            IconButton(
                              tooltip: 'Close',
                              onPressed: () => context.pop(),
                              icon: const Icon(Icons.close_rounded),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _HeroIntroCard(
                              installed: status.installed,
                              isActive: status.phase.isActive,
                            ),
                            const SizedBox(height: 12),
                            _HardwareReadinessCard(
                              hw: hw,
                              enoughSpace: enoughSpace,
                            ),
                            const SizedBox(height: 12),
                            if (status.phase.isActive ||
                                status.phase == EnvInstallerPhase.error ||
                                status.installed) ...[
                              _PipelineStepperCard(phase: status.phase),
                              const SizedBox(height: 12),
                            ],
                            if (status.installed) ...[
                              _VerifiedReadyCard(status: status),
                              const SizedBox(height: 12),
                            ] else if (status.phase.isActive) ...[
                              _ActiveProgressCard(
                                status: status,
                                showLogs: _showLogs,
                                logScrollCtrl: _logScrollCtrl,
                                onToggleLogs: () =>
                                    setState(() => _showLogs = !_showLogs),
                                onCancel: () => ref
                                    .read(linuxEnvProvider.notifier)
                                    .cancelInstall(),
                              ),
                              const SizedBox(height: 12),
                            ] else ...[
                              if (status.phase == EnvInstallerPhase.error &&
                                  status.errorMessage != null) ...[
                                _ErrorRecoveryCard(
                                  errorMessage: status.errorMessage!,
                                  logs: status.logs,
                                  showMirrorFallback:
                                      _selectedSource ==
                                          BootstrapSourceType.fullGithub &&
                                      hw.huggingFaceAvailable,
                                  onRetry: () => _startDownload(),
                                  onTryMirror: () => _startDownload(
                                    BootstrapSourceType.fullHuggingFace,
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                              Text(
                                'Select Bootstrap Package',
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              for (final src in options)
                                _SourceChoiceCard(
                                  source: src,
                                  selected: _selectedSource == src,
                                  archLabel: hw.arch,
                                  localZipName: _localZipName,
                                  onTap: () {
                                    setState(() => _selectedSource = src);
                                    if (src == BootstrapSourceType.localZip &&
                                        _localZipPath == null) {
                                      _pickLocalZip();
                                    }
                                  },
                                ),
                              if (_selectedSource ==
                                  BootstrapSourceType.directUrl) ...[
                                const SizedBox(height: 4),
                                TextField(
                                  controller: _urlCtrl,
                                  keyboardType: TextInputType.url,
                                  decoration: const InputDecoration(
                                    labelText: 'Direct HTTPS Bootstrap URL',
                                    hintText:
                                        'https://.../bootrapz_2026-11-19.zip',
                                    prefixIcon: Icon(Icons.link_rounded),
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                              if (_selectedSource ==
                                  BootstrapSourceType.localZip) ...[
                                const SizedBox(height: 4),
                                OutlinedButton.icon(
                                  onPressed: _pickLocalZip,
                                  icon: const Icon(Icons.folder_zip_outlined),
                                  label: Text(
                                    _localZipName == null
                                        ? 'Choose rootfs .zip archive'
                                        : 'Selected: $_localZipName',
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                              if (!enoughSpace)
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: scheme.errorContainer,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.sd_storage_outlined,
                                        color: scheme.onErrorContainer,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          'Free space (${hw.freeSpaceFormatted}) may be tight for full unpack (~1.8 GB needed). Free storage or select Termux Base Minimum.',
                                          style: textTheme.bodySmall?.copyWith(
                                            color: scheme.onErrorContainer,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (_selectedSource ==
                                  BootstrapSourceType.baseMinimum)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: pulse.fillSubtle,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: scheme.outlineVariant,
                                      ),
                                    ),
                                    child: Text(
                                      'Note: Termux Base Minimum (~35 MB) installs bash/apt coreutils without glibc. Choose Full Linux Rootfs to run Claude Code or OpenCode binaries.',
                                      style: textTheme.bodySmall?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    _BottomGateBar(
                      status: status,
                      onStart: () => _startDownload(),
                      onSkipApiOnly: _skipToApiOnly,
                      onContinueBackground: () =>
                          _enterDestination(AppRoutes.agent),
                      onOpenCliAgents: () =>
                          _enterDestination(AppRoutes.cliAgents),
                      onOpenWorkspace: () => _enterDestination(AppRoutes.agent),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroIntroCard extends StatelessWidget {
  const _HeroIntroCard({required this.installed, required this.isActive});

  final bool installed;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    final (IconData icon, String title, String desc, Color tint) = installed
        ? (
            Icons.verified_rounded,
            'Linux Runtime Ready',
            'Isolated Termux environment, shell, TLS certs, and glibc loader are active inside CodePulse private storage.',
            pulse.emeraldSuccess,
          )
        : isActive
        ? (
            Icons.downloading_rounded,
            'Installing Local Linux Environment…',
            'Downloading, verifying SHA-256 checksum, relocating prefixes, and running shell self-check.',
            scheme.primary,
          )
        : (
            Icons.terminal_rounded,
            'Download Local Linux Environment',
            'One-time local Linux setup: unlocks Claude Code CLI, OpenCode (200+ providers), Codex, git, node, and bash natively with zero root.',
            scheme.primary,
          );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: tint.withAlpha(30),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: tint, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    desc,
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
    );
  }
}

class _HardwareReadinessCard extends StatelessWidget {
  const _HardwareReadinessCard({required this.hw, required this.enoughSpace});

  final DeviceHardwareInfo hw;
  final bool enoughSpace;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: _StatPill(label: 'ARCH', value: hw.arch),
            ),
            Expanded(
              child: _StatPill(label: 'FREE', value: hw.freeSpaceFormatted),
            ),
            Expanded(
              child: _StatPill(
                label: 'VA SPACE',
                value: hw.vaBits != null ? '${hw.vaBits}-bit' : 'Auto',
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: (enoughSpace ? pulse.emeraldSuccess : scheme.error)
                    .withAlpha(28),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                enoughSpace ? 'Ready' : 'Low',
                style: textTheme.labelSmall?.copyWith(
                  color: enoughSpace ? pulse.emeraldSuccess : scheme.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(
            color: scheme.onSurfaceVariant,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _PipelineStepperCard extends StatelessWidget {
  const _PipelineStepperCard({required this.phase});

  final EnvInstallerPhase phase;

  int get _activeIdx => switch (phase) {
    EnvInstallerPhase.downloading => 0,
    EnvInstallerPhase.extracting => 1,
    EnvInstallerPhase.configuring => 2,
    EnvInstallerPhase.verifying => 3,
    EnvInstallerPhase.success => 4,
    _ => -1,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;
    const stages = ['Download', 'Extract', 'Relocate', 'Verify'];
    final activeIdx = _activeIdx;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            for (var i = 0; i < stages.length; i++) ...[
              Expanded(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 13,
                      backgroundColor: activeIdx > i
                          ? pulse.emeraldSuccess
                          : (activeIdx == i
                                ? scheme.primary
                                : scheme.surfaceContainerHighest),
                      foregroundColor: activeIdx >= i
                          ? scheme.onPrimary
                          : scheme.onSurfaceVariant,
                      child: activeIdx > i
                          ? const Icon(Icons.check_rounded, size: 15)
                          : Text('${i + 1}', style: textTheme.labelSmall),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      stages[i],
                      style: textTheme.labelSmall?.copyWith(
                        fontWeight: activeIdx == i
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: activeIdx >= i
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (i < stages.length - 1)
                Expanded(
                  child: Divider(
                    thickness: 2,
                    color: activeIdx > i
                        ? pulse.emeraldSuccess
                        : scheme.outlineVariant,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActiveProgressCard extends StatelessWidget {
  const _ActiveProgressCard({
    required this.status,
    required this.showLogs,
    required this.logScrollCtrl,
    required this.onToggleLogs,
    required this.onCancel,
  });

  final LinuxEnvStatus status;
  final bool showLogs;
  final ScrollController logScrollCtrl;
  final VoidCallback onToggleLogs;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;
    final pct = (status.progressFraction * 100).clamp(0, 100).round();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${status.phase.label}: ${status.currentItem}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '$pct%',
                  style: pulse.monoStyle(context, color: scheme.primary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                minHeight: 7,
                value: status.progressFraction > 0
                    ? status.progressFraction
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  status.phase == EnvInstallerPhase.downloading &&
                          status.totalBytes > 0
                      ? '${LinuxEnvService.formatBytes(status.bytesDownloaded)} / ${LinuxEnvService.formatBytes(status.totalBytes)}'
                      : status.phase.label,
                  style: pulse.monoStyle(
                    context,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  status.speedText,
                  style: pulse.monoStyle(context, color: scheme.primary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: onToggleLogs,
                  icon: Icon(
                    showLogs
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                  ),
                  label: Text(showLogs ? 'Hide Logs' : 'Show Logs'),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: onCancel,
                  icon: Icon(
                    Icons.stop_circle_outlined,
                    size: 18,
                    color: scheme.error,
                  ),
                  label: Text('Cancel', style: TextStyle(color: scheme.error)),
                ),
              ],
            ),
            if (showLogs && status.logs.isNotEmpty)
              Container(
                height: 150,
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: ListView.builder(
                  controller: logScrollCtrl,
                  itemCount: status.logs.length,
                  itemBuilder: (context, idx) => Text(
                    status.logs[idx],
                    style: pulse.monoStyle(
                      context,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ErrorRecoveryCard extends StatelessWidget {
  const _ErrorRecoveryCard({
    required this.errorMessage,
    required this.logs,
    required this.showMirrorFallback,
    required this.onRetry,
    required this.onTryMirror,
  });

  final String errorMessage;
  final List<String> logs;
  final bool showMirrorFallback;
  final VoidCallback onRetry;
  final VoidCallback onTryMirror;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    return Card(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  color: scheme.onErrorContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Bootstrap Setup Failed',
                    style: textTheme.titleSmall?.copyWith(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              errorMessage,
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
            if (logs.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                logs.last,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: pulse.monoStyle(context, color: scheme.onErrorContainer),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Retry'),
                ),
                if (showMirrorFallback)
                  FilledButton.icon(
                    onPressed: onTryMirror,
                    icon: const Icon(Icons.cloud_download_outlined, size: 18),
                    label: const Text('Try Hugging Face Mirror'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _VerifiedReadyCard extends StatelessWidget {
  const _VerifiedReadyCard({required this.status});

  final LinuxEnvStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;
    final detected = status.availableTools.entries
        .where((e) => e.value)
        .map((e) => e.key)
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle_rounded, color: pulse.emeraldSuccess),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Shell: ${status.installedShell ?? "sh"} · ${status.diskUsageFormatted}',
                    style: textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (detected.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tool in detected)
                    Chip(
                      label: Text(tool),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Next step: Install Claude Code, OpenCode, or Codex inside CLI Agents & OAuth Manager, or start directly in CodePulse Workspace.',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceChoiceCard extends StatelessWidget {
  const _SourceChoiceCard({
    required this.source,
    required this.selected,
    required this.archLabel,
    required this.localZipName,
    required this.onTap,
  });

  final BootstrapSourceType source;
  final bool selected;
  final String archLabel;
  final String? localZipName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final subtitle =
        source == BootstrapSourceType.localZip && localZipName != null
        ? 'Selected file: $localZipName'
        : source == BootstrapSourceType.baseMinimum
        ? 'Official termux/termux-packages bootstrap-$archLabel.zip (~35 MB)'
        : source.subtitle;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 1.5 : 1.0,
            ),
            color: selected
                ? scheme.primaryContainer.withAlpha(42)
                : scheme.surfaceContainerLow,
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            source.title,
                            style: textTheme.titleSmall,
                          ),
                        ),
                        Chip(
                          label: Text(source.badge),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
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
    );
  }
}

class _BottomGateBar extends StatelessWidget {
  const _BottomGateBar({
    required this.status,
    required this.onStart,
    required this.onSkipApiOnly,
    required this.onContinueBackground,
    required this.onOpenCliAgents,
    required this.onOpenWorkspace,
  });

  final LinuxEnvStatus status;
  final VoidCallback onStart;
  final VoidCallback onSkipApiOnly;
  final VoidCallback onContinueBackground;
  final VoidCallback onOpenCliAgents;
  final VoidCallback onOpenWorkspace;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (status.installed) ...[
            FilledButton.icon(
              onPressed: onOpenCliAgents,
              icon: const Icon(Icons.smart_toy_outlined),
              label: const Text('Setup CLI Agent & OAuth →'),
            ),
            const SizedBox(height: 6),
            OutlinedButton(
              onPressed: onOpenWorkspace,
              child: const Text('Open CodePulse Workspace'),
            ),
          ] else if (status.phase.isActive) ...[
            OutlinedButton.icon(
              onPressed: onContinueBackground,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Continue to Workspace While Downloading'),
            ),
          ] else ...[
            FilledButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.download_rounded),
              label: const Text('Download & Setup Environment'),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: onSkipApiOnly,
              child: const Text('Skip Bootstrap (Use Direct API Engine Only)'),
            ),
          ],
        ],
      ),
    );
  }
}
