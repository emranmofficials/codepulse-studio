import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../models/provider_models.dart';
import '../providers/app_providers.dart';
import '../services/cli_agents_service.dart';
import '../services/linux_env_service.dart';
import '../widgets/bootstrap_install_dialog.dart';
import '../widgets/codepulse_logo.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _totalSteps = 3;
  static const List<String> _featuredProviderIds = [
    'google_gemini',
    'anthropic',
    'openai',
    'openrouter',
    'groq',
    'deepseek',
  ];

  int _step = 0;
  String _selectedProviderId = 'google_gemini';
  final _apiKeyCtrl = TextEditingController();
  bool _savingKey = false;
  String? _keyFeedback;

  // Null means "Skip Linux bootstrap download for now".
  BootstrapSourceType? _selectedBootstrap = BootstrapSourceType.fullGithub;

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _finishOnboarding() async {
    await ref.read(appSettingsProvider.notifier).setOnboardingCompleted(true);
    if (!mounted) return;
    if (GoRouter.of(context).canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.agent);
    }
  }

  Future<void> _saveProviderKey(AiProviderConfig config) async {
    final key = _apiKeyCtrl.text.trim();
    if (key.isEmpty && config.authType != AuthType.none) {
      setState(
        () => _keyFeedback =
            'Paste your API key or tap Continue to set up later.',
      );
      return;
    }
    setState(() {
      _savingKey = true;
      _keyFeedback = null;
    });
    try {
      await ref
          .read(providersProvider.notifier)
          .saveAndTestProvider(config: config, apiKey: key);
      await ref.read(providersProvider.notifier).setActiveProvider(config.id);
      _apiKeyCtrl.clear();
      if (mounted) {
        setState(() {
          _keyFeedback = 'Saved & activated ${config.name}.';
        });
      }
    } finally {
      if (mounted) setState(() => _savingKey = false);
    }
  }

  Future<void> _handlePrimaryAction(LinuxEnvStatus envStatus) async {
    if (_step < _totalSteps - 1) {
      setState(() => _step++);
      return;
    }

    // Final step: Linux / Termux Bootstrap
    if (envStatus.installed ||
        envStatus.phase.isActive ||
        _selectedBootstrap == null) {
      await _finishOnboarding();
      return;
    }

    final confirmed = await showBootstrapInstallConfirmDialog(
      context,
      source: _selectedBootstrap!,
      hardware: ref.read(linuxEnvProvider).status.hardware,
    );
    if (!confirmed || !mounted) return;

    final started = await ref
        .read(linuxEnvProvider.notifier)
        .startInstall(sourceType: _selectedBootstrap!);
    if (!started && mounted) {
      await _finishOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    final darkThemeId = ref.watch(
      appSettingsProvider.select((s) => s.darkThemeId),
    );
    final themeMode = ref.watch(appSettingsProvider.select((s) => s.themeMode));
    final providers = ref.watch(providersProvider.select((p) => p.providers));
    final activeProviderId = ref.watch(
      providersProvider.select((p) => p.activeProviderId),
    );
    final envStatus = ref.watch(linuxEnvProvider.select((e) => e.status));

    final featuredProviders = [
      for (final id in _featuredProviderIds)
        ...providers.where((p) => p.id == id),
    ];
    final selectedProvider = featuredProviders.firstWhere(
      (p) => p.id == _selectedProviderId,
      orElse: () => providers.firstWhere(
        (p) => p.id == activeProviderId,
        orElse: () => AiProviderConfig(
          id: 'google_gemini',
          name: 'Google AI Studio (Gemini)',
          baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
          apiFormat: ApiFormat.gemini,
          authType: AuthType.queryKey,
          category: ProviderCategory.featured,
          defaultModels: const ['gemini-2.5-flash'],
        ),
      ),
    );

    final (
      IconData stepIcon,
      String title,
      String subtitle,
      String primaryLabel,
      String? footnote,
    ) = switch (_step) {
      0 => (
        Icons.auto_awesome_rounded,
        'Welcome to CodePulse',
        'Mobile-first AI coding IDE with 108+ AI providers, local Go engine, Browser DevTools & Termux support.',
        'Continue',
        'You can change themes, providers & environment anytime in Settings.',
      ),
      1 => (
        Icons.smart_toy_outlined,
        'Choose Your Coding Agent',
        'CLI-first setup: pick your primary agent (Claude Code, OpenCode, Codex, AGY Hub, or built-in Direct API Engine).',
        'Continue to Environment',
        'Switch agents or install & sign in anytime from CLI Agents Manager.',
      ),
      _ => (
        Icons.layers_outlined,
        'Termux / Linux Bootstrap',
        'Optional Linux rootfs setup inside app storage for native bash, git, apt & CLI agents.',
        envStatus.phase.isActive
            ? 'Enter CodePulse While Installing'
            : (envStatus.installed || _selectedBootstrap == null
                  ? 'Finish & Open CodePulse'
                  : 'Download & Install'),
        envStatus.installed
            ? 'Bootstrap verified & ready (${envStatus.diskUsageFormatted}).'
            : 'Skip now if you only need core IDE, Browser & Mini-Apps.',
      ),
    };

    return PopScope(
      canPop: _step == 0 && GoRouter.of(context).canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_step > 0) {
          setState(() => _step--);
        }
      },
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.38, 1.0],
              colors: [
                scheme.primary.withAlpha(24),
                scheme.surface,
                scheme.surface,
              ],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                // Top segmented progress bar (AntiGem OnboardingStep style)
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              for (var i = 0; i < _totalSteps; i++) ...[
                                Expanded(
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 220),
                                    height: 4,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(2),
                                      color: i <= _step
                                          ? scheme.primary
                                          : scheme.outlineVariant,
                                    ),
                                  ),
                                ),
                                if (i < _totalSteps - 1)
                                  const SizedBox(width: 6),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  if (_step > 0)
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'Previous step',
                                      onPressed: () => setState(() => _step--),
                                      icon: const Icon(
                                        Icons.arrow_back_rounded,
                                        size: 18,
                                      ),
                                    ),
                                  Text(
                                    'STEP ${_step + 1} OF $_totalSteps',
                                    style: textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      letterSpacing: 1.0,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              TextButton(
                                onPressed: _finishOnboarding,
                                child: const Text('Skip Setup'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Scrollable middle section
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Column(
                          children: [
                            const SizedBox(height: 10),
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [
                                    scheme.primary.withAlpha(72),
                                    scheme.primary.withAlpha(14),
                                  ],
                                ),
                              ),
                              alignment: Alignment.center,
                              child: _step == 0
                                  ? const CodePulseLogo(size: 42)
                                  : Icon(
                                      stepIcon,
                                      size: 32,
                                      color: scheme.primary,
                                    ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              title,
                              textAlign: TextAlign.center,
                              style: textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              subtitle,
                              textAlign: TextAlign.center,
                              style: textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 22),

                            if (_step == 0)
                              _buildWelcomeContent(
                                context,
                                scheme: scheme,
                                textTheme: textTheme,
                                darkThemeId: darkThemeId,
                                themeMode: themeMode,
                              )
                            else if (_step == 1)
                              _buildProviderContent(
                                context,
                                scheme: scheme,
                                textTheme: textTheme,
                                pulse: pulse,
                                featuredProviders: featuredProviders,
                                selectedProvider: selectedProvider,
                              )
                            else
                              _buildBootstrapContent(
                                context,
                                scheme: scheme,
                                textTheme: textTheme,
                                pulse: pulse,
                                status: envStatus,
                              ),

                            const SizedBox(height: 20),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                // Fixed bottom action bar
                const Divider(height: 1),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 52,
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                              ),
                              onPressed: () => _handlePrimaryAction(envStatus),
                              child: Text(primaryLabel),
                            ),
                          ),
                          if (footnote != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              footnote,
                              textAlign: TextAlign.center,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWelcomeContent(
    BuildContext context, {
    required ColorScheme scheme,
    required TextTheme textTheme,
    required String darkThemeId,
    required ThemeMode themeMode,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _FeatureHighlightCard(
          icon: Icons.smart_toy_outlined,
          title: 'Autonomous AI Coding & Skills',
          detail: 'Surgical edits, unified diffs, checkpoints, MCP servers & SKILL.md workflows.',
        ),
        const SizedBox(height: 10),
        const _FeatureHighlightCard(
          icon: Icons.developer_board_rounded,
          title: 'Bundled Go IDE Server & Browser DevTools',
          detail: 'Local arm64 bridge, multi-tab browser with Eruda console, and Mini-Apps Studio.',
        ),
        const SizedBox(height: 10),
        const _FeatureHighlightCard(
          icon: Icons.terminal_rounded,
          title: 'Termux / Linux Rootfs Support',
          detail: 'Optional SHA-256 verified rootfs or minimal bootstrap right inside app storage.',
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Choose Theme Style', style: textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  'Graphite stays default — or try Terracotta Night / Warm Cream.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Graphite (Default)'),
                      selected:
                          themeMode != ThemeMode.light &&
                          darkThemeId == 'graphite',
                      onSelected: (_) async {
                        final n = ref.read(appSettingsProvider.notifier);
                        await n.setThemeMode(ThemeMode.dark);
                        await n.setThemePreset('graphite', isDark: true);
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Terracotta Night'),
                      selected:
                          themeMode != ThemeMode.light &&
                          (darkThemeId == 'terracotta_night' ||
                              darkThemeId == 'antigem_terracotta'),
                      onSelected: (_) async {
                        final n = ref.read(appSettingsProvider.notifier);
                        await n.setThemeMode(ThemeMode.dark);
                        await n.setThemePreset(
                          'terracotta_night',
                          isDark: true,
                        );
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Warm Cream (Light)'),
                      selected: themeMode == ThemeMode.light,
                      onSelected: (_) async {
                        final n = ref.read(appSettingsProvider.notifier);
                        await n.setThemePreset('warm_cream', isDark: false);
                        await n.setThemeMode(ThemeMode.light);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProviderContent(
    BuildContext context, {
    required ColorScheme scheme,
    required TextTheme textTheme,
    required CodePulseColors pulse,
    required List<AiProviderConfig> featuredProviders,
    required AiProviderConfig selectedProvider,
  }) {
    final cliState = ref.watch(cliAgentsProvider);
    final activeAgent = cliState.activeAgent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Primary Agent Engine (CLI-First)',
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                for (final kind in CliAgentKind.values)
                  Builder(
                    builder: (context) {
                      final st = cliState.statusFor(kind);
                      final badgeText = !kind.isCliBacked
                          ? kind.badge
                          : (st.loggedIn
                                ? 'Ready'
                                : (st.installed ? 'Sign In' : kind.badge));
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          onTap: () => ref
                              .read(cliAgentsProvider.notifier)
                              .setActiveAgent(kind),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: activeAgent == kind
                                    ? scheme.primary
                                    : scheme.outlineVariant,
                                width: activeAgent == kind ? 1.5 : 1.0,
                              ),
                              color: activeAgent == kind
                                  ? scheme.primaryContainer.withAlpha(45)
                                  : null,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  activeAgent == kind
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: activeAgent == kind
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              kind.title,
                                              style: textTheme.titleSmall,
                                            ),
                                          ),
                                          Chip(
                                            label: Text(badgeText),
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                        ],
                                      ),
                                      Text(
                                        kind.subtitle,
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
                    },
                  ),
                if (activeAgent.isCliBacked) ...[
                  const SizedBox(height: 4),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await _finishOnboarding();
                      if (mounted) {
                        appRouter.push(
                          AppRoutes.cliAgents,
                          extra: activeAgent.index.clamp(0, 3),
                        );
                      }
                    },
                    icon: const Icon(Icons.login_rounded, size: 18),
                    label: Text('Install & Sign In (${activeAgent.title})'),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (activeAgent == CliAgentKind.api)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Quick-Start API Providers',
                    style: textTheme.titleSmall,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in featuredProviders)
                        ChoiceChip(
                          avatar: p.hasKey
                              ? Icon(
                                  Icons.verified_rounded,
                                  size: 16,
                                  color: pulse.emeraldSuccess,
                                )
                              : null,
                          label: Text(p.name),
                          selected: p.id == selectedProvider.id,
                          onSelected: (_) {
                            setState(() {
                              _selectedProviderId = p.id;
                              _keyFeedback = null;
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    selectedProvider.hasKey
                        ? '${selectedProvider.name} already has a saved key.'
                        : 'Enter API Key for ${selectedProvider.name}',
                    style: textTheme.bodySmall?.copyWith(
                      color: selectedProvider.hasKey
                          ? pulse.emeraldSuccess
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _apiKeyCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: '${selectedProvider.name} API Key',
                      hintText: 'sk-... / AIza...',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _savingKey
                            ? null
                            : () => _saveProviderKey(selectedProvider),
                        icon: _savingKey
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.key_rounded, size: 18),
                        label: const Text('Save Key'),
                      ),
                      const SizedBox(width: 8),
                      if (selectedProvider.portalUrl.isNotEmpty)
                        TextButton.icon(
                          onPressed: () => ref
                              .read(appUpdateServiceProvider)
                              .openExternalUrl(selectedProvider.portalUrl),
                          icon: const Icon(Icons.open_in_new_rounded, size: 16),
                          label: const Text('Get Key'),
                        ),
                    ],
                  ),
                  if (_keyFeedback != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _keyFeedback!,
                      style: textTheme.bodySmall?.copyWith(
                        color: pulse.emeraldSuccess,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBootstrapContent(
    BuildContext context, {
    required ColorScheme scheme,
    required TextTheme textTheme,
    required CodePulseColors pulse,
    required LinuxEnvStatus status,
  }) {
    final hw = status.hardware;
    final options =
        <({BootstrapSourceType? type, String title, String desc, String tag})>[
          (
            type: BootstrapSourceType.fullGithub,
            title: 'Full Linux / Termux Rootfs (GitHub)',
            desc:
                'Verified Full Linux rootfs-v2 (~350–400 MB) · SHA-256 pinned.',
            tag: 'Recommended',
          ),
          if (hw.huggingFaceAvailable)
            (
              type: BootstrapSourceType.fullHuggingFace,
              title: 'Full Rootfs (Hugging Face Mirror)',
              desc: 'Identical verified ARM64 rootfs-v2 mirror.',
              tag: 'Mirror',
            ),
          (
            type: BootstrapSourceType.baseMinimum,
            title: 'Termux Base Minimum',
            desc:
                'Clean official termux-packages bootstrap-${hw.arch}.zip (~35 MB).',
            tag: 'Lightweight',
          ),
          (
            type: null,
            title: 'Skip Linux Setup for Now',
            desc: 'Start immediately with CodePulse IDE, Go Engine, Browser & Skills.',
            tag: 'Zero Download',
          ),
        ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _CompactHwStat(label: 'CPU', value: hw.arch),
                _CompactHwStat(
                  label: 'Free Space',
                  value: hw.freeSpaceFormatted,
                ),
                _CompactHwStat(
                  label: 'VA Space',
                  value: hw.vaBits != null ? '${hw.vaBits}-bit' : 'N/A',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (status.phase.isActive)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${status.phase.label}: ${status.currentItem}',
                    style: textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: status.progressFraction > 0
                        ? status.progressFraction
                        : null,
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        status.totalBytes > 0
                            ? '${LinuxEnvService.formatBytes(status.bytesDownloaded)} / ${LinuxEnvService.formatBytes(status.totalBytes)}'
                            : status.speedText,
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
                  TextButton.icon(
                    onPressed: () =>
                        ref.read(linuxEnvProvider.notifier).cancelInstall(),
                    icon: Icon(Icons.stop_circle_outlined, color: scheme.error),
                    label: Text(
                      'Cancel',
                      style: TextStyle(color: scheme.error),
                    ),
                  ),
                ],
              ),
            ),
          )
        else if (status.installed)
          Card(
            child: ListTile(
              leading: Icon(
                Icons.verified_rounded,
                color: pulse.emeraldSuccess,
              ),
              title: const Text('Termux / Linux Environment Ready'),
              subtitle: Text(
                'Shell: ${status.installedShell ?? "sh"} · ${status.diskUsageFormatted}',
              ),
              trailing: TextButton(
                onPressed: () => context.push(AppRoutes.linuxEnv),
                child: const Text('Manage'),
              ),
            ),
          )
        else ...[
          for (final opt in options)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: InkWell(
                onTap: () => setState(() => _selectedBootstrap = opt.type),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _selectedBootstrap == opt.type
                          ? scheme.primary
                          : scheme.outlineVariant,
                      width: _selectedBootstrap == opt.type ? 1.5 : 1.0,
                    ),
                    color: _selectedBootstrap == opt.type
                        ? scheme.primaryContainer.withAlpha(45)
                        : scheme.surfaceContainerLow,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _selectedBootstrap == opt.type
                            ? Icons.radio_button_checked_rounded
                            : Icons.radio_button_off_rounded,
                        color: _selectedBootstrap == opt.type
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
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
                                    opt.title,
                                    style: textTheme.titleSmall,
                                  ),
                                ),
                                Chip(
                                  label: Text(opt.tag),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              opt.desc,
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
          if (status.phase == EnvInstallerPhase.error &&
              status.errorMessage != null)
            Container(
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
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () async {
                await _finishOnboarding();
                if (mounted) {
                  appRouter.push(AppRoutes.linuxEnv);
                }
              },
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('Advanced URL / Local ZIP Import'),
            ),
          ),
        ],
      ],
    );
  }
}

class _FeatureHighlightCard extends StatelessWidget {
  const _FeatureHighlightCard({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: scheme.primaryContainer,
          foregroundColor: scheme.onPrimaryContainer,
          child: Icon(icon, size: 20),
        ),
        title: Text(title, style: textTheme.titleSmall),
        subtitle: Text(
          detail,
          style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _CompactHwStat extends StatelessWidget {
  const _CompactHwStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
