import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../core/storage/credential_vault.dart';
import '../core/storage/database_service.dart';
import '../core/storage/sandboxed_fs.dart';
import '../models/agent_models.dart';
import '../models/project_models.dart';
import '../models/provider_models.dart';
import '../services/agent_runtime.dart';
import '../services/app_update_service.dart';
import '../services/context_builder.dart';
import '../services/llm_client.dart';
import '../services/mcp_client.dart';
import '../services/provider_catalog.dart';
import '../services/shell_executor.dart';
import '../services/surgical_edit_engine.dart';

const _uuid = Uuid();

// Core singletons
final databaseServiceProvider = Provider<DatabaseService>((ref) => DatabaseService());
final credentialVaultProvider = Provider<CredentialVault>((ref) => CredentialVault());
final sandboxedFsProvider = Provider<SandboxedFileSystem>(
  (ref) => SandboxedFileSystem(db: ref.watch(databaseServiceProvider)),
);
final shellExecutorProvider = Provider<ShellExecutor>(
  (ref) => ShellExecutor(fs: ref.watch(sandboxedFsProvider)),
);
final contextBuilderProvider = Provider<ContextBuilder>(
  (ref) => ContextBuilder(fs: ref.watch(sandboxedFsProvider)),
);
final llmClientProvider = Provider<LlmClient>((ref) => LlmClient());
final mcpClientProvider = Provider<McpClient>((ref) => McpClient());
final appUpdateServiceProvider = Provider<AppUpdateService>(
  (ref) => AppUpdateService(),
);
final agentRuntimeProvider = Provider<AgentRuntime>(
  (ref) => AgentRuntime(
    fs: ref.watch(sandboxedFsProvider),
    db: ref.watch(databaseServiceProvider),
    shell: ref.watch(shellExecutorProvider),
    contextBuilder: ref.watch(contextBuilderProvider),
    llm: ref.watch(llmClientProvider),
    mcp: ref.watch(mcpClientProvider),
  ),
);

// App Settings
class AppSettingsState {
  const AppSettingsState({
    this.compactionThreshold = 0.60,
    this.autoVerify = true,
    this.defaultMode = ExecutionMode.build,
    this.biometricLock = false,
    this.customInstructions = '',
    this.themeMode = ThemeMode.dark,
    this.darkThemeId = 'graphite',
    this.lightThemeId = 'porcelain',
    this.autoCheckUpdates = true,
    this.betaUpdates = false,
    this.updateCheckIntervalHours = 12,
    this.lastUpdateCheckMs = 0,
  });

  final double compactionThreshold;
  final bool autoVerify;
  final ExecutionMode defaultMode;
  final bool biometricLock;
  final String customInstructions;
  final ThemeMode themeMode;
  final String darkThemeId;
  final String lightThemeId;
  final bool autoCheckUpdates;
  final bool betaUpdates;
  final int updateCheckIntervalHours;
  final int lastUpdateCheckMs;

  AppSettingsState copyWith({
    double? compactionThreshold,
    bool? autoVerify,
    ExecutionMode? defaultMode,
    bool? biometricLock,
    String? customInstructions,
    ThemeMode? themeMode,
    String? darkThemeId,
    String? lightThemeId,
    bool? autoCheckUpdates,
    bool? betaUpdates,
    int? updateCheckIntervalHours,
    int? lastUpdateCheckMs,
  }) {
    return AppSettingsState(
      compactionThreshold: compactionThreshold ?? this.compactionThreshold,
      autoVerify: autoVerify ?? this.autoVerify,
      defaultMode: defaultMode ?? this.defaultMode,
      biometricLock: biometricLock ?? this.biometricLock,
      customInstructions: customInstructions ?? this.customInstructions,
      themeMode: themeMode ?? this.themeMode,
      darkThemeId: darkThemeId ?? this.darkThemeId,
      lightThemeId: lightThemeId ?? this.lightThemeId,
      autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
      betaUpdates: betaUpdates ?? this.betaUpdates,
      updateCheckIntervalHours:
          updateCheckIntervalHours ?? this.updateCheckIntervalHours,
      lastUpdateCheckMs: lastUpdateCheckMs ?? this.lastUpdateCheckMs,
    );
  }
}

