import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../services/browser_helper.dart';
import '../services/cli_agents_service.dart';

class CliAgentsScreen extends ConsumerStatefulWidget {
  const CliAgentsScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<CliAgentsScreen> createState() => _CliAgentsScreenState();
}

class _CliAgentsScreenState extends ConsumerState<CliAgentsScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final TabController _tabCtrl;
  final _claudeCodeCtrl = TextEditingController();
  final _ocSearchCtrl = TextEditingController();
  final _ocKeyCtrl = TextEditingController();
  final _ocCallbackCtrl = TextEditingController();
  final _codexKeyCtrl = TextEditingController();
  final _agyCallbackCtrl = TextEditingController();

  String _ocSelectedProvider = 'anthropic';
  String _ocQuery = '';
  String? _statusNotice;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabCtrl = TabController(
      length: 4,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 3),
    );
    Future.microtask(() => ref.read(cliAgentsProvider.notifier).refreshAll());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabCtrl.dispose();
    _claudeCodeCtrl.dispose();
    _ocSearchCtrl.dispose();
    _ocKeyCtrl.dispose();
    _ocCallbackCtrl.dispose();
    _codexKeyCtrl.dispose();
    _agyCallbackCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      Future.microtask(() async {
        await ref.read(cliAgentsProvider.notifier).pollClaudeLogin();
        await ref.read(cliAgentsProvider.notifier).refreshAll();
      });
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _openAuthUrl(
    String url, {
    required CliAgentKind agent,
    String? claudeLoginId,
    String? openCodeProviderId,
  }) async {
    if (url.trim().isEmpty || !mounted) return;

    if (BrowserHelper.isGoogleSignInUrl(url)) {
      await ref.read(appUpdateServiceProvider).openExternalUrl(url);
      _showSnack(
        'Finish Google Sign-In in Chrome — returning to CodePulse auto-syncs your account.',
      );
      return;
    }

    final completed = await context.push<bool>(
      AppRoutes.browser,
      extra: BrowserRouteArgs(
        initialUrl: url,
        oauthAgent: agent,
        claudeLoginId: claudeLoginId,
        openCodeProviderId: openCodeProviderId,
      ),
    );
    if (!mounted) return;
    await ref.read(cliAgentsProvider.notifier).pollClaudeLogin();
    await ref.read(cliAgentsProvider.notifier).refreshAll();
    if (completed == true && mounted) {
      setState(() {
        _statusNotice = '${agent.title} connected and verified.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cliState = ref.watch(cliAgentsProvider);
    final envInstalled = ref.watch(
      linuxEnvProvider.select((e) => e.status.installed),
    );
    final engine = cliState.engineStatus;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('CLI Agents & OAuth Manager'),
        actions: [
          IconButton(
            tooltip: 'Refresh All CLI Statuses',
            onPressed: cliState.loading
                ? null
                : () => ref.read(cliAgentsProvider.notifier).refreshAll(),
            icon: cliState.loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.terminal_rounded), text: 'Claude Code'),
            Tab(icon: Icon(Icons.hub_outlined), text: 'OpenCode (200+)'),
            Tab(icon: Icon(Icons.bolt_rounded), text: 'Codex'),
            Tab(icon: Icon(Icons.rocket_launch_outlined), text: 'AGY Hub'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (!envInstalled)
            MaterialBanner(
              content: const Text(
                'Termux / Linux Bootstrap is not installed yet. CLI binaries (claude, opencode, codex, agy) need the Linux rootfs.',
              ),
              leading: const Icon(Icons.layers_outlined),
              actions: [
                TextButton(
                  onPressed: () => context.push(AppRoutes.bootstrapGate),
                  child: const Text('Setup Rootfs'),
                ),
              ],
            ),

          // Engine + Active Agent Switcher Header Card
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          engine.running
                              ? Icons.check_circle_rounded
                              : Icons.power_settings_new_rounded,
                          color: engine.running
                              ? pulse.emeraldSuccess
                              : scheme.onSurfaceVariant,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                engine.running
                                    ? 'Go Bridge Running (:${engine.port})'
                                    : 'Go IDE Bridge Stopped',
                                style: textTheme.titleSmall,
                              ),
                              Text(
                                'Active Chat Engine: ${cliState.activeAgent.title}',
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        FilledButton.tonal(
                          onPressed: () async {
                            await ref
                                .read(cliAgentsProvider.notifier)
                                .ensureBridgeReady(restart: engine.running);
                            await ref
                                .read(cliAgentsProvider.notifier)
                                .refreshAll();
                          },
                          child: Text(
                            engine.running ? 'Restart' : 'Start Bridge',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final kind in CliAgentKind.values)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(kind.title),
                                selected: cliState.activeAgent == kind,
                                onSelected: (_) => ref
                                    .read(cliAgentsProvider.notifier)
                                    .setActiveAgent(kind),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_statusNotice != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _statusNotice!,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),

          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _buildClaudeTab(context, cliState, scheme, textTheme, pulse),
                _buildOpenCodeTab(context, cliState, scheme, textTheme, pulse),
                _buildCodexTab(context, cliState, scheme, textTheme, pulse),
                _buildAgyTab(context, cliState, scheme, textTheme, pulse),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCliInstallHeader(
    BuildContext context, {
    required CliAgentKind kind,
    required CliAgentStatus status,
    required CliAgentsState cliState,
    required ColorScheme scheme,
    required TextTheme textTheme,
    required CodePulseColors pulse,
  }) {
    final enabled = cliState.enabledCliAgents.contains(kind);
    final job = status.job;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(kind.title, style: textTheme.titleMedium),
                      const SizedBox(height: 2),
                      Text(
                        status.installed
                            ? 'Installed (${status.version.isEmpty ? "ready" : status.version})'
                            : (status.disabled
                                  ? 'Disabled in Bridge flags'
                                  : 'Not installed in Termux yet'),
                        style: textTheme.bodySmall?.copyWith(
                          color: status.installed
                              ? pulse.emeraldSuccess
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: enabled,
                  onChanged: (v) async {
                    await ref
                        .read(cliAgentsProvider.notifier)
                        .toggleCliAgentEnabled(kind, v);
                    setState(() {
                      _statusNotice = 'Tap "Restart" above to apply updated supervisor flags.';
                    });
                  },
                ),
              ],
            ),
            if (status.binaryPath.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                status.binaryPath,
                style: pulse.monoStyle(context, color: scheme.onSurfaceVariant),
              ),
            ],
            if (status.loggedIn) ...[
              const SizedBox(height: 6),
              Chip(
                avatar: Icon(
                  Icons.verified_user_rounded,
                  size: 16,
                  color: pulse.emeraldSuccess,
                ),
                label: Text(
                  status.accountLabel.isEmpty
                      ? 'Authenticated'
                      : status.accountLabel,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: job.running
                      ? null
                      : () async {
                          final err = await ref
                              .read(cliAgentsProvider.notifier)
                              .installOrUpdateCli(
                                kind,
                                update: status.installed,
                              );
                          if (err != null && mounted) {
                            setState(() => _statusNotice = err);
                            _showSnack(err);
                          }
                        },
                  icon: job.running
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          status.installed
                              ? Icons.system_update_alt_rounded
                              : Icons.download_rounded,
                        ),
                  label: Text(
                    job.running
                        ? '${job.kind.isEmpty ? "Installing" : job.kind}…'
                        : (status.installed
                              ? 'Update CLI'
                              : 'Install CLI in Termux'),
                  ),
                ),
                if (cliState.activeAgent != kind)
                  OutlinedButton(
                    onPressed: () => ref
                        .read(cliAgentsProvider.notifier)
                        .setActiveAgent(kind),
                    child: const Text('Use in Chat'),
                  ),
              ],
            ),
            if (job.running || job.log.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                height: 120,
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: pulse.obsidianCanvas,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SingleChildScrollView(
                  reverse: true,
                  child: SelectableText(
                    job.log.isEmpty ? 'Waiting for installer log…' : job.log,
                    style: pulse.monoStyle(
                      context,
                      color: pulse.emeraldSuccess,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildClaudeTab(
    BuildContext context,
    CliAgentsState cliState,
    ColorScheme scheme,
    TextTheme textTheme,
    CodePulseColors pulse,
  ) {
    final status = cliState.statusFor(CliAgentKind.claude);
    final login = cliState.claudeLogin;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCliInstallHeader(
            context,
            kind: CliAgentKind.claude,
            status: status,
            cliState: cliState,
            scheme: scheme,
            textTheme: textTheme,
            pulse: pulse,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Claude Account & OAuth Login',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sign in with your Claude Pro/Max subscription or Anthropic Console API key.',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final sess = await ref
                              .read(cliAgentsProvider.notifier)
                              .startClaudeLogin(method: 'claudeai');
                          if (sess != null && sess.automaticUrl.isNotEmpty) {
                            await _openAuthUrl(
                              sess.automaticUrl,
                              agent: CliAgentKind.claude,
                              claudeLoginId: sess.loginId,
                            );
                          } else {
                            _showSnack(
                              'Ensure Claude Code CLI is installed in Termux first.',
                            );
                          }
                        },
                        icon: const Icon(Icons.login_rounded),
                        label: const Text('Login with Claude.ai'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final sess = await ref
                              .read(cliAgentsProvider.notifier)
                              .startClaudeLogin(method: 'console');
                          if (sess != null && sess.automaticUrl.isNotEmpty) {
                            await _openAuthUrl(
                              sess.automaticUrl,
                              agent: CliAgentKind.claude,
                              claudeLoginId: sess.loginId,
                            );
                          }
                        },
                        icon: const Icon(Icons.key_outlined),
                        label: const Text('Console API Login'),
                      ),
                      if (status.loggedIn)
                        TextButton.icon(
                          onPressed: () => ref
                              .read(cliAgentsProvider.notifier)
                              .logoutClaude(),
                          icon: Icon(Icons.logout_rounded, color: scheme.error),
                          label: Text(
                            'Logout',
                            style: TextStyle(color: scheme.error),
                          ),
                        ),
                    ],
                  ),
                  if (login != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'OAuth State: ${login.state}',
                            style: textTheme.labelLarge,
                          ),
                          if (login.error != null)
                            Text(
                              login.error!,
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.error,
                              ),
                            ),
                          if (login.manualUrl.isNotEmpty)
                            TextButton(
                              onPressed: () => _openAuthUrl(
                                login.manualUrl,
                                agent: CliAgentKind.claude,
                                claudeLoginId: login.loginId,
                              ),
                              child: const Text('Re-open Auth Page in Browser'),
                            ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _claudeCodeCtrl,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    labelText: 'Paste Authorization Code',
                                    hintText: 'code#state',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: () async {
                                  if (_claudeCodeCtrl.text.trim().isEmpty) {
                                    return;
                                  }
                                  final res = await ref
                                      .read(cliAgentsProvider.notifier)
                                      .submitClaudeCode(_claudeCodeCtrl.text);
                                  _claudeCodeCtrl.clear();
                                  _showSnack(
                                    res?.state == 'success'
                                        ? 'Claude authenticated!'
                                        : 'Submitted auth code (${res?.state ?? "pending"}).',
                                  );
                                },
                                child: const Text('Submit'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOpenCodeTab(
    BuildContext context,
    CliAgentsState cliState,
    ColorScheme scheme,
    TextTheme textTheme,
    CodePulseColors pulse,
  ) {
    final status = cliState.statusFor(CliAgentKind.opencode);
    final filtered = cliState.openCodeProviders.where((p) {
      if (_ocQuery.isEmpty) return true;
      final q = _ocQuery.toLowerCase();
      return p.name.toLowerCase().contains(q) || p.id.toLowerCase().contains(q);
    }).toList();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCliInstallHeader(
            context,
            kind: CliAgentKind.opencode,
            status: status,
            cliState: cliState,
            scheme: scheme,
            textTheme: textTheme,
            pulse: pulse,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'OpenCode Daemon & 200+ Providers',
                              style: textTheme.titleMedium,
                            ),
                            Text(
                              status.running
                                  ? 'opencode serve running · ${cliState.openCodeProviders.length} providers discovered'
                                  : 'Start OpenCode server to load OAuth & provider catalog',
                              style: textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonal(
                        onPressed: () async {
                          final eng = await ref
                              .read(cliAgentsProvider.notifier)
                              .ensureBridgeReady();
                          final res = await ref
                              .read(cliAgentsServiceProvider)
                              .startOpenCode(eng.baseUrl, eng.headerName);
                          _showSnack(
                            res.ok
                                ? 'OpenCode server started!'
                                : (res.error ?? 'Failed to start OpenCode'),
                          );
                          await ref
                              .read(cliAgentsProvider.notifier)
                              .refreshAll();
                        },
                        child: Text(
                          status.running ? 'Running' : 'Start Daemon',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _ocKeyCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'API Key for "$_ocSelectedProvider"',
                      hintText: 'Paste API key or connect via OAuth below',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonal(
                        onPressed: () async {
                          if (_ocKeyCtrl.text.trim().isEmpty) return;
                          final eng = await ref
                              .read(cliAgentsProvider.notifier)
                              .ensureBridgeReady();
                          final ok = await ref
                              .read(cliAgentsServiceProvider)
                              .saveOpenCodeApiKey(
                                eng.baseUrl,
                                eng.headerName,
                                providerId: _ocSelectedProvider,
                                apiKey: _ocKeyCtrl.text,
                              );
                          _ocKeyCtrl.clear();
                          _showSnack(
                            ok
                                ? 'Saved API key for $_ocSelectedProvider'
                                : 'Could not save key (is OpenCode running?)',
                          );
                          await ref
                              .read(cliAgentsProvider.notifier)
                              .refreshAll();
                        },
                        child: const Text('Save API Key'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final eng = await ref
                              .read(cliAgentsProvider.notifier)
                              .ensureBridgeReady(
                                requiredAgent: CliAgentKind.opencode,
                              );
                          final svc = ref.read(cliAgentsServiceProvider);
                          await svc.startOpenCode(eng.baseUrl, eng.headerName);
                          final res = await svc.startOpenCodeOAuth(
                            eng.baseUrl,
                            eng.headerName,
                            providerId: _ocSelectedProvider,
                          );
                          if (res.url != null && res.url!.isNotEmpty) {
                            await _openAuthUrl(
                              res.url!,
                              agent: CliAgentKind.opencode,
                              openCodeProviderId: _ocSelectedProvider,
                            );
                          } else {
                            _showSnack(
                              res.error ??
                                  res.instructions ??
                                  'OAuth method unavailable for $_ocSelectedProvider',
                            );
                          }
                        },
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: const Text('OAuth Sign-In'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ocCallbackCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'OAuth Callback URL (127.0.0.1)',
                            hintText: 'http://localhost:...',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          if (_ocCallbackCtrl.text.trim().isEmpty) return;
                          final eng = cliState.engineStatus;
                          final res = await ref
                              .read(cliAgentsServiceProvider)
                              .forwardOpenCodeCallback(
                                eng.baseUrl,
                                eng.headerName,
                                _ocCallbackCtrl.text,
                              );
                          _ocCallbackCtrl.clear();
                          _showSnack(
                            res.ok
                                ? 'OpenCode OAuth completed!'
                                : (res.error ?? 'Callback failed'),
                          );
                          await ref
                              .read(cliAgentsProvider.notifier)
                              .refreshAll();
                        },
                        child: const Text('Forward'),
                      ),
                    ],
                  ),
                  if (cliState.openCodeProviders.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _ocSearchCtrl,
                      onChanged: (v) => setState(() => _ocQuery = v.trim()),
                      decoration: const InputDecoration(
                        isDense: true,
                        prefixIcon: Icon(Icons.search_rounded),
                        hintText: 'Filter OpenCode providers…',
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 220,
                      child: ListView.builder(
                        itemCount: filtered.length,
                        itemBuilder: (ctx, i) {
                          final p = filtered[i];
                          return ListTile(
                            dense: true,
                            selected: p.id == _ocSelectedProvider,
                            leading: Icon(
                              p.connected
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              size: 18,
                              color: p.connected
                                  ? pulse.emeraldSuccess
                                  : scheme.onSurfaceVariant,
                            ),
                            title: Text(p.name),
                            subtitle: Text('${p.id} · ${p.modelsCount} models'),
                            onTap: () =>
                                setState(() => _ocSelectedProvider = p.id),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCodexTab(
    BuildContext context,
    CliAgentsState cliState,
    ColorScheme scheme,
    TextTheme textTheme,
    CodePulseColors pulse,
  ) {
    final status = cliState.statusFor(CliAgentKind.codex);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCliInstallHeader(
            context,
            kind: CliAgentKind.codex,
            status: status,
            cliState: cliState,
            scheme: scheme,
            textTheme: textTheme,
            pulse: pulse,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Codex Server & Auth', style: textTheme.titleMedium),
                      FilledButton.tonal(
                        onPressed: () async {
                          final eng = await ref
                              .read(cliAgentsProvider.notifier)
                              .ensureBridgeReady();
                          final res = await ref
                              .read(cliAgentsServiceProvider)
                              .startCodex(eng.baseUrl, eng.headerName);
                          _showSnack(
                            res.ok
                                ? 'Codex app-server started!'
                                : (res.error ?? 'Failed to start Codex'),
                          );
                          await ref
                              .read(cliAgentsProvider.notifier)
                              .refreshAll();
                        },
                        child: Text(status.running ? 'Running' : 'Start Codex'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final eng = await ref
                          .read(cliAgentsProvider.notifier)
                          .ensureBridgeReady(requiredAgent: CliAgentKind.codex);
                      final svc = ref.read(cliAgentsServiceProvider);
                      await svc.startCodex(eng.baseUrl, eng.headerName);
                      final rpc = await svc.codexRpc(
                        eng.baseUrl,
                        eng.headerName,
                        'account/login/start',
                        const {'type': 'chatgpt'},
                      );
                      final res = rpc['result'] is Map
                          ? Map<String, Object?>.from(rpc['result'] as Map)
                          : const <String, Object?>{};
                      final authUrl = res['authUrl'] as String?;
                      if (authUrl != null && authUrl.isNotEmpty) {
                        await _openAuthUrl(authUrl, agent: CliAgentKind.codex);
                      } else {
                        _showSnack(
                          rpc['error']?.toString() ??
                              'Could not start ChatGPT OAuth for Codex',
                        );
                      }
                    },
                    icon: const Icon(Icons.login_rounded),
                    label: const Text('Login with ChatGPT OAuth'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codexKeyCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'OpenAI API Key for Codex',
                            hintText: 'sk-...',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          if (_codexKeyCtrl.text.trim().isEmpty) return;
                          final eng = await ref
                              .read(cliAgentsProvider.notifier)
                              .ensureBridgeReady();
                          final svc = ref.read(cliAgentsServiceProvider);
                          await svc.startCodex(eng.baseUrl, eng.headerName);
                          final rpc = await svc.codexRpc(
                            eng.baseUrl,
                            eng.headerName,
                            'account/login/start',
                            {
                              'type': 'apiKey',
                              'apiKey': _codexKeyCtrl.text.trim(),
                            },
                          );
                          _codexKeyCtrl.clear();
                          _showSnack(
                            rpc['error'] == null
                                ? 'Codex API key saved!'
                                : rpc['error'].toString(),
                          );
                          await ref
                              .read(cliAgentsProvider.notifier)
                              .refreshAll();
                        },
                        child: const Text('Save Key'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAgyTab(
    BuildContext context,
    CliAgentsState cliState,
    ColorScheme scheme,
    TextTheme textTheme,
    CodePulseColors pulse,
  ) {
    final status = cliState.statusFor(CliAgentKind.agy);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildCliInstallHeader(
            context,
            kind: CliAgentKind.agy,
            status: status,
            cliState: cliState,
            scheme: scheme,
            textTheme: textTheme,
            pulse: pulse,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'AGY Hub OAuth & Accounts',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final eng = await ref
                          .read(cliAgentsProvider.notifier)
                          .ensureBridgeReady(requiredAgent: CliAgentKind.agy);
                      final res = await ref
                          .read(cliAgentsServiceProvider)
                          .startAgyLogin(eng.baseUrl, eng.headerName);
                      if (res.authUrl != null && res.authUrl!.isNotEmpty) {
                        await _openAuthUrl(
                          res.authUrl!,
                          agent: CliAgentKind.agy,
                        );
                      } else {
                        _showSnack(res.error ?? 'Unable to start AGY login');
                      }
                    },
                    icon: const Icon(Icons.login_rounded),
                    label: const Text('Start Google / AGY OAuth Login'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _agyCallbackCtrl,
                          decoration: const InputDecoration(
                            isDense: true,
                            labelText: 'Callback URL (http://localhost...)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          if (_agyCallbackCtrl.text.trim().isEmpty) return;
                          final eng = cliState.engineStatus;
                          final res = await ref
                              .read(cliAgentsServiceProvider)
                              .forwardAgyCallback(
                                eng.baseUrl,
                                eng.headerName,
                                _agyCallbackCtrl.text,
                              );
                          _agyCallbackCtrl.clear();
                          _showSnack(
                            res.ok
                                ? 'AGY account connected!'
                                : (res.error ?? 'Callback error'),
                          );
                          await ref
                              .read(cliAgentsProvider.notifier)
                              .refreshAll();
                        },
                        child: const Text('Forward'),
                      ),
                    ],
                  ),
                  if (cliState.agyAccounts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text('Saved Accounts', style: textTheme.labelLarge),
                    for (final acct in cliState.agyAccounts)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          acct.active
                              ? Icons.check_circle_rounded
                              : Icons.account_circle_outlined,
                          color: acct.active
                              ? pulse.emeraldSuccess
                              : scheme.onSurfaceVariant,
                        ),
                        title: Text(acct.email),
                        subtitle: Text(acct.authMethod),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
