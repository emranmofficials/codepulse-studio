import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../models/agent_models.dart';
import '../providers/app_providers.dart';
import '../services/cli_agents_service.dart';
import '../services/prompt_expander.dart';
import '../widgets/app_shell.dart';
import '../widgets/codepulse_logo.dart';
import '../widgets/inline_file_card.dart';
import '../widgets/plan_tracker_card.dart';
import '../widgets/task_details_panel.dart';

class AgentScreen extends ConsumerStatefulWidget {
  const AgentScreen({super.key});

  @override
  ConsumerState<AgentScreen> createState() => _AgentScreenState();
}

class _AgentScreenState extends ConsumerState<AgentScreen> {
  final _promptCtrl = TextEditingController();
  final _retryCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final List<Attachment> _pendingAttachments = [];
  List<SlashCommandDef> _slashMatches = const [];
  static const _uuid = Uuid();

  @override
  void initState() {
    super.initState();
    _promptCtrl.addListener(_handlePromptChanged);
  }

  void _handlePromptChanged() {
    final matches = PromptExpander.matchPrefix(_promptCtrl.text);
    if (matches.length != _slashMatches.length) {
      setState(() => _slashMatches = matches);
    }
  }

  @override
  void dispose() {
    _promptCtrl.removeListener(_handlePromptChanged);
    _promptCtrl.dispose();
    _retryCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _showSessionPromptDialog(AgentSession? session) async {
    if (session == null) return;
    final ctrl = TextEditingController(text: session.customSystemPrompt);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chat Custom System Prompt'),
        content: TextField(
          controller: ctrl,
          minLines: 4,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'Extra instructions for this chat session only…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              await ref
                  .read(workspaceProvider.notifier)
                  .updateSessionCustomPrompt(
                    session.projectId,
                    session.id,
                    ctrl.text,
                  );
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  Future<void> _showImportChatDialog() async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;
    final jsonCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Shared Chat JSON'),
        content: TextField(
          controller: jsonCtrl,
          minLines: 5,
          maxLines: 10,
          decoration: const InputDecoration(
            hintText: 'Paste exported CodePulse chat JSON…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await ref
                    .read(workspaceProvider.notifier)
                    .importSessionJson(proj.id, jsonCtrl.text);
                if (ctx.mounted) Navigator.of(ctx).pop();
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(
                    ctx,
                  ).showSnackBar(SnackBar(content: Text('Import failed: $e')));
                }
              }
            },
            child: const Text('Import'),
          ),
        ],
      ),
    );
    jsonCtrl.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final xfile = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
      maxWidth: 1600,
    );
    if (xfile == null) return;
    final bytes = await File(xfile.path).readAsBytes();
    final b64 = base64Encode(bytes);
    final ext = xfile.name.split('.').last.toLowerCase();
    final mime = ext == 'png' ? 'image/png' : 'image/jpeg';
    setState(() {
      _pendingAttachments.add(
        Attachment(
          id: _uuid.v4(),
          name: xfile.name,
          mimeType: mime,
          isImage: true,
          localPath: xfile.path,
          base64Data: b64,
          sizeBytes: bytes.length,
        ),
      );
    });
  }

  Future<void> _pickFile() async {
    final pf = await FilePicker.pickFile();
    if (pf == null || pf.path == null) return;
    final file = File(pf.path!);
    final bytes = await file.readAsBytes();
    String? text;
    try {
      text = utf8.decode(bytes);
    } catch (_) {
      text = '[Binary file: ${pf.name} (${bytes.length} bytes)]';
    }
    setState(() {
      _pendingAttachments.add(
        Attachment(
          id: _uuid.v4(),
          name: pf.name,
          mimeType: 'text/plain',
          isImage: false,
          localPath: pf.path,
          textContent: text,
          sizeBytes: bytes.length,
        ),
      );
    });
  }

  void _showAttachmentSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.add_photo_alternate_outlined),
                title: const Text('Attach Image (Photo Picker)'),
                subtitle: const Text(
                  'Zero-permission screenshot / UI reference',
                ),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickImage();
                },
              ),
              ListTile(
                leading: const Icon(Icons.attach_file_rounded),
                title: const Text('Attach Code / JSON File (SAF)'),
                subtitle: const Text('Include file contents in prompt context'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  _pickFile();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _submitPrompt() async {
    final text = _promptCtrl.text.trim();
    if (text.isEmpty && _pendingAttachments.isEmpty) return;

    final activeAgent = ref.read(cliAgentsProvider).activeAgent;
    if (activeAgent.isCliBacked) {
      final envStatus = ref.read(linuxEnvProvider).status;
      if (!envStatus.installed) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              envStatus.phase.isActive
                  ? 'Linux Rootfs is still installing (${(envStatus.progressFraction * 100).round()}%). Finish install or switch to Direct API Engine.'
                  : '${activeAgent.title} needs Local Linux Rootfs first.',
            ),
            action: SnackBarAction(
              label: 'Setup',
              onPressed: () => context.push(AppRoutes.bootstrapGate),
            ),
          ),
        );
        return;
      }
    } else if (activeAgent == CliAgentKind.api) {
      final provider = ref.read(providersProvider).activeProvider;
      if (provider.authType.name != 'none' && !provider.hasKey) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Configure an API key for ${provider.name} first.'),
            action: SnackBarAction(
              label: 'Providers',
              onPressed: () => context.go(AppRoutes.providers),
            ),
          ),
        );
        return;
      }
    }

    final attachments = List<Attachment>.from(_pendingAttachments);
    _promptCtrl.clear();
    setState(() => _pendingAttachments.clear());

    await ref
        .read(agentSessionProvider.notifier)
        .sendPrompt(text, attachments: attachments);
  }

  @override
  Widget build(BuildContext context) {
    final activeProject = ref.watch(
      workspaceProvider.select((s) => s.activeProject),
    );
    final activeSession = ref.watch(
      workspaceProvider.select((s) => s.activeSession),
    );
    final activeProvider = ref.watch(
      providersProvider.select((p) => p.activeProvider),
    );
    final cliSlice = ref.watch(
      cliAgentsProvider.select(
        (c) => (
          activeAgent: c.activeAgent,
          engineRunning: c.engineStatus.running,
          loading: c.loading,
          activeStatus: c.statusFor(c.activeAgent),
          statuses: c.statuses,
        ),
      ),
    );
    final activeAgent = cliSlice.activeAgent;
    final activeCliStatus = cliSlice.activeStatus;
    final messages = ref.watch(agentSessionProvider.select((s) => s.messages));
    final todos = ref.watch(agentSessionProvider.select((s) => s.todos));
    final mode = ref.watch(agentSessionProvider.select((s) => s.mode));
    final telemetry = ref.watch(
      agentSessionProvider.select((s) => s.telemetry),
    );
    final queuedCount = ref.watch(
      agentSessionProvider.select((s) => s.queuedPrompts.length),
    );
    final pendingApproval = ref.watch(
      agentSessionProvider.select((s) => s.pendingApproval),
    );
    final envGate = ref.watch(
      linuxEnvProvider.select(
        (e) => (
          loaded: e.initialLoaded,
          installed: e.status.installed,
          active: e.status.phase.isActive,
          frac: e.status.progressFraction,
          phaseLabel: e.status.phase.label,
        ),
      ),
    );

    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;
    final isWide = MediaQuery.sizeOf(context).width >= 840;

    return Scaffold(
      appBar: AppBar(
        leading: isWide
            ? null
            : IconButton(
                tooltip: 'Open Workspace Drawer',
                onPressed: () => appShellScaffoldKey.currentState?.openDrawer(),
                icon: const Icon(Icons.menu_rounded),
              ),
        titleSpacing: isWide ? 16 : 0,
        title: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => activeAgent == CliAgentKind.api
              ? context.go(AppRoutes.providers)
              : context.push(AppRoutes.cliAgents),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        activeProject?.name ?? 'CodePulse',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: pulse.fillSubtle,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        activeSession?.title ?? 'Chat',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  activeAgent == CliAgentKind.api
                      ? (activeProvider.selectedModel.isNotEmpty
                            ? activeProvider.selectedModel
                            : activeProvider.name)
                      : !envGate.installed
                      ? '${activeAgent.title} · Setup Rootfs'
                      : !cliSlice.engineRunning
                      ? '${activeAgent.title} · Tap to Start Bridge'
                      : !activeCliStatus.installed
                      ? '${activeAgent.title} · Install CLI'
                      : !activeCliStatus.loggedIn
                      ? '${activeAgent.title} · Tap to Sign In'
                      : '${activeAgent.title} · Ready (${activeCliStatus.accountLabel.isEmpty ? "Connected" : activeCliStatus.accountLabel})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: pulse.monoStyle(
                    context,
                    color:
                        activeAgent == CliAgentKind.api ||
                            (envGate.installed &&
                                activeCliStatus.installed &&
                                activeCliStatus.loggedIn)
                        ? pulse.emeraldSuccess
                        : scheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Live Preview',
            onPressed: () => context.push(AppRoutes.preview),
            icon: const Icon(Icons.play_arrow_rounded),
          ),
          IconButton(
            tooltip: 'Files',
            onPressed: () => context.go(AppRoutes.files),
            icon: const Icon(Icons.folder_outlined),
          ),
          IconButton(
            tooltip: 'Shell & Activity',
            onPressed: () => context.push(AppRoutes.terminal),
            icon: const Icon(Icons.terminal_rounded),
          ),
          IconButton(
            tooltip: 'New Chat',
            onPressed: activeProject == null
                ? null
                : () => ref
                      .read(workspaceProvider.notifier)
                      .createSession(activeProject.id),
            icon: const Icon(Icons.edit_square, size: 20),
          ),
          PopupMenuButton<String>(
            tooltip: 'Chat Actions',
            onSelected: (action) async {
              if (activeProject == null || activeSession == null) return;
              switch (action) {
                case 'pin':
                  await ref
                      .read(workspaceProvider.notifier)
                      .togglePinSession(activeProject.id, activeSession.id);
                case 'fork':
                  await ref
                      .read(workspaceProvider.notifier)
                      .forkSession(activeProject.id, activeSession.id);
                case 'prompt':
                  await _showSessionPromptDialog(activeSession);
                case 'checkpoint':
                  final snap = await ref
                      .read(checkpointsProvider.notifier)
                      .createCheckpoint(label: 'From ${activeSession.title}');
                  if (snap != null && mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Saved checkpoint (${snap.filesCount} files)',
                        ),
                      ),
                    );
                  }
                case 'export':
                  final exported = await ref
                      .read(workspaceProvider.notifier)
                      .exportSessionJson(activeSession.id);
                  if (exported != null && mounted) {
                    await Clipboard.setData(ClipboardData(text: exported));
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied chat JSON')),
                    );
                  }
                case 'import':
                  await _showImportChatDialog();
                case 'clear':
                  await ref.read(agentSessionProvider.notifier).clearChat();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'pin',
                child: Text(
                  activeSession?.isPinned == true ? 'Unpin Chat' : 'Pin Chat',
                ),
              ),
              const PopupMenuItem(value: 'fork', child: Text('Fork Chat')),
              const PopupMenuItem(
                value: 'prompt',
                child: Text('Custom System Prompt…'),
              ),
              const PopupMenuItem(
                value: 'checkpoint',
                child: Text('Save Workspace Checkpoint'),
              ),
              const PopupMenuItem(
                value: 'export',
                child: Text('Export Chat JSON'),
              ),
              const PopupMenuItem(
                value: 'import',
                child: Text('Import Shared Chat…'),
              ),
              const PopupMenuItem(
                value: 'clear',
                child: Text('Clear Messages'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // Subtle AntiGem-style context status strip
          if (telemetry.contextFilesCount > 0 || telemetry.wasCompacted)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
              child: Row(
                children: [
                  Icon(
                    Icons.memory_rounded,
                    size: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${telemetry.contextFilesCount} files · ~${telemetry.estimatedTokens} tok · ${(telemetry.contextWindow / 1024).round()}K ctx'
                      '${telemetry.wasCompacted ? ' · compacted' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: pulse.monoStyle(
                        context,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          TaskDetailsPanel(
            telemetry: telemetry,
            onTapFile: (path) => context.push(AppRoutes.editor, extra: path),
          ),

          PlanTrackerCard(todos: todos),

          if (envGate.active)
            InkWell(
              onTap: () => context.push(AppRoutes.bootstrapGate),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withAlpha(70),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: scheme.primary.withAlpha(80)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.downloading_rounded,
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Linux Bootstrap ${envGate.phaseLabel} (${(envGate.frac * 100).round()}%) · Tap for details',
                            style: textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: envGate.frac > 0 ? envGate.frac : null,
                    ),
                  ],
                ),
              ),
            )
          else if (activeAgent.isCliBacked &&
              envGate.loaded &&
              !envGate.installed)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(Icons.layers_outlined, color: scheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${activeAgent.title} needs Local Linux Rootfs',
                            style: textTheme.titleSmall,
                          ),
                          Text(
                            'Run guided Bootstrap setup or switch to Direct API Engine.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: () => ref
                          .read(cliAgentsProvider.notifier)
                          .setActiveAgent(CliAgentKind.api),
                      child: const Text('Direct API'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => context.push(AppRoutes.bootstrapGate),
                      child: const Text('Setup'),
                    ),
                  ],
                ),
              ),
            )
          else if (activeAgent.isCliBacked &&
              envGate.installed &&
              cliSlice.engineRunning &&
              !cliSlice.loading &&
              (!activeCliStatus.installed || !activeCliStatus.loggedIn))
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(
                      !activeCliStatus.installed
                          ? Icons.download_for_offline_outlined
                          : Icons.login_rounded,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            !activeCliStatus.installed
                                ? '${activeAgent.title} is not installed yet'
                                : 'Sign in to ${activeAgent.title}',
                            style: textTheme.titleSmall,
                          ),
                          Text(
                            !activeCliStatus.installed
                                ? 'Install once inside Termux or switch to Direct API Engine.'
                                : 'Complete OAuth or API key login to run prompts.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () => ref
                          .read(cliAgentsProvider.notifier)
                          .setActiveAgent(CliAgentKind.api),
                      child: const Text('API'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => context.push(
                        AppRoutes.cliAgents,
                        extra: activeAgent.index.clamp(0, 3),
                      ),
                      child: Text(
                        !activeCliStatus.installed ? 'Install' : 'Sign In',
                      ),
                    ),
                  ],
                ),
              ),
            ),

          if (pendingApproval != null)
            Card(
              margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              color: scheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.shield_outlined, color: scheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Approve action: ${pendingApproval.summary}',
                            style: textTheme.titleSmall,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      pendingApproval.argumentsJson,
                      maxLines: 5,
                      overflow: TextOverflow.ellipsis,
                      style: pulse.monoStyle(context),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => ref
                              .read(agentSessionProvider.notifier)
                              .resolveApproval(false),
                          child: const Text('Reject'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => ref
                              .read(agentSessionProvider.notifier)
                              .resolveApproval(true),
                          child: const Text('Approve'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

          // Chat-first message timeline
          Expanded(
            child: messages.isEmpty
                ? _EmptyAgentWelcome(
                    projectName: activeProject?.name ?? 'CodePulse',
                    activeAgent: activeAgent,
                    agentStatus: activeCliStatus,
                    envInstalled: envGate.installed,
                    onConfigureAgents: () => context.push(
                      AppRoutes.cliAgents,
                      extra: activeAgent.index.clamp(0, 3),
                    ),
                    onQuickPrompt: (p) {
                      _promptCtrl.text = p;
                    },
                  )
                : ListView.builder(
                    controller: _scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    itemCount: messages.length,
                    itemBuilder: (context, index) {
                      final msg = messages[index];
                      return _AntiGemMessageRow(
                        message: msg,
                        activePhase: msg.status == MessageStatus.running
                            ? telemetry.phase
                            : null,
                        retryController: _retryCtrl,
                        onRetrySend: (guidance) async {
                          final prompt = guidance.trim().isEmpty
                              ? 'Resume and complete the remaining steps.'
                              : guidance.trim();
                          _retryCtrl.clear();
                          await ref
                              .read(agentSessionProvider.notifier)
                              .sendPrompt(prompt);
                        },
                      );
                    },
                  ),
          ),

          if (_pendingAttachments.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                scrollDirection: Axis.horizontal,
                itemCount: _pendingAttachments.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final att = _pendingAttachments[index];
                  return InputChip(
                    avatar: Icon(
                      att.isImage ? Icons.image_outlined : Icons.attach_file,
                      size: 16,
                    ),
                    label: Text(att.name),
                    onDeleted: () {
                      setState(() => _pendingAttachments.removeAt(index));
                    },
                  );
                },
              ),
            ),

          if (_slashMatches.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                scrollDirection: Axis.horizontal,
                itemCount: _slashMatches.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final cmd = _slashMatches[index];
                  return ActionChip(
                    avatar: const Icon(Icons.bolt_rounded, size: 16),
                    label: Text('${cmd.command} · ${cmd.title}'),
                    onPressed: () {
                      _promptCtrl.text = '${cmd.command} ';
                      _promptCtrl.selection = TextSelection.collapsed(
                        offset: _promptCtrl.text.length,
                      );
                    },
                  );
                },
              ),
            ),

          // AntiGem Floating Pill Composer
          SafeArea(
            top: false,
            child: Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
              decoration: BoxDecoration(
                color: pulse.fillSubtle,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: pulse.borderSubtle),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _promptCtrl,
                    minLines: 1,
                    maxLines: 5,
                    decoration: InputDecoration(
                      hintText: telemetry.isRunning
                          ? 'Queue a follow-up message…'
                          : 'Ask CodePulse anything…',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    onSubmitted: (_) => _submitPrompt(),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Attach image or file',
                        onPressed: _showAttachmentSheet,
                        icon: const Icon(Icons.add_circle_outline_rounded),
                      ),
                      // Execution Mode Selector Pill
                      PopupMenuButton<ExecutionMode>(
                        initialValue: mode,
                        onSelected: (m) =>
                            ref.read(agentSessionProvider.notifier).setMode(m),
                        itemBuilder: (ctx) => [
                          for (final m in ExecutionMode.values)
                            PopupMenuItem(
                              value: m,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(m.label, style: textTheme.labelLarge),
                                  Text(
                                    m.description,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                switch (mode) {
                                  ExecutionMode.build => Icons.build_rounded,
                                  ExecutionMode.plan => Icons.map_outlined,
                                  ExecutionMode.supervised =>
                                    Icons.verified_user_outlined,
                                },
                                size: 15,
                                color: scheme.onPrimaryContainer,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                mode.label,
                                style: textTheme.labelMedium?.copyWith(
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                Icons.keyboard_arrow_down,
                                size: 16,
                                color: scheme.onPrimaryContainer,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      PopupMenuButton<CliAgentKind>(
                        initialValue: activeAgent,
                        onSelected: (k) => ref
                            .read(cliAgentsProvider.notifier)
                            .setActiveAgent(k),
                        itemBuilder: (ctx) => [
                          for (final k in CliAgentKind.values)
                            PopupMenuItem(
                              value: k,
                              child: Row(
                                children: [
                                  Icon(
                                    !k.isCliBacked
                                        ? Icons.cloud_done_outlined
                                        : (cliSlice.statuses[k]?.loggedIn ==
                                                  true
                                              ? Icons.check_circle_rounded
                                              : Icons.terminal_rounded),
                                    size: 16,
                                    color:
                                        !k.isCliBacked ||
                                            cliSlice.statuses[k]?.loggedIn ==
                                                true
                                        ? pulse.emeraldSuccess
                                        : scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(k.title)),
                                  if (k == activeAgent)
                                    Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                      color: scheme.primary,
                                    ),
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: pulse.borderSubtle),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color:
                                      !activeAgent.isCliBacked ||
                                          (envGate.installed &&
                                              activeCliStatus.installed &&
                                              activeCliStatus.loggedIn)
                                      ? pulse.emeraldSuccess
                                      : scheme.primary,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                activeAgent.id.toUpperCase(),
                                style: textTheme.labelMedium?.copyWith(
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (queuedCount > 0)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Chip(
                            label: Text('+$queuedCount'),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      if (telemetry.isRunning)
                        IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: scheme.error,
                            foregroundColor: scheme.onError,
                          ),
                          tooltip: 'Stop',
                          onPressed: () =>
                              ref.read(agentSessionProvider.notifier).stopRun(),
                          icon: const Icon(Icons.stop_rounded),
                        )
                      else
                        IconButton.filled(
                          tooltip: 'Send',
                          onPressed: _submitPrompt,
                          icon: const Icon(Icons.arrow_upward_rounded),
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
}

class _EmptyAgentWelcome extends StatelessWidget {
  const _EmptyAgentWelcome({
    required this.projectName,
    required this.activeAgent,
    required this.agentStatus,
    required this.envInstalled,
    required this.onConfigureAgents,
    required this.onQuickPrompt,
  });

  final String projectName;
  final CliAgentKind activeAgent;
  final CliAgentStatus agentStatus;
  final bool envInstalled;
  final VoidCallback onConfigureAgents;
  final void Function(String prompt) onQuickPrompt;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;
    const prompts = [
      'Build a clean responsive portfolio with dark & light toggle',
      'Audit index.html, styles.css, and app.js for bugs',
      'Create an interactive kanban board with localStorage',
    ];

    final isReady =
        !activeAgent.isCliBacked ||
        (envInstalled && agentStatus.installed && agentStatus.loggedIn);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CodePulseLogo(size: 54),
            const SizedBox(height: 16),
            Text(
              'What are we building in $projectName?',
              textAlign: TextAlign.center,
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Build, Plan, or Supervise autonomous edits with live WebView preview.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (activeAgent.isCliBacked)
              ActionChip(
                avatar: Icon(
                  isReady ? Icons.verified_rounded : Icons.tune_rounded,
                  size: 16,
                  color: isReady ? pulse.emeraldSuccess : scheme.primary,
                ),
                label: Text(
                  isReady
                      ? '${activeAgent.title} · Ready'
                      : '${activeAgent.title} · Manage Install & OAuth',
                ),
                onPressed: onConfigureAgents,
              ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final p in prompts)
                  ActionChip(
                    backgroundColor: pulse.obsidianElevated,
                    side: BorderSide(color: pulse.borderSubtle),
                    avatar: Icon(
                      Icons.auto_awesome,
                      size: 16,
                      color: scheme.primary,
                    ),
                    label: Text(p),
                    onPressed: () => onQuickPrompt(p),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AntiGemMessageRow extends StatelessWidget {
  const _AntiGemMessageRow({
    required this.message,
    this.activePhase,
    required this.retryController,
    required this.onRetrySend,
  });

  final ChatMessage message;
  final String? activePhase;
  final TextEditingController retryController;
  final Future<void> Function(String guidance) onRetrySend;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final textTheme = Theme.of(context).textTheme;
    final isUser = message.role == MessageRole.user;

    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 16, left: 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: pulse.userBubble,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message.content, style: textTheme.bodyLarge),
              if (message.attachments.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final att in message.attachments)
                      Chip(
                        label: Text(att.name),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    }

    // AntiGem clean open-canvas assistant message
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CodePulseLogo(size: 20),
              const SizedBox(width: 8),
              Text(
                'CodePulse',
                style: textTheme.labelLarge?.copyWith(color: scheme.onSurface),
              ),
              const Spacer(),
              if (message.status == MessageStatus.running) ...[
                if (activePhase != null && activePhase!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      activePhase!,
                      style: pulse.monoStyle(context, color: scheme.primary),
                    ),
                  ),
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ] else
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Copy',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: message.content));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Copied to clipboard')),
                    );
                  },
                  icon: Icon(
                    Icons.copy_rounded,
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (message.thinking != null && message.thinking!.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6, bottom: 8),
              decoration: BoxDecoration(
                color: pulse.thinkingBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: pulse.borderSubtle),
              ),
              child: ExpansionTile(
                dense: true,
                shape: const Border(),
                leading: Icon(
                  Icons.psychology_outlined,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                title: Text(
                  'Thinking',
                  style: textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    child: SelectableText(
                      message.thinking!,
                      style: pulse.monoStyle(
                        context,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          SelectableText(
            message.content.isEmpty && message.status == MessageStatus.running
                ? 'Thinking…'
                : message.content,
            style: textTheme.bodyLarge?.copyWith(height: 1.5),
          ),
          for (final card in message.fileCards)
            InlineFileCard(
              card: card,
              onEdit: () =>
                  context.push(AppRoutes.editor, extra: card.relativePath),
              onPreview: () => context.push(AppRoutes.preview),
              onDiff: () => context.push(
                AppRoutes.diff,
                extra: DiffViewerArgs(
                  relativePath: card.relativePath,
                  unifiedDiff: card.unifiedDiff ?? '',
                  backupId: card.backupId,
                ),
              ),
            ),
          if (message.status == MessageStatus.failed ||
              message.status == MessageStatus.blocked) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message.errorDetail ?? 'Task paused or failed.',
                    style: textTheme.bodySmall?.copyWith(
                      color: scheme.onErrorContainer,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: retryController,
                          decoration: const InputDecoration(
                            isDense: true,
                            hintText: 'Optional guidance to resume…',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () => onRetrySend(retryController.text),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