class AppSettingsNotifier extends Notifier<AppSettingsState> {
  @override
  AppSettingsState build() {
    _load();
    return const AppSettingsState();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final modeStr = prefs.getString('cp_theme_mode') ?? 'dark';
    final themeMode = switch (modeStr) {
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => ThemeMode.dark,
    };
    state = AppSettingsState(
      compactionThreshold: prefs.getDouble('cp_compaction') ?? 0.60,
      autoVerify: prefs.getBool('cp_auto_verify') ?? true,
      defaultMode: ExecutionMode.fromId(prefs.getString('cp_default_mode')),
      biometricLock: prefs.getBool('cp_biometric_lock') ?? false,
      customInstructions: prefs.getString('cp_instructions') ?? '',
      themeMode: themeMode,
      darkThemeId: prefs.getString('cp_dark_theme') ?? 'graphite',
      lightThemeId: prefs.getString('cp_light_theme') ?? 'porcelain',
      autoCheckUpdates: prefs.getBool('cp_auto_check_updates') ?? true,
      betaUpdates: prefs.getBool('cp_beta_updates') ?? false,
      updateCheckIntervalHours: prefs.getInt('cp_update_interval_h') ?? 12,
      lastUpdateCheckMs: prefs.getInt('cp_last_update_check_ms') ?? 0,
    );
  }

