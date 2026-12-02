import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../services/app_update_service.dart';

enum _UpdateDownloadPhase { idle, downloading, completed, error }

/// AntiGem-inspired OTA update dialog showing version transition, scrollable
/// numbered changelog, live download progress, and native PackageInstaller launch.
class AppUpdateDialog extends ConsumerStatefulWidget {
  const AppUpdateDialog({super.key, required this.updateInfo});

  final AppUpdateInfo updateInfo;

  static Future<void> show(BuildContext context, AppUpdateInfo info) {
    return showDialog<void>(
      context: context,
      barrierDismissible: !info.isCritical,
      builder: (_) => AppUpdateDialog(updateInfo: info),
    );
  }

  @override
  ConsumerState<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends ConsumerState<AppUpdateDialog> {
  _UpdateDownloadPhase _phase = _UpdateDownloadPhase.idle;
  double _progress = 0;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  File? _downloadedFile;
  String? _errorMsg;
  bool _needsInstallPermission = false;

  String _formatSize(int bytes) {
    if (bytes <= 0) return '0 MB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _startDownloadOrInstall() async {
    final updater = ref.read(appUpdateServiceProvider);

    if (_phase == _UpdateDownloadPhase.completed && _downloadedFile != null) {
      final status = await updater.installApk(_downloadedFile!.path);
      if (mounted && status == 'needs_permission') {
        setState(() => _needsInstallPermission = true);
      }
      return;
    }

    if (_phase == _UpdateDownloadPhase.downloading) return;

    setState(() {
      _phase = _UpdateDownloadPhase.downloading;
      _progress = 0;
      _downloadedBytes = 0;
      _totalBytes = 0;
      _errorMsg = null;
      _needsInstallPermission = false;
    });

    try {
      final file = await updater.downloadApk(
        downloadUrl: widget.updateInfo.downloadUrl,
        onProgress: (p, down, total) {
          if (!mounted) return;
          setState(() {
            _progress = p;
            _downloadedBytes = down;
            _totalBytes = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _phase = _UpdateDownloadPhase.completed;
        _downloadedFile = file;
      });
      final status = await updater.installApk(file.path);
      if (mounted && status == 'needs_permission') {
        setState(() => _needsInstallPermission = true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdateDownloadPhase.error;
        _errorMsg = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.updateInfo;
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;
    final isDownloading = _phase == _UpdateDownloadPhase.downloading;

    return PopScope(
      canPop: !info.isCritical && !isDownloading,
      child: Dialog(
        backgroundColor: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: pulse.borderSubtle),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      shape: BoxShape.circle,
                      border: Border.all(color: scheme.primary),
                    ),
                    child: Icon(
                      Icons.rocket_launch_rounded,
                      color: scheme.primary,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'New Update Available',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          info.isCritical
                              ? 'Critical Release'
                              : (info.isBeta ? 'Beta Release' : 'Release Update'),
                          style: textTheme.labelMedium?.copyWith(
                            color: info.isCritical
                                ? scheme.error
                                : scheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Version Transition Pill
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: pulse.fillSubtle,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Text(
                      'v${info.currentVersionName}',
                      style: pulse.monoStyle(
                        context,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: scheme.primary,
                      ),
                    ),
                    Text(
                      'v${info.versionName}',
                      style: pulse.monoStyle(
                        context,
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              Text(
                "WHAT'S NEW",
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  letterSpacing: 0.8,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),

              // Scrollable Numbered Changelog Box
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 165),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: pulse.thinkingBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: pulse.borderSubtle),
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: info.changelog.length,
                  itemBuilder: (ctx, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 22,
                          child: Text(
                            '${i + 1}.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            info.changelog[i],
                            style: textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 14),

              // Download Progress / Status
              if (_phase == _UpdateDownloadPhase.downloading) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Downloading APK…',
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '${(_progress * 100).round()}%',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: _totalBytes > 0 ? _progress : null),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${_formatSize(_downloadedBytes)} / ${_formatSize(_totalBytes)}',
                    style: pulse.monoStyle(
                      context,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ] else if (_phase == _UpdateDownloadPhase.completed) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        size: 18,
                        color: pulse.emeraldSuccess,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _needsInstallPermission
                              ? 'Allow "Install unknown apps" in Settings, then tap Install.'
                              : 'Downloaded. Launching package installer…',
                          style: textTheme.bodySmall?.copyWith(
                            color: pulse.emeraldSuccess,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ] else if (_phase == _UpdateDownloadPhase.error) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Download failed: ${_errorMsg ?? 'Unknown error'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // Action Row
              Row(
                children: [
                  TextButton.icon(
                    onPressed: () =>
                        ref.read(appUpdateServiceProvider).openGitHubReleases(),
                    icon: const Icon(Icons.open_in_new_rounded, size: 15),
                    label: const Text('GitHub'),
                  ),
                  const Spacer(),
                  if (!info.isCritical && !isDownloading)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Later'),
                    ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    onPressed: isDownloading ? null : _startDownloadOrInstall,
                    icon: Icon(
                      _phase == _UpdateDownloadPhase.completed
                          ? Icons.install_mobile_rounded
                          : Icons.download_rounded,
                      size: 16,
                    ),
                    label: Text(
                      switch (_phase) {
                        _UpdateDownloadPhase.downloading => 'Downloading',
                        _UpdateDownloadPhase.completed => 'Install',
                        _UpdateDownloadPhase.error => 'Retry',
                        _UpdateDownloadPhase.idle => 'Update',
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
