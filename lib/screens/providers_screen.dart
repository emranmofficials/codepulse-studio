import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../core/theme/app_theme.dart';
import '../models/provider_models.dart';
import '../providers/app_providers.dart';
import '../widgets/app_shell.dart';

class ProvidersScreen extends ConsumerStatefulWidget {
  const ProvidersScreen({super.key});

  @override
  ConsumerState<ProvidersScreen> createState() => _ProvidersScreenState();
}

class _ProvidersScreenState extends ConsumerState<ProvidersScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _searchCtrl = TextEditingController();
  ProviderCategory? _categoryFilter;
  String _query = '';
  static const _uuid = Uuid();

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final providers = ref.watch(providersProvider.select((s) => s.providers));
    final activeId =
        ref.watch(providersProvider.select((s) => s.activeProviderId));
    final mcpServers =
        ref.watch(providersProvider.select((s) => s.mcpServers));
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;

    final filtered = providers.where((p) {
      if (_categoryFilter != null && p.category != _categoryFilter) {
        return false;
      }
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return p.name.toLowerCase().contains(q) ||
          p.baseUrl.toLowerCase().contains(q) ||
          p.id.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        leading: MediaQuery.sizeOf(context).width >= 840
            ? null
            : IconButton(
                tooltip: 'Open Drawer',
                onPressed: () => appShellScaffoldKey.currentState?.openDrawer(),
                icon: const Icon(Icons.menu_rounded),
              ),
        title: Text('Providers (${providers.length}) & MCP'),
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: [
            Tab(text: 'AI Providers (${providers.length})'),
            Tab(text: 'MCP Servers (${mcpServers.length})'),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () => _openProviderEditor(
              context,
              AiProviderConfig(
                id: 'custom_${_uuid.v4().substring(0, 8)}',
                name: 'Custom Provider',
                baseUrl: 'https://',
                apiFormat: ApiFormat.openAiChat,
                authType: AuthType.bearer,
                category: ProviderCategory.custom,
                isCustom: true,
              ),
              isNewCustom: true,
            ),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Custom'),
          ),
        ],
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          // Tab 1: 105+ AI Providers
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Search ${providers.length} providers (e.g. NVIDIA, Gemini, Ollama)…',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.close),
                          )
                        : null,
                  ),
                ),
              ),
              SizedBox(
                height: 44,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('All'),
                        selected: _categoryFilter == null,
                        onSelected: (_) => setState(() => _categoryFilter = null),
                      ),
                      const SizedBox(width: 6),
                      for (final cat in ProviderCategory.values) ...[
                        FilterChip(
                          label: Text(cat.label),
                          selected: _categoryFilter == cat,
                          onSelected: (_) =>
                              setState(() => _categoryFilter = cat),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final p = filtered[index];
                    final isActive = p.id == activeId;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: isActive ? scheme.primary : scheme.outlineVariant,
                          width: isActive ? 1.5 : 1,
                        ),
                      ),
                      child: ListTile(
                        leading: Icon(
                          isActive
                              ? Icons.check_circle_rounded
                              : Icons.cloud_outlined,
                          color: isActive
                              ? pulse.emeraldSuccess
                              : (p.hasKey
                                  ? pulse.cyanTelemetry
                                  : scheme.onSurfaceVariant),
                        ),
                        title: Row(
                          children: [
                            Expanded(child: Text(p.name)),
                            if (p.hasKey)
                              Icon(
                                Icons.vpn_key_rounded,
                                size: 15,
                                color: pulse.emeraldSuccess,
                              ),
                          ],
                        ),
                        subtitle: Text(
                          '${p.apiFormat.label} · ${p.selectedModel.isNotEmpty ? p.selectedModel : p.baseUrl}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: pulse.monoStyle(
                            context,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        onTap: () => _openProviderEditor(context, p),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),

          // Tab 2: MCP Servers
          Scaffold(
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => _openMcpEditor(context),
              icon: const Icon(Icons.add_link_rounded),
              label: const Text('Add MCP Server'),
            ),
            body: mcpServers.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No MCP servers configured. Tap "Add MCP Server" to connect Streamable HTTP SSE or Legacy SSE tool servers.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                    itemCount: mcpServers.length,
                    itemBuilder: (ctx, i) {
                      final server = mcpServers[i];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          server.name,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium,
                                        ),
                                        Text(
                                          '${server.transport.label} · ${server.endpointUrl}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: pulse.monoStyle(
                                            context,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Switch(
                                    value: server.enabled,
                                    onChanged: (v) => ref
                                        .read(providersProvider.notifier)
                                        .saveMcpServer(
                                          server.copyWith(enabled: v),
                                          null,
                                        ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Text(
                                    '${server.tools.length} tool(s) discovered',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                  const Spacer(),
                                  TextButton(
                                    onPressed: () async {
                                      try {
                                        final tools = await ref
                                            .read(providersProvider.notifier)
                                            .discoverMcpTools(server);
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                'Discovered ${tools.length} MCP tools',
                                              ),
                                            ),
                                          );
                                        }
                                      } catch (e) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text('MCP error: $e'),
                                            ),
                                          );
                                        }
                                      }
                                    },
                                    child: const Text('Discover Tools'),
                                  ),
                                  IconButton(
                                    onPressed: () => ref
                                        .read(providersProvider.notifier)
                                        .deleteMcpServer(server.id),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _openProviderEditor(
    BuildContext context,
    AiProviderConfig initial, {
    bool isNewCustom = false,
  }) async {
    final nameCtrl = TextEditingController(text: initial.name);
    final urlCtrl = TextEditingController(text: initial.baseUrl);
    final keyCtrl = TextEditingController();
    final modelCtrl = TextEditingController(text: initial.selectedModel);
    var apiFormat = initial.apiFormat;
    var authType = initial.authType;
    var streaming = initial.supportsStreaming;
    var toolCalling = initial.supportsToolCalling;
    var currentConfig = initial;
    String? statusMsg;
    var busy = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final models = currentConfig.allModels;
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isNewCustom ? 'Add Custom Provider' : initial.name,
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  if (isNewCustom || initial.isCustom) ...[
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Display Name'),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<ApiFormat>(
                      value: apiFormat,
                      decoration: const InputDecoration(labelText: 'API Format'),
                      items: [
                        for (final f in ApiFormat.values)
                          DropdownMenuItem(value: f, child: Text(f.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setModalState(() => apiFormat = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<AuthType>(
                      value: authType,
                      decoration: const InputDecoration(labelText: 'Auth Type'),
                      items: [
                        for (final a in AuthType.values)
                          DropdownMenuItem(value: a, child: Text(a.label)),
                      ],
                      onChanged: (v) {
                        if (v != null) setModalState(() => authType = v);
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: urlCtrl,
                    decoration: const InputDecoration(labelText: 'Base URL'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: keyCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: initial.hasKey
                          ? 'API Key (Encrypted in Vault — enter to replace)'
                          : 'API Key (Stored in Android Keystore)',
                      hintText: 'Paste key…',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: modelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Active Model ID',
                    ),
                  ),
                  if (models.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final m in models.take(12))
                          ChoiceChip(
                            label: Text(m),
                            selected: modelCtrl.text.trim() == m,
                            onSelected: (_) =>
                                setModalState(() => modelCtrl.text = m),
                          ),
                      ],
                    ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Streaming SSE'),
                    value: streaming,
                    onChanged: (v) => setModalState(() => streaming = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tool Calling'),
                    value: toolCalling,
                    onChanged: (v) => setModalState(() => toolCalling = v),
                  ),
                  if (statusMsg != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      statusMsg!,
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color: ctx.pulseColors.cyanTelemetry,
                          ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  setModalState(() {
                                    busy = true;
                                    statusMsg = 'Testing connection…';
                                  });
                                  currentConfig = currentConfig.copyWith(
                                    name: nameCtrl.text.trim(),
                                    baseUrl: urlCtrl.text.trim(),
                                    apiFormat: apiFormat,
                                    authType: authType,
                                    selectedModel: modelCtrl.text.trim(),
                                    supportsStreaming: streaming,
                                    supportsToolCalling: toolCalling,
                                  );
                                  final res = await ref
                                      .read(providersProvider.notifier)
                                      .saveAndTestProvider(
                                        config: currentConfig,
                                        apiKey: keyCtrl.text,
                                      );
                                  setModalState(() {
                                    busy = false;
                                    statusMsg = res.message;
                                  });
                                },
                          child: const Text('Save & Test'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: busy
                              ? null
                              : () async {
                                  setModalState(() {
                                    busy = true;
                                    statusMsg = 'Discovering models…';
                                  });
                                  try {
                                    currentConfig = currentConfig.copyWith(
                                      name: nameCtrl.text.trim(),
                                      baseUrl: urlCtrl.text.trim(),
                                      apiFormat: apiFormat,
                                      authType: authType,
                                      selectedModel: modelCtrl.text.trim(),
                                      supportsStreaming: streaming,
                                      supportsToolCalling: toolCalling,
                                    );
                                    await ref
                                        .read(providersProvider.notifier)
                                        .saveAndTestProvider(
                                          config: currentConfig,
                                          apiKey: keyCtrl.text,
                                        );
                                    final found = await ref
                                        .read(providersProvider.notifier)
                                        .discoverModels(currentConfig);
                                    currentConfig = currentConfig.copyWith(
                                      discoveredModels: found,
                                    );
                                    if (found.isNotEmpty &&
                                        modelCtrl.text.trim().isEmpty) {
                                      modelCtrl.text = found.first;
                                    }
                                    setModalState(() {
                                      busy = false;
                                      statusMsg = 'Found ${found.length} models';
                                    });
                                  } catch (e) {
                                    setModalState(() {
                                      busy = false;
                                      statusMsg = 'Discovery failed: $e';
                                    });
                                  }
                                },
                          child: const Text('Discover'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () async {
                        currentConfig = currentConfig.copyWith(
                          name: nameCtrl.text.trim(),
                          baseUrl: urlCtrl.text.trim(),
                          apiFormat: apiFormat,
                          authType: authType,
                          selectedModel: modelCtrl.text.trim(),
                          supportsStreaming: streaming,
                          supportsToolCalling: toolCalling,
                        );
                        await ref
                            .read(providersProvider.notifier)
                            .saveAndTestProvider(
                              config: currentConfig,
                              apiKey: keyCtrl.text,
                            );
                        await ref
                            .read(providersProvider.notifier)
                            .setActiveProvider(
                              currentConfig.id,
                              model: modelCtrl.text.trim(),
                            );
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      child: const Text('Save & Set Active'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    nameCtrl.dispose();
    urlCtrl.dispose();
    keyCtrl.dispose();
    modelCtrl.dispose();
  }

  Future<void> _openMcpEditor(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController(text: 'https://');
    final tokenCtrl = TextEditingController();
    var transport = McpTransport.streamableHttp;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add MCP Server'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Server Name'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(labelText: 'Endpoint URL'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<McpTransport>(
                  value: transport,
                  decoration: const InputDecoration(labelText: 'Transport'),
                  items: [
                    for (final t in McpTransport.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => transport = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tokenCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Bearer Token (Optional)',
                  ),
                ),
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
                final server = McpServerConfig(
                  id: 'mcp_${_uuid.v4().substring(0, 6)}',
                  name: nameCtrl.text.trim().isEmpty
                      ? 'MCP Server'
                      : nameCtrl.text.trim(),
                  endpointUrl: urlCtrl.text.trim(),
                  transport: transport,
                );
                await ref
                    .read(providersProvider.notifier)
                    .saveMcpServer(server, tokenCtrl.text);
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
    tokenCtrl.dispose();
  }
}