  Future<void> setAutoCheckUpdates(bool val) async {
    state = state.copyWith(autoCheckUpdates: val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cp_auto_check_updates', val);
  }

  Future<void> setBetaUpdates(bool val) async {
    state = state.copyWith(betaUpdates: val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cp_beta_updates', val);
  }

  Future<void> setUpdateCheckIntervalHours(int hours) async {
    state = state.copyWith(updateCheckIntervalHours: hours);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('cp_update_interval_h', hours);
  }

  Future<void> markUpdateCheckedNow() async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    state = state.copyWith(lastUpdateCheckMs: nowMs);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('cp_last_update_check_ms', nowMs);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cp_theme_mode', mode.name);
  }

  Future<void> setThemePreset(String themeId, {required bool isDark}) async {
    final prefs = await SharedPreferences.getInstance();
    if (isDark) {
      state = state.copyWith(darkThemeId: themeId);
      await prefs.setString('cp_dark_theme', themeId);
    } else {
      state = state.copyWith(lightThemeId: themeId);
      await prefs.setString('cp_light_theme', themeId);
    }
  }

  Future<void> setCompactionThreshold(double val) async {
    state = state.copyWith(compactionThreshold: val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('cp_compaction', val);
  }

  Future<void> setAutoVerify(bool val) async {
    state = state.copyWith(autoVerify: val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cp_auto_verify', val);
  }

  Future<void> setDefaultMode(ExecutionMode mode) async {
    state = state.copyWith(defaultMode: mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cp_default_mode', mode.name);
  }

  Future<void> setBiometricLock(bool val) async {
    state = state.copyWith(biometricLock: val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cp_biometric_lock', val);
  }

  Future<void> setCustomInstructions(String text) async {
    state = state.copyWith(customInstructions: text);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cp_instructions', text);
  }
}

final appSettingsProvider =
    NotifierProvider<AppSettingsNotifier, AppSettingsState>(
  AppSettingsNotifier.new,
);

// Projects & Sessions State
class WorkspaceState {
  const WorkspaceState({
    this.loading = true,
    this.projects = const [],
    this.sessionsByProject = const {},
    this.activeProjectId,
    this.activeSessionId,
    this.files = const [],
    this.clipboardRef,
    this.error,
  });

  final bool loading;
  final List<Project> projects;
  final Map<String, List<AgentSession>> sessionsByProject;
  final String? activeProjectId;
  final String? activeSessionId;
  final List<ProjectFileEntry> files;
  final ClipboardFileRef? clipboardRef;
  final String? error;

  Project? get activeProject {
    for (final proj in projects) {
      if (proj.id == activeProjectId) return proj;
    }
    return projects.isEmpty ? null : projects.first;
  }

  AgentSession? get activeSession {
    final proj = activeProject;
    if (proj == null) return null;
    final list = sessionsByProject[proj.id] ?? const [];
    for (final s in list) {
      if (s.id == activeSessionId) return s;
    }
    return list.isEmpty ? null : list.first;
  }

  WorkspaceState copyWith({
    bool? loading,
    List<Project>? projects,
    Map<String, List<AgentSession>>? sessionsByProject,
    String? activeProjectId,
    String? activeSessionId,
    List<ProjectFileEntry>? files,
    ClipboardFileRef? clipboardRef,
    bool clearClipboard = false,
    String? error,
  }) {
    return WorkspaceState(
      loading: loading ?? this.loading,
      projects: projects ?? this.projects,
      sessionsByProject: sessionsByProject ?? this.sessionsByProject,
      activeProjectId: activeProjectId ?? this.activeProjectId,
      activeSessionId: activeSessionId ?? this.activeSessionId,
      files: files ?? this.files,
      clipboardRef: clearClipboard ? null : (clipboardRef ?? this.clipboardRef),
      error: error,
    );
  }
}

class WorkspaceNotifier extends Notifier<WorkspaceState> {
  @override
  WorkspaceState build() {
    Future.microtask(initialize);
    return const WorkspaceState(loading: true);
  }

  DatabaseService get _db => ref.read(databaseServiceProvider);
  SandboxedFileSystem get _fs => ref.read(sandboxedFsProvider);

  Future<void> initialize() async {
    try {
      var projects = await _db.loadProjects();
      if (projects.isEmpty) {
        final starter = await _createProjectInternal(
          name: 'CodePulse Starter',
          template: ProjectTemplate.blankWeb,
          description: 'Default workspace created on first launch',
        );
        projects = [starter];
      }

      final sessionsMap = <String, List<AgentSession>>{};
      for (final proj in projects) {
        var sessions = await _db.loadSessions(projectId: proj.id);
        if (sessions.isEmpty) {
          final firstSession = AgentSession(
            id: _uuid.v4(),
            projectId: proj.id,
            title: 'Main Session',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
          await _db.upsertSession(firstSession);
          sessions = [firstSession];
        }
        sessionsMap[proj.id] = sessions;
      }

      final prefs = await SharedPreferences.getInstance();
      final savedProjId = prefs.getString('cp_active_project');
      final activeProj = projects.any((p) => p.id == savedProjId)
          ? projects.firstWhere((p) => p.id == savedProjId)
          : projects.first;
      final activeSess = sessionsMap[activeProj.id]!.first;
      final files = await _fs.listDirectory(activeProj.rootPath);

      state = WorkspaceState(
        loading: false,
        projects: projects,
        sessionsByProject: sessionsMap,
        activeProjectId: activeProj.id,
        activeSessionId: activeSess.id,
        files: files,
      );
      await ref.read(agentSessionProvider.notifier).loadSession(activeSess.id);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<Project> _createProjectInternal({
    required String name,
    required ProjectTemplate template,
    String description = '',
    List<int>? zipBytes,
  }) async {
    final id = _uuid.v4();
    final rootDir = await _fs.getWorkspacesRoot();
    final projRoot = p.join(rootDir.path, id);
    final now = DateTime.now();
    final project = Project(
      id: id,
      name: name.trim().isEmpty ? 'Untitled Project' : name.trim(),
      rootPath: projRoot,
      templateId: template.id,
      createdAt: now,
      updatedAt: now,
      description: description,
      isExpanded: true,
    );

    if (template == ProjectTemplate.zipImport && zipBytes != null) {
      await _fs.importZipBytes(projectRoot: projRoot, zipBytes: zipBytes);
    } else {
      await _fs.scaffoldTemplate(
        projectId: id,
        projectRoot: projRoot,
        template: template,
        projectName: project.name,
      );
    }
    await _db.upsertProject(project);
    return project;
  }

  Future<void> createProject({
    required String name,
    required ProjectTemplate template,
    String description = '',
    List<int>? zipBytes,
  }) async {
    final proj = await _createProjectInternal(
      name: name,
      template: template,
      description: description,
      zipBytes: zipBytes,
    );
    final session = AgentSession(
      id: _uuid.v4(),
      projectId: proj.id,
      title: 'Session 1',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await _db.upsertSession(session);

    final updatedProjects = [proj, ...state.projects];
    final updatedMap = Map<String, List<AgentSession>>.from(state.sessionsByProject);
    updatedMap[proj.id] = [session];

    state = state.copyWith(
      projects: updatedProjects,
      sessionsByProject: updatedMap,
      activeProjectId: proj.id,
      activeSessionId: session.id,
    );
    await refreshFiles();
    await ref.read(agentSessionProvider.notifier).loadSession(session.id);
  }

  Future<void> selectProjectAndSession(String projectId, {String? sessionId}) async {
    final sessions = state.sessionsByProject[projectId] ?? const [];
    final targetSessionId = sessionId ?? (sessions.isNotEmpty ? sessions.first.id : null);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cp_active_project', projectId);

    state = state.copyWith(
      activeProjectId: projectId,
      activeSessionId: targetSessionId,
    );
    await refreshFiles();
    if (targetSessionId != null) {
      await ref.read(agentSessionProvider.notifier).loadSession(targetSessionId);
    }
  }

  void toggleProjectExpanded(String projectId) {
    state = state.copyWith(
      projects: state.projects
          .map((proj) => proj.id == projectId
              ? proj.copyWith(isExpanded: !proj.isExpanded)
              : proj)
          .toList(),
    );
  }

  Future<void> createSession(String projectId, {String? title}) async {
    final existing = state.sessionsByProject[projectId] ?? const [];
    final newSession = AgentSession(
      id: _uuid.v4(),
      projectId: projectId,
      title: title ?? 'Session ${existing.length + 1}',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      mode: ref.read(appSettingsProvider).defaultMode,
    );
    await _db.upsertSession(newSession);
    final updatedMap = Map<String, List<AgentSession>>.from(state.sessionsByProject);
    updatedMap[projectId] = [newSession, ...existing];
    state = state.copyWith(
      sessionsByProject: updatedMap,
      activeProjectId: projectId,
      activeSessionId: newSession.id,
    );
    await ref.read(agentSessionProvider.notifier).loadSession(newSession.id);
  }

  Future<void> deleteSession(String projectId, String sessionId) async {
    await _db.deleteSession(sessionId);
    final updatedMap = Map<String, List<AgentSession>>.from(state.sessionsByProject);
    final remaining = (updatedMap[projectId] ?? const [])
        .where((s) => s.id != sessionId)
        .toList();
    if (remaining.isEmpty) {
      final fallback = AgentSession(
        id: _uuid.v4(),
        projectId: projectId,
        title: 'Main Session',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      await _db.upsertSession(fallback);
      remaining.add(fallback);
    }
    updatedMap[projectId] = remaining;
    state = state.copyWith(
      sessionsByProject: updatedMap,
      activeSessionId: remaining.first.id,
    );
    await ref.read(agentSessionProvider.notifier).loadSession(remaining.first.id);
  }

  Future<void> deleteProject(String projectId) async {
    await _db.deleteProject(projectId);
    final remaining = state.projects.where((p) => p.id != projectId).toList();
    final updatedMap = Map<String, List<AgentSession>>.from(state.sessionsByProject)
      ..remove(projectId);
    state = state.copyWith(
      projects: remaining,
      sessionsByProject: updatedMap,
    );
    if (remaining.isEmpty) {
      await initialize();
    } else if (state.activeProjectId == projectId) {
      await selectProjectAndSession(remaining.first.id);
    }
  }

  Future<void> refreshFiles({String relativeDir = ''}) async {
    final proj = state.activeProject;
    if (proj == null) return;
    final entries = await _fs.listDirectory(proj.rootPath, relativeDir: relativeDir);
    state = state.copyWith(files: entries);
  }

  void copyToClipboard(ProjectFileEntry entry) {
    final proj = state.activeProject;
    if (proj == null) return;
    state = state.copyWith(
      clipboardRef: ClipboardFileRef(
        sourceProjectId: proj.id,
        sourceRootPath: proj.rootPath,
        relativePath: entry.relativePath,
        isDirectory: entry.isDirectory,
      ),
    );
  }

  Future<void> pasteFromClipboard({String targetDir = ''}) async {
    final clip = state.clipboardRef;
    final proj = state.activeProject;
    if (clip == null || proj == null) return;
    await _fs.copyAcrossProjects(
      ref: clip,
      targetProjectRoot: proj.rootPath,
      targetDir: targetDir,
    );
    await refreshFiles(relativeDir: targetDir);
  }

  void updateSessionInCache(AgentSession session) {
    final updatedMap = Map<String, List<AgentSession>>.from(state.sessionsByProject);
    final list = (updatedMap[session.projectId] ?? const [])
        .map((s) => s.id == session.id ? session : s)
        .toList();
    updatedMap[session.projectId] = list;
    state = state.copyWith(sessionsByProject: updatedMap);
  }
}

final workspaceProvider = NotifierProvider<WorkspaceNotifier, WorkspaceState>(
  WorkspaceNotifier.new,
);

// Providers & MCP Servers State
class ProvidersState {
  const ProvidersState({
    this.loading = true,
    this.providers = const [],
    this.activeProviderId = 'google_gemini',
    this.mcpServers = const [],
    this.usageTotals = const {'promptTokens': 0, 'completionTokens': 0, 'requests': 0},
  });

  final bool loading;
  final List<AiProviderConfig> providers;
  final String activeProviderId;
  final List<McpServerConfig> mcpServers;
  final Map<String, int> usageTotals;

  AiProviderConfig get activeProvider {
    for (final p in providers) {
      if (p.id == activeProviderId) return p;
    }
    return providers.isNotEmpty
        ? providers.first
        : ProviderCatalog.builtInProviders.first;
  }

  ProvidersState copyWith({
    bool? loading,
    List<AiProviderConfig>? providers,
    String? activeProviderId,
    List<McpServerConfig>? mcpServers,
    Map<String, int>? usageTotals,
  }) {
    return ProvidersState(
      loading: loading ?? this.loading,
      providers: providers ?? this.providers,
      activeProviderId: activeProviderId ?? this.activeProviderId,
      mcpServers: mcpServers ?? this.mcpServers,
      usageTotals: usageTotals ?? this.usageTotals,
    );
  }
}

class ProvidersNotifier extends Notifier<ProvidersState> {
  @override
  ProvidersState build() {
    Future.microtask(load);
    return const ProvidersState();
  }

  DatabaseService get _db => ref.read(databaseServiceProvider);
  CredentialVault get _vault => ref.read(credentialVaultProvider);
  LlmClient get _llm => ref.read(llmClientProvider);
  McpClient get _mcp => ref.read(mcpClientProvider);

  Future<void> load() async {
    final saved = await _db.loadSavedProviderConfigs();
    final savedMap = {for (final s in saved) s.id: s};

    final merged = <AiProviderConfig>[];
    for (final builtIn in ProviderCatalog.builtInProviders) {
      final override = savedMap.remove(builtIn.id);
      final hasKey = await _vault.hasProviderKey(builtIn.id);
      if (override != null) {
        merged.add(
          builtIn.copyWith(
            baseUrl: override.baseUrl,
            discoveredModels: override.discoveredModels,
            selectedModel: override.selectedModel.isNotEmpty
                ? override.selectedModel
                : builtIn.selectedModel,
            supportsStreaming: override.supportsStreaming,
            supportsToolCalling: override.supportsToolCalling,
            hasKey: hasKey,
          ),
        );
      } else {
        merged.add(builtIn.copyWith(hasKey: hasKey));
      }
    }

    for (final custom in savedMap.values) {
      final hasKey = await _vault.hasProviderKey(custom.id);
      merged.add(custom.copyWith(hasKey: hasKey));
    }

    final mcpRaw = await _db.loadMcpServers();
    final mcpList = <McpServerConfig>[];
    for (final s in mcpRaw) {
      final hasToken = await _vault.hasMcpToken(s.id);
      mcpList.add(s.copyWith(hasToken: hasToken));
    }

    final prefs = await SharedPreferences.getInstance();
    final activeId = prefs.getString('cp_active_provider') ?? 'google_gemini';
    final usage = await _db.loadUsageTotals();

    state = ProvidersState(
      loading: false,
      providers: merged,
      activeProviderId: activeId,
      mcpServers: mcpList,
      usageTotals: usage,
    );
  }

  Future<void> setActiveProvider(String providerId, {String? model}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cp_active_provider', providerId);

    var updatedProviders = state.providers;
    if (model != null && model.isNotEmpty) {
      updatedProviders = state.providers.map((p) {
        if (p.id == providerId) {
          final updated = p.copyWith(selectedModel: model);
          _db.upsertProviderConfig(updated);
          return updated;
        }
        return p;
      }).toList();
    }

    state = state.copyWith(
      providers: updatedProviders,
      activeProviderId: providerId,
    );
  }

  Future<({bool ok, String message})> saveAndTestProvider({
    required AiProviderConfig config,
    required String apiKey,
  }) async {
    if (apiKey.trim().isNotEmpty) {
      await _vault.saveProviderKey(config.id, apiKey);
    }
    final hasKey = await _vault.hasProviderKey(config.id);
    final effectiveKey = await _vault.getProviderKey(config.id);
    final updated = config.copyWith(hasKey: hasKey);
    await _db.upsertProviderConfig(updated);

    final exists = state.providers.any((p) => p.id == updated.id);
    final list = exists
        ? state.providers.map((p) => p.id == updated.id ? updated : p).toList()
        : [updated, ...state.providers];
    state = state.copyWith(providers: list);

    return _llm.testConnection(provider: updated, apiKey: effectiveKey);
  }

  Future<List<String>> discoverModels(AiProviderConfig config) async {
    final key = await _vault.getProviderKey(config.id);
    final models = await _llm.discoverModels(provider: config, apiKey: key);
    final updated = config.copyWith(
      discoveredModels: models,
      selectedModel: config.selectedModel.isNotEmpty
          ? config.selectedModel
          : (models.isNotEmpty ? models.first : ''),
    );
    await _db.upsertProviderConfig(updated);
    state = state.copyWith(
      providers: state.providers
          .map((p) => p.id == updated.id ? updated : p)
          .toList(),
    );
    return models;
  }

  Future<void> deleteCustomProvider(String providerId) async {
    await _db.deleteCustomProvider(providerId);
    await _vault.deleteProviderKey(providerId);
    state = state.copyWith(
      providers: state.providers.where((p) => p.id != providerId).toList(),
    );
  }

  Future<void> saveMcpServer(McpServerConfig server, String? token) async {
    if (token != null) {
      await _vault.saveMcpToken(server.id, token);
    }
    final hasToken = await _vault.hasMcpToken(server.id);
    final updated = server.copyWith(hasToken: hasToken);
    await _db.upsertMcpServer(updated);
    final exists = state.mcpServers.any((s) => s.id == updated.id);
    final list = exists
        ? state.mcpServers.map((s) => s.id == updated.id ? updated : s).toList()
        : [...state.mcpServers, updated];
    state = state.copyWith(mcpServers: list);
  }

  Future<List<McpToolDef>> discoverMcpTools(McpServerConfig server) async {
    final token = await _vault.getMcpToken(server.id);
    final tools = await _mcp.discoverTools(server: server, bearerToken: token);
    final updated = server.copyWith(tools: tools);
    await _db.upsertMcpServer(updated);
    state = state.copyWith(
      mcpServers: state.mcpServers
          .map((s) => s.id == updated.id ? updated : s)
          .toList(),
    );
    return tools;
  }

  Future<void> deleteMcpServer(String id) async {
    await _db.deleteMcpServer(id);
    await _vault.deleteMcpToken(id);
    state = state.copyWith(
      mcpServers: state.mcpServers.where((s) => s.id != id).toList(),
    );
  }

  Future<void> refreshUsage() async {
    final usage = await _db.loadUsageTotals();
    state = state.copyWith(usageTotals: usage);
  }
}

final providersProvider = NotifierProvider<ProvidersNotifier, ProvidersState>(
  ProvidersNotifier.new,
);

// Agent Session & Runtime State
class AgentSessionState {
  const AgentSessionState({
    this.sessionId = '',
    this.messages = const [],
    this.todos = const [],
    this.mode = ExecutionMode.build,
    this.telemetry = const TaskDetailsTelemetry(),
    this.activityLogs = const [],
    this.queuedPrompts = const [],
    this.pendingApproval,
  });

  final String sessionId;
  final List<ChatMessage> messages;
  final List<PlanTodo> todos;
  final ExecutionMode mode;
  final TaskDetailsTelemetry telemetry;
  final List<ActivityLogEntry> activityLogs;
  final List<String> queuedPrompts;
  final PendingApprovalRequest? pendingApproval;

  AgentSessionState copyWith({
    String? sessionId,
    List<ChatMessage>? messages,
    List<PlanTodo>? todos,
    ExecutionMode? mode,
    TaskDetailsTelemetry? telemetry,
    List<ActivityLogEntry>? activityLogs,
    List<String>? queuedPrompts,
    PendingApprovalRequest? pendingApproval,
    bool clearPendingApproval = false,
  }) {
    return AgentSessionState(
      sessionId: sessionId ?? this.sessionId,
      messages: messages ?? this.messages,
      todos: todos ?? this.todos,
      mode: mode ?? this.mode,
      telemetry: telemetry ?? this.telemetry,
      activityLogs: activityLogs ?? this.activityLogs,
      queuedPrompts: queuedPrompts ?? this.queuedPrompts,
      pendingApproval: clearPendingApproval
          ? null
          : (pendingApproval ?? this.pendingApproval),
    );
  }
}

class AgentSessionNotifier extends Notifier<AgentSessionState> {
  bool _cancelRequested = false;
  Completer<bool>? _approvalCompleter;

  @override
  AgentSessionState build() => const AgentSessionState();

  DatabaseService get _db => ref.read(databaseServiceProvider);
  CredentialVault get _vault => ref.read(credentialVaultProvider);
  AgentRuntime get _runtime => ref.read(agentRuntimeProvider);

  Future<void> loadSession(String sessionId) async {
    final sessions = await _db.loadSessions();
    final session = sessions.where((s) => s.id == sessionId).firstOrNull;
    final msgs = await _db.loadMessages(sessionId);
    state = state.copyWith(
      sessionId: sessionId,
      messages: msgs,
      todos: session?.todos ?? const [],
      mode: session?.mode ?? ExecutionMode.build,
      telemetry: const TaskDetailsTelemetry(),
    );
  }

  void setMode(ExecutionMode mode) {
    state = state.copyWith(mode: mode);
    final active = ref.read(workspaceProvider).activeSession;
    if (active != null) {
      final updated = active.copyWith(mode: mode, updatedAt: DateTime.now());
      _db.upsertSession(updated);
      ref.read(workspaceProvider.notifier).updateSessionInCache(updated);
    }
  }

  void stopRun() {
    _cancelRequested = true;
    _approvalCompleter?.complete(false);
    _approvalCompleter = null;
  }

  void resolveApproval(bool approved) {
    _approvalCompleter?.complete(approved);
    _approvalCompleter = null;
    state = state.copyWith(clearPendingApproval: true);
  }

  void addActivityLog(ActivityLogEntry entry) {
    final next = [entry, ...state.activityLogs];
    state = state.copyWith(
      activityLogs: next.length > 200 ? next.sublist(0, 200) : next,
    );
  }

  Future<void> sendPrompt(
    String rawPrompt, {
    List<Attachment> attachments = const [],
  }) async {
    final prompt = rawPrompt.trim();
    if (prompt.isEmpty && attachments.isEmpty) return;

    if (state.telemetry.isRunning) {
      state = state.copyWith(
        queuedPrompts: [...state.queuedPrompts, prompt],
      );
      return;
    }

    final workspace = ref.read(workspaceProvider);
    final project = workspace.activeProject;
    final session = workspace.activeSession;
    if (project == null || session == null) return;

    final providerState = ref.read(providersProvider);
    final activeProvider = providerState.activeProvider;
    final apiKey = await _vault.getProviderKey(activeProvider.id);

    final userMsg = ChatMessage(
      id: _uuid.v4(),
      sessionId: session.id,
      role: MessageRole.user,
      content: prompt,
      createdAt: DateTime.now(),
      attachments: attachments,
    );

    final assistantId = _uuid.v4();
    final assistantPlaceholder = ChatMessage(
      id: assistantId,
      sessionId: session.id,
      role: MessageRole.assistant,
      content: '',
      createdAt: DateTime.now(),
      status: MessageStatus.running,
    );

    final historyBefore = List<ChatMessage>.from(state.messages);
    state = state.copyWith(
      messages: [...historyBefore, userMsg, assistantPlaceholder],
    );
    await _db.upsertMessage(userMsg);
    await _db.upsertMessage(assistantPlaceholder);

    _cancelRequested = false;
    final streamedCards = <FileCardAction>[];

    final mcpTokens = <String, String>{};
    for (final s in providerState.mcpServers) {
      final tok = await _vault.getMcpToken(s.id);
      if (tok != null) mcpTokens[s.id] = tok;
    }

    final settings = ref.read(appSettingsProvider);

    final result = await _runtime.run(
      projectId: project.id,
      projectName: project.name,
      projectRoot: project.rootPath,
      mode: state.mode,
      provider: activeProvider,
      apiKey: apiKey,
      history: historyBefore,
      initialTodos: state.todos,
      userPrompt: prompt,
      attachments: attachments,
      mcpServers: providerState.mcpServers,
      mcpTokens: mcpTokens,
      compactionThreshold: settings.compactionThreshold,
      autoVerify: settings.autoVerify,
      customInstructions: settings.customInstructions,
      callbacks: AgentRunCallbacks(
        onTelemetry: (t) {
          state = state.copyWith(telemetry: t);
        },
        onAssistantDelta: (content, thinking) {
          state = state.copyWith(
            messages: state.messages.map((m) {
              if (m.id == assistantId) {
                return m.copyWith(content: content, thinking: thinking);
              }
              return m;
            }).toList(),
          );
        },
        onTodosUpdated: (todos) {
          state = state.copyWith(todos: todos);
          final updatedSess = session.copyWith(
            todos: todos,
            updatedAt: DateTime.now(),
          );
          _db.upsertSession(updatedSess);
          ref.read(workspaceProvider.notifier).updateSessionInCache(updatedSess);
        },
        onFileCard: (card) {
          streamedCards.add(card);
          state = state.copyWith(
            messages: state.messages.map((m) {
              if (m.id == assistantId) {
                return m.copyWith(fileCards: List.from(streamedCards));
              }
              return m;
            }).toList(),
          );
        },
        onActivityLog: addActivityLog,
        onRequestApproval: (req) async {
          _approvalCompleter = Completer<bool>();
          state = state.copyWith(pendingApproval: req);
          return _approvalCompleter!.future;
        },
        isCancelled: () => _cancelRequested,
      ),
    );

    final finalAssistant = ChatMessage(
      id: assistantId,
      sessionId: session.id,
      role: MessageRole.assistant,
      content: result.finalText.isEmpty && result.status == MessageStatus.done
          ? 'Done.'
          : result.finalText,
      createdAt: assistantPlaceholder.createdAt,
      status: result.status,
      thinking: result.thinking.isEmpty ? null : result.thinking,
      fileCards: result.fileCards,
      errorDetail: result.errorDetail,
    );

    state = state.copyWith(
      messages: state.messages
          .map((m) => m.id == assistantId ? finalAssistant : m)
          .toList(),
      clearPendingApproval: true,
    );
    await _db.upsertMessage(finalAssistant);
    await ref.read(workspaceProvider.notifier).refreshFiles();
    await ref.read(providersProvider.notifier).refreshUsage();

    if (state.queuedPrompts.isNotEmpty && !_cancelRequested) {
      final nextPrompt = state.queuedPrompts.first;
      state = state.copyWith(
        queuedPrompts: state.queuedPrompts.sublist(1),
      );
      await sendPrompt(nextPrompt);
    }
  }

  Future<void> clearChat() async {
    final sessionId = state.sessionId;
    if (sessionId.isEmpty) return;
    await _db.clearSessionMessages(sessionId);
    state = state.copyWith(messages: const [], todos: const []);
  }

  Future<void> rollbackBackup(String backupId) async {
    final backup = await _db.getBackupById(backupId);
    final proj = ref.read(workspaceProvider).activeProject;
    if (backup == null || proj == null) return;
    await ref.read(sandboxedFsProvider).writeFileAtomic(
          projectId: proj.id,
          projectRoot: proj.rootPath,
          relativePath: backup.relativePath,
          content: backup.previousContent,
          reason: 'Restore backup ${backup.id.substring(0, 6)}',
        );
    await ref.read(workspaceProvider.notifier).refreshFiles();
  }

  Future<String> computeCurrentDiff(String relativePath, String backupId) async {
    final backup = await _db.getBackupById(backupId);
    if (backup == null) return '';
    return SurgicalEditEngine.buildUnifiedDiff(
      before: backup.previousContent,
      after: backup.newContent,
      filePath: relativePath,
    ).diff;
  }
}

final agentSessionProvider =
    NotifierProvider<AgentSessionNotifier, AgentSessionState>(
  AgentSessionNotifier.new,
);

// Interactive Shell Output State
class ShellLine {
  const ShellLine({required this.text, this.isCommand = false, this.isError = false});
  final String text;
  final bool isCommand;
  final bool isError;
}

class TerminalShellNotifier extends Notifier<List<ShellLine>> {
  @override
  List<ShellLine> build() => const [
        ShellLine(
          text: 'CodePulse Workspace Shell — type "commands" to see 17 built-in tools.',
        ),
      ];

  Future<void> run(String command) async {
    final trimmed = command.trim();
    if (trimmed.isEmpty) return;
    if (trimmed == 'clear') {
      state = const [];
      return;
    }

    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;

    state = [...state, ShellLine(text: '\$ $trimmed', isCommand: true)];
    final result = await ref
        .read(shellExecutorProvider)
        .execute(projectRoot: proj.rootPath, rawCommand: trimmed);

    if (result.output.isNotEmpty) {
      state = [
        ...state,
        ShellLine(text: result.output, isError: result.exitCode != 0),
      ];
    }
  }
}

final terminalShellProvider =
    NotifierProvider<TerminalShellNotifier, List<ShellLine>>(
  TerminalShellNotifier.new,
);
