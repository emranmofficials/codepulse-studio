import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/local_auth.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../models/agent_models.dart';
import '../providers/app_providers.dart';
import '../services/app_update_service.dart';
import '../widgets/app_shell.dart';
import '../widgets/app_update_dialog.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _instructionsCtrl = TextEditingController();
  bool _initializedCtrl = false;
  bool _checkingUpdates = false;
  InstalledAppVersion? _installedVersion;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final v = await ref.read(appUpdateServiceProvider).getInstalledVersion();
      if (mounted) setState(() => _installedVersion = v);
    });
  }

  Future<void> _checkNow({bool? betaOverride}) async {
    if (_checkingUpdates) return;
    setState(() => _checkingUpdates = true);
    try {
      final beta = betaOverride ?? ref.read(appSettingsProvider).betaUpdates;
      final info = await ref
          .read(appUpdateServiceProvider)
          .checkForUpdates(betaEnabled: beta);
      await ref.read(appSettingsProvider.notifier).markUpdateCheckedNow();
      if (!mounted) return;
      if (info != null) {
        await AppUpdateDialog.show(context, info);
      } else {
        final v = _installedVersion?.versionName ?? '1.0.0';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('CodePulse is up to date (v$v).')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Update check failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _checkingUpdates = false);
    }
  }

  @override
  void dispose() {
    _instructionsCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final usage = ref.watch(providersProvider.select((p) => p.usageTotals));
    final pulse = context.pulseColors;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isWide = MediaQuery.sizeOf(context).width >= 840;

    if (!_initializedCtrl && settings.customInstructions.isNotEmpty) {
      _instructionsCtrl.text = settings.customInstructions;
      _initializedCtrl = true;
    }

    return Scaffold(
      appBar: AppBar(
        leading: isWide
            ? null
            : IconButton(
                tooltip: 'Open Drawer',
                onPressed: () => appShellScaffoldKey.currentState?.openDrawer(),
                icon: const Icon(Icons.menu_rounded),
              ),
        title: const Text('Themes & Settings'),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Appearance & Themes', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.brightness_auto_outlined),
                          label: Text('System'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_outlined),
                          label: Text('Light'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_outlined),
                          label: Text('Dark'),
                        ),
                      ],
                      selected: {settings.themeMode},
                      onSelectionChanged: (set) {
                        ref
                            .read(appSettingsProvider.notifier)
                            .setThemeMode(set.first);
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Theme Presets',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in AppTheme.allThemes(
                          settings.customThemes,
                        ))
                          ChoiceChip(
                            avatar: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: preset.colorScheme.primary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: preset.colorScheme.surface,
                                  width: 1.5,
                                ),
                              ),
                            ),
                            label: Text(preset.name),
                            selected: preset.isDark
                                ? settings.darkThemeId == preset.id
                                : settings.lightThemeId == preset.id,
                            onSelected: (_) {
                              ref
                                  .read(appSettingsProvider.notifier)
                                  .setThemePreset(
                                    preset.id,
                                    isDark: preset.isDark,
                                  );
                              ref
                                  .read(appSettingsProvider.notifier)
                                  .setThemeMode(
                                    preset.isDark
                                        ? ThemeMode.dark
                                        : ThemeMode.light,
                                  );
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => context.push(AppRoutes.themeStudio),
                        icon: const Icon(Icons.color_lens_outlined, size: 18),
                        label: const Text('Open Theme Studio (Custom / JSON)'),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),
            Text('Agent Runtime', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: const Text('Default Execution Mode'),
                    subtitle: Text(settings.defaultMode.description),
                    trailing: DropdownButton<ExecutionMode>(
                      value: settings.defaultMode,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final m in ExecutionMode.values)
                          DropdownMenuItem(value: m, child: Text(m.label)),
                      ],
                      onChanged: (m) {
                        if (m != null) {
                          ref
                              .read(appSettingsProvider.notifier)
                              .setDefaultMode(m);
                        }
                      },
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Auto-Verify After Build'),
                    subtitle: const Text(
                      'Run HTML/CSS/JS/JSON checks after agent edits',
                    ),
                    value: settings.autoVerify,
                    onChanged: (v) =>
                        ref.read(appSettingsProvider.notifier).setAutoVerify(v),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text('Context Compaction Threshold'),
                            const Spacer(),
                            Text(
                              '${(settings.compactionThreshold * 100).round()}%',
                              style: pulse.monoStyle(
                                context,
                                color: pulse.cyanTelemetry,
                              ),
                            ),
                          ],
                        ),
                        Slider(
                          min: 0.40,
                          max: 0.85,
                          divisions: 9,
                          value: settings.compactionThreshold,
                          onChanged: (v) => ref
                              .read(appSettingsProvider.notifier)
                              .setCompactionThreshold(v),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            Text('Custom Agent Instructions', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    TextField(
                      controller: _instructionsCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        hintText: 'Global coding style or instructions injected into ContextBuilder…',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonal(
                        onPressed: () async {
                          await ref
                              .read(appSettingsProvider.notifier)
                              .setCustomInstructions(_instructionsCtrl.text);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Instructions saved'),
                              ),
                            );
                          }
                        },
                        child: const Text('Save Instructions'),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),
            Text('Security & Privacy', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Biometric Vault Lock'),
                    subtitle: const Text(
                      'Require fingerprint/biometrics on app launch',
                    ),
                    value: settings.biometricLock,
                    onChanged: (v) async {
                      if (v) {
                        final auth = LocalAuthentication();
                        final supported = await auth.isDeviceSupported();
                        if (!supported && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Biometric hardware unavailable.'),
                            ),
                          );
                          return;
                        }
                      }
                      await ref
                          .read(appSettingsProvider.notifier)
                          .setBiometricLock(v);
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(
                      Icons.enhanced_encryption_outlined,
                      color: pulse.emeraldSuccess,
                    ),
                    title: const Text('Encrypted Keystore Vault'),
                    subtitle: const Text(
                      'API keys & MCP tokens are encrypted locally via Android Keystore.',
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            Text('App Updates (OTA)', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.system_update_rounded,
                      color: scheme.primary,
                    ),
                    title: Text(
                      'Version v${_installedVersion?.versionName ?? '1.0.0'} '
                      '(Build ${_installedVersion?.versionCode ?? 1})',
                    ),
                    subtitle: const Text(
                      'Checks GitHub Releases via version.json',
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: _checkingUpdates ? null : () => _checkNow(),
                      child: _checkingUpdates
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Check Now'),
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Auto-Check on Launch'),
                    subtitle: const Text(
                      'Notify automatically when a new release is published',
                    ),
                    value: settings.autoCheckUpdates,
                    onChanged: (v) => ref
                        .read(appSettingsProvider.notifier)
                        .setAutoCheckUpdates(v),
                  ),
                  if (settings.autoCheckUpdates) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Row(
                        children: [
                          Text(
                            'Check every:',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              children: [
                                for (final h in const [6, 12, 24, 168])
                                  ChoiceChip(
                                    label: Text(h == 168 ? '7d' : '${h}h'),
                                    selected:
                                        settings.updateCheckIntervalHours == h,
                                    onSelected: (_) => ref
                                        .read(appSettingsProvider.notifier)
                                        .setUpdateCheckIntervalHours(h),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Get Beta Updates'),
                    subtitle: const Text(
                      'Receive pre-release builds until the next stable release',
                    ),
                    value: settings.betaUpdates,
                    onChanged: (v) async {
                      if (!v) {
                        await ref
                            .read(appSettingsProvider.notifier)
                            .setBetaUpdates(false);
                        return;
                      }
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Enable Beta Updates?'),
                          content: const Text(
                            'Beta builds contain early features and may be less stable. You can switch back anytime.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: const Text('Turn On'),
                            ),
                          ],
                        ),
                      );
                      if (confirm == true) {
                        await ref
                            .read(appSettingsProvider.notifier)
                            .setBetaUpdates(true);
                        await _checkNow(betaOverride: true);
                      }
                    },
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            Text('Agents & Runtime Environment', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.smart_toy_outlined),
                    title: const Text('CLI Agents & OAuth Manager'),
                    subtitle: Text(
                      ref.watch(
                        cliAgentsProvider.select(
                          (c) => 'Active Engine: ${c.activeAgent.title}',
                        ),
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.cliAgents),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.hub_outlined),
                    title: const Text('AI Providers & MCP Servers'),
                    subtitle: const Text(
                      'Configure Direct API keys across 108+ providers',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.go(AppRoutes.providers),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.layers_outlined),
                    title: const Text('Linux / Termux Bootstrap Env'),
                    subtitle: Text(
                      ref.watch(
                        linuxEnvProvider.select(
                          (e) => e.status.installed
                              ? '${e.status.installedShell ?? "sh"} · ${e.status.diskUsageFormatted}'
                              : 'Not installed (GitHub rootfs / Termux base)',
                        ),
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.linuxEnv),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.rocket_outlined),
                    title: const Text('Bootstrap Startup Gate'),
                    subtitle: const Text(
                      'Guided rootfs download & runtime readiness check',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.bootstrapGate),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.memory_rounded),
                    title: const Text('Go IDE Engine & SSH'),
                    subtitle: const Text(
                      'Bridge ports, health logs & SSH tunnels',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.bridge),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.auto_awesome_outlined),
                    title: const Text('Re-run Setup Wizard'),
                    subtitle: const Text(
                      'Guided agent choice & bootstrap walkthrough',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.onboarding),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            Text(
              'Developer Tools & Workspace Data',
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('API Network Inspector'),
                    subtitle: const Text(
                      'Capture masked LLM, MCP & Bridge HTTP calls',
                    ),
                    value: settings.networkInspectorEnabled,
                    onChanged: (v) => ref
                        .read(appSettingsProvider.notifier)
                        .setNetworkInspectorEnabled(v),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.network_check_rounded),
                    title: const Text('Open Network Inspector'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.networkInspector),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.account_tree_outlined),
                    title: const Text('GitHub & Source Control'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.github),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.auto_fix_high_outlined),
                    title: const Text('Agent Skills & SKILL.md Manager'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.skills),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.psychology_outlined),
                    title: const Text('Agent Memory & Checkpoints'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.memory),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.apps_rounded),
                    title: const Text('Mini-Apps Studio & Runner'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.miniApps),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.public_rounded),
                    title: const Text('Developer Browser & DevTools'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.browser),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.checklist_rtl_rounded),
                    title: const Text('Notes & To-Do Manager'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => context.push(AppRoutes.notes),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            Text('Usage Telemetry', style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _StatBox(
                          label: 'Requests',
                          value: '${usage['requests'] ?? 0}',
                        ),
                        _StatBox(
                          label: 'Prompt Tokens',
                          value: '${usage['promptTokens'] ?? 0}',
                        ),
                        _StatBox(
                          label: 'Output Tokens',
                          value: '${usage['completionTokens'] ?? 0}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () async {
                          await ref
                              .read(databaseServiceProvider)
                              .clearUsageMetrics();
                          await ref
                              .read(providersProvider.notifier)
                              .refreshUsage();
                        },
                        child: Text(
                          'Reset Telemetry',
                          style: TextStyle(color: scheme.error),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final pulse = context.pulseColors;
    return Column(
      children: [
        Text(
          value,
          style: pulse.monoStyle(
            context,
            color: pulse.emeraldSuccess,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
