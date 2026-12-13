import 'package:flutter/material.dart';

import '../services/linux_env_service.dart';

/// Asks before a possibly large Linux environment download/unpack.
///
/// Shows the selected source, download size, estimated peak disk usage and
/// current free space so a 400 MB rootfs can never start silently.
Future<bool> showBootstrapInstallConfirmDialog(
  BuildContext context, {
  required BootstrapSourceType source,
  required DeviceHardwareInfo hardware,
  String? customUrl,
  String? localPath,
}) async {
  final downloadBytes = source.estimatedDownloadBytes;
  final remote = source != BootstrapSourceType.localZip;
  final peakBytes = switch (source) {
    BootstrapSourceType.fullGithub || BootstrapSourceType.fullHuggingFace =>
      StartupGatePolicy.minRecommendedFullBytes,
    BootstrapSourceType.baseMinimum =>
      StartupGatePolicy.minRecommendedBaseBytes,
    BootstrapSourceType.directUrl || BootstrapSourceType.localZip => null,
  };

  final freeBytes = hardware.freeSpaceBytes;
  final freeKnown = freeBytes > 0;
  final enough = StartupGatePolicy.hasEnoughSpaceFor(
    freeSpaceBytes: freeBytes,
    source: source,
  );
  final blocked = freeKnown && !enough;

  final mirror = switch (source) {
    BootstrapSourceType.fullGithub => 'GitHub · AntiGem rootfs-v2',
    BootstrapSourceType.fullHuggingFace => 'Hugging Face · ARM64 mirror',
    BootstrapSourceType.baseMinimum => 'Official termux-packages bootstrap',
    BootstrapSourceType.directUrl => 'Custom HTTPS URL',
    BootstrapSourceType.localZip => 'Local ZIP · offline install',
  };

  final detail = switch (source) {
    BootstrapSourceType.directUrl =>
      (customUrl == null || customUrl.isEmpty) ? null : customUrl,
    BootstrapSourceType.localZip =>
      (localPath == null || localPath.isEmpty)
          ? null
          : localPath.split('/').last,
    _ => null,
  };

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      return AlertDialog(
        icon: Icon(
          remote
              ? Icons.download_for_offline_rounded
              : Icons.folder_zip_rounded,
        ),
        title: Text(
          remote ? 'Download Linux environment?' : 'Install local ZIP?',
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _InfoRow(label: 'Source', value: source.title),
                _InfoRow(label: 'Mirror', value: mirror),
                if (detail != null)
                  _InfoRow(
                    label: source == BootstrapSourceType.directUrl
                        ? 'URL'
                        : 'File',
                    value: detail,
                  ),
                _InfoRow(
                  label: 'Download',
                  value: switch (source) {
                    BootstrapSourceType.localZip => 'None (local file)',
                    BootstrapSourceType.directUrl => 'Read from server',
                    _ => LinuxEnvService.formatBytes(downloadBytes),
                  },
                ),
                _InfoRow(
                  label: 'Peak disk use',
                  value: peakBytes == null
                      ? 'Checked by installer'
                      : '~${LinuxEnvService.formatBytes(peakBytes)}',
                ),
                _InfoRow(
                  label: 'Free space',
                  value: freeKnown ? hardware.freeSpaceFormatted : 'Unknown',
                  valueColor: blocked ? scheme.error : null,
                ),
                const SizedBox(height: 10),
                if (blocked)
                  Text(
                    'Not enough free space for this environment. '
                    'Free up storage or choose the lightweight option.',
                    style: TextStyle(color: scheme.error),
                  )
                else
                  Text(
                    remote
                        ? 'The archive is verified with SHA-256 before it is '
                              'unpacked. Wi-Fi is recommended for the full '
                              'environment.'
                        : 'The archive is verified before it is unpacked into '
                              'the app environment.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: blocked ? null : () => Navigator.of(ctx).pop(true),
            child: Text(switch (source) {
              BootstrapSourceType.localZip => 'Install',
              BootstrapSourceType.directUrl => 'Download & install',
              _ => 'Download (~${LinuxEnvService.formatBytes(downloadBytes)})',
            }),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 108,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                color: valueColor ?? theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
