import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/storage/credential_vault.dart';
import '../core/storage/database_service.dart';
import '../core/storage/sandboxed_fs.dart';
import '../core/theme/app_theme.dart';
import '../models/agent_models.dart';
import '../models/feature_models.dart';
import '../models/project_models.dart';
import '../models/provider_models.dart';
import '../services/agent_runtime.dart';
import '../services/app_update_service.dart';
import '../services/bridge_client.dart';
import '../services/cli_agents_service.dart';
import '../services/context_builder.dart';
import '../services/git_service.dart';
import '../services/github_service.dart';
import '../services/linux_env_service.dart';
import '../services/llm_client.dart';
import '../services/local_engine_service.dart';
import '../services/mcp_client.dart';
import '../services/memory_service.dart';
import '../services/mini_app_manager.dart';
import '../services/network_inspector.dart';
import '../services/prompt_expander.dart';
import '../services/provider_catalog.dart';
import '../services/shell_executor.dart';
import '../services/skills_manager.dart';
import '../services/surgical_edit_engine.dart';
import '../services/tmux_service.dart';

const _uuid = Uuid();

// Core singletons
final databaseServiceProvider = Provider<DatabaseService>(
  (ref) => DatabaseService(),
);
final credentialVaultProvider = Provider<CredentialVault>(
  (ref) => CredentialVault(),
);
final networkInspectorProvider = Provider<NetworkInspectorService>(
  (ref) => NetworkInspectorService(),
);
final sandboxedFsProvider = Provider<SandboxedFileSystem>(
  (ref) => SandboxedFileSystem(db: ref.watch(databaseServiceProvider)),
);
final memoryServiceProvider = Provider<MemoryService>(
  (ref) => MemoryService(
    db: ref.watch(databaseServiceProvider),
    fs: ref.watch(sandboxedFsProvider),
  ),
);
final shellExecutorProvider = Provider<ShellExecutor>(
  (ref) => ShellExecutor(fs: ref.watch(sandboxedFsProvider)),
);
final contextBuilderProvider = Provider<ContextBuilder>(
  (ref) => ContextBuilder(fs: ref.watch(sandboxedFsProvider)),
);
final llmClientProvider = Provider<LlmClient>(
  (ref) => LlmClient(inspector: ref.watch(networkInspectorProvider)),
);
final mcpClientProvider = Provider<McpClient>(
  (ref) => McpClient(inspector: ref.watch(networkInspectorProvider)),
);
final bridgeClientProvider = Provider<BridgeClient>(
  (ref) => BridgeClient(inspector: ref.watch(networkInspectorProvider)),
);
final githubServiceProvider = Provider<GitHubService>(
  (ref) => GitHubService(inspector: ref.watch(networkInspectorProvider)),
);
final localEngineServiceProvider = Provider<LocalEngineService>(
  (ref) => LocalEngineService(),
);
final linuxEnvServiceProvider = Provider<LinuxEnvService>(
  (ref) => LinuxEnvService(),
);
final cliAgentsServiceProvider = Provider<CliAgentsService>(
  (ref) => CliAgentsService(inspector: ref.watch(networkInspectorProvider)),
);
final miniAppManagerProvider = Provider<MiniAppManager>(
  (ref) => MiniAppManager(),
);
final skillsManagerProvider = Provider<SkillsManager>(
  (ref) => SkillsManager(inspector: ref.watch(networkInspectorProvider)),
);
final appUpdateServiceProvider = Provider<AppUpdateService>(
  (ref) => AppUpdateService(),
);
final gitServiceProvider = Provider<GitService>((ref) => GitService());
final tmuxServiceProvider = Provider<TmuxService>((ref) => TmuxService());
final agentRuntimeProvider = Provider<AgentRuntime>(
  (ref) => AgentRuntime(
    fs: ref.watch(sandboxedFsProvider),
    db: ref.watch(databaseServiceProvider),
    shell: ref.watch(shellExecutorProvider),
    contextBuilder: ref.watch(contextBuilderProvider),
    llm: ref.watch(llmClientProvider),
    mcp: ref.watch(mcpClientProvider),
    memory: ref.watch(memoryServiceProvider),
    skills: ref.watch(skillsManagerProvider),
    git: ref.watch(gitServiceProvider),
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
    this.customThemes = const [],
    this.autoCheckUpdates = true,
    this.betaUpdates = false,
    this.updateCheckIntervalHours = 12,
    this.lastUpdateCheckMs = 0,
    this.networkInspectorEnabled = true,
    this.editorFontSize = 13.5,
    this.groupByWorkspace = true,
    this.showArchivedChats = false,
    this.onboardingCompleted = false,
    this.bootstrapGateDeferred = false,
    this.settingsLoaded = false,
  });

  final double compactionThreshold;
  final bool autoVerify;
  final ExecutionMode defaultMode;
  final bool biometricLock;
  final String customInstructions;
  final ThemeMode themeMode;
  final String darkThemeId;
  final String lightThemeId;
  final List<AntiGemThemePreset> customThemes;
  final bool autoCheckUpdates;
  final bool betaUpdates;
  final int updateCheckIntervalHours;
  final int lastUpdateCheckMs;
  final bool networkInspectorEnabled;
  final double editorFontSize;
  final bool groupByWorkspace;
  final bool showArchivedChats;
  final bool onboardingCompleted;
  final bool bootstrapGateDeferred;
  final bool settingsLoaded;

  AppSettingsState copyWith({
    double? compactionThreshold,
    bool? autoVerify,
    ExecutionMode? defaultMode,
    bool? biometricLock,
    String? customInstructions,
    ThemeMode? themeMode,
    String? darkThemeId,
    String? lightThemeId,
    List<AntiGemThemePreset>? customThemes,
    bool? autoCheckUpdates,
    bool? betaUpdates,
    int? updateCheckIntervalHours,
    int? lastUpdateCheckMs,
    bool? networkInspectorEnabled,
    double? editorFontSize,
    bool? groupByWorkspace,
    bool? showArchivedChats,
    bool? onboardingCompleted,
    bool? bootstrapGateDeferred,
    bool? settingsLoaded,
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
      customThemes: customThemes ?? this.customThemes,
      autoCheckUpdates: autoCheckUpdates ?? this.autoCheckUpdates,
      betaUpdates: betaUpdates ?? this.betaUpdates,
      updateCheckIntervalHours:
          updateCheckIntervalHours ?? this.updateCheckIntervalHours,
      lastUpdateCheckMs: lastUpdateCheckMs ?? this.lastUpdateCheckMs,
      networkInspectorEnabled:
          networkInspectorEnabled ?? this.networkInspectorEnabled,
      editorFontSize: editorFontSize ?? this.editorFontSize,
      groupByWorkspace: groupByWorkspace ?? this.groupByWorkspace,
      showArchivedChats: showArchivedChats ?? this.showArchivedChats,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
      bootstrapGateDeferred:
          bootstrapGateDeferred ?? this.bootstrapGateDeferred,
      settingsLoaded: settingsLoaded ?? this.settingsLoaded,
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
    final customThemes = AppTheme.decodeCustomThemesList(
      prefs.getString('cp_custom_themes'),
    );
    final netEnabled = prefs.getBool('cp_network_inspector') ?? true;
    ref.read(networkInspectorProvider).setEnabled(netEnabled);

    state = AppSettingsState(
      compactionThreshold: prefs.getDouble('cp_compaction') ?? 0.60,
      autoVerify: prefs.getBool('cp_auto_verify') ?? true,
      defaultMode: ExecutionMode.fromId(prefs.getString('cp_default_mode')),
      biometricLock: prefs.getBool('cp_biometric_lock') ?? false,
      customInstructions: prefs.getString('cp_instructions') ?? '',
      themeMode: themeMode,
      darkThemeId: prefs.getString('cp_dark_theme') ?? 'graphite',
      lightThemeId: prefs.getString('cp_light_theme') ?? 'porcelain',
      customThemes: customThemes,
      autoCheckUpdates: prefs.getBool('cp_auto_check_updates') ?? true,
      betaUpdates: prefs.getBool('cp_beta_updates') ?? false,
      updateCheckIntervalHours: prefs.getInt('cp_update_interval_h') ?? 12,
      lastUpdateCheckMs: prefs.getInt('cp_last_update_check_ms') ?? 0,
      networkInspectorEnabled: netEnabled,
      editorFontSize: (prefs.getDouble('cp_editor_font_size') ?? 13.5).clamp(
        9.0,
        28.0,
      ),
      groupByWorkspace: prefs.getBool('cp_group_by_workspace') ?? true,
      showArchivedChats: prefs.getBool('cp_show_archived_chats') ?? false,
      onboardingCompleted: prefs.getBool('cp_onboarding_completed') ?? false,
      bootstrapGateDeferred:
          prefs.getBool('cp_bootstrap_gate_deferred') ?? false,
      settingsLoaded: true,
    );
  }

  Future<void> setOnboardingCompleted(bool val) async {
    state = state.copyWith(onboardingCompleted: val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cp_onboarding_completed', val);
  }

  Future<void> setBootstrapGateDeferred(bool val) async {
    state = state.copyWith(bootstrapGateDeferred: val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cp_bootstrap_gate_deferred', val);
  }

  Future<void> setNetworkInspectorEnabled(bool val) async {
    state = state.copyWith(networkInspectorEnabled: val);
    ref.read(networkInspectorProvider).setEnabled(val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cp_network_inspector', val);
  }

  Future<void> setEditorFontSize(double size) async {
    final clamped = size.clamp(9.0, 28.0).toDouble();
    state = state.copyWith(editorFontSize: clamped);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('cp_editor_font_size', clamped);
  }

  Future<void> setGroupByWorkspace(bool val) async {
    state = state.copyWith(groupByWorkspace: val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cp_group_by_workspace', val);
  }

  Future<void> setShowArchivedChats(bool val) async {
    state = state.copyWith(showArchivedChats: val);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('cp_show_archived_chats', val);
  }

  Future<void> saveCustomTheme(AntiGemThemePreset theme) async {
    final filtered = state.customThemes.where((t) => t.id != theme.id).toList();
    final updated = [...filtered, theme];
    state = state.copyWith(customThemes: updated);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'cp_custom_themes',
      AppTheme.encodeCustomThemesList(updated),
    );
    await setThemePreset(theme.id, isDark: theme.isDark);
    await setThemeMode(theme.isDark ? ThemeMode.dark : ThemeMode.light);
  }

  Future<void> deleteCustomTheme(String id) async {
    final updated = state.customThemes.where((t) => t.id != id).toList();
    var nextDark = state.darkThemeId == id ? 'graphite' : state.darkThemeId;
    var nextLight = state.lightThemeId == id ? 'porcelain' : state.lightThemeId;
    state = state.copyWith(
      customThemes: updated,
      darkThemeId: nextDark,
      lightThemeId: nextLight,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'cp_custom_themes',
      AppTheme.encodeCustomThemesList(updated),
    );
    await prefs.setString('cp_dark_theme', nextDark);
    await prefs.setString('cp_light_theme', nextLight);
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
    bool stripZipTopDir = false,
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
      await _fs.importZipBytes(
        projectRoot: projRoot,
        zipBytes: zipBytes,
        stripSingleTopDir: stripZipTopDir,
      );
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
    bool stripZipTopDir = false,
  }) async {
    final proj = await _createProjectInternal(
      name: name,
      template: template,
      description: description,
      zipBytes: zipBytes,
      stripZipTopDir: stripZipTopDir,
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
    final updatedMap = Map<String, List<AgentSession>>.from(
      state.sessionsByProject,
    );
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

  Future<void> selectProjectAndSession(
    String projectId, {
    String? sessionId,
  }) async {
    final sessions = state.sessionsByProject[projectId] ?? const [];
    final targetSessionId =
        sessionId ?? (sessions.isNotEmpty ? sessions.first.id : null);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cp_active_project', projectId);

    state = state.copyWith(
      activeProjectId: projectId,
      activeSessionId: targetSessionId,
    );
    await refreshFiles();
    if (targetSessionId != null) {
      await ref
          .read(agentSessionProvider.notifier)
          .loadSession(targetSessionId);
    }
  }

  void toggleProjectExpanded(String projectId) {
    state = state.copyWith(
      projects: state.projects
          .map(
            (proj) => proj.id == projectId
                ? proj.copyWith(isExpanded: !proj.isExpanded)
                : proj,
          )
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
    final updatedMap = Map<String, List<AgentSession>>.from(
      state.sessionsByProject,
    );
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
    final updatedMap = Map<String, List<AgentSession>>.from(
      state.sessionsByProject,
    );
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
    await ref
        .read(agentSessionProvider.notifier)
        .loadSession(remaining.first.id);
  }

  Future<void> deleteProject(String projectId) async {
    await _db.deleteProject(projectId);
    final remaining = state.projects.where((p) => p.id != projectId).toList();
    final updatedMap = Map<String, List<AgentSession>>.from(
      state.sessionsByProject,
    )..remove(projectId);
    state = state.copyWith(projects: remaining, sessionsByProject: updatedMap);
    if (remaining.isEmpty) {
      await initialize();
    } else if (state.activeProjectId == projectId) {
      await selectProjectAndSession(remaining.first.id);
    }
  }

  Future<void> refreshFiles({String relativeDir = ''}) async {
    final proj = state.activeProject;
    if (proj == null) return;
    final entries = await _fs.listDirectory(
      proj.rootPath,
      relativeDir: relativeDir,
    );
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
    final updatedMap = Map<String, List<AgentSession>>.from(
      state.sessionsByProject,
    );
    final list = (updatedMap[session.projectId] ?? const [])
        .map((s) => s.id == session.id ? session : s)
        .toList();
    updatedMap[session.projectId] = list;
    state = state.copyWith(sessionsByProject: updatedMap);
  }

  Future<void> togglePinSession(String projectId, String sessionId) async {
    final list = state.sessionsByProject[projectId] ?? const [];
    final target = list.where((s) => s.id == sessionId).firstOrNull;
    if (target == null) return;
    final updated = target.copyWith(isPinned: !target.isPinned);
    await _db.upsertSession(updated);
    updateSessionInCache(updated);
  }

  Future<void> toggleArchiveSession(String projectId, String sessionId) async {
    final list = state.sessionsByProject[projectId] ?? const [];
    final target = list.where((s) => s.id == sessionId).firstOrNull;
    if (target == null) return;
    final updated = target.copyWith(isArchived: !target.isArchived);
    await _db.upsertSession(updated);
    updateSessionInCache(updated);
  }

  Future<void> renameSession(
    String projectId,
    String sessionId,
    String newTitle,
  ) async {
    final clean = newTitle.trim();
    if (clean.isEmpty) return;
    final list = state.sessionsByProject[projectId] ?? const [];
    final target = list.where((s) => s.id == sessionId).firstOrNull;
    if (target == null) return;
    final updated = target.copyWith(title: clean, updatedAt: DateTime.now());
    await _db.upsertSession(updated);
    updateSessionInCache(updated);
  }

  Future<void> updateSessionCustomPrompt(
    String projectId,
    String sessionId,
    String customPrompt,
  ) async {
    final list = state.sessionsByProject[projectId] ?? const [];
    final target = list.where((s) => s.id == sessionId).firstOrNull;
    if (target == null) return;
    final updated = target.copyWith(
      customSystemPrompt: customPrompt.trim(),
      updatedAt: DateTime.now(),
    );
    await _db.upsertSession(updated);
    updateSessionInCache(updated);
  }

  Future<AgentSession?> forkSession(
    String projectId,
    String sourceSessionId, {
    int? upToMessageIndex,
  }) async {
    final list = state.sessionsByProject[projectId] ?? const [];
    final source = list.where((s) => s.id == sourceSessionId).firstOrNull;
    if (source == null) return null;

    final msgs = await _db.loadMessages(sourceSessionId);
    final slice =
        (upToMessageIndex != null &&
            upToMessageIndex >= 0 &&
            upToMessageIndex < msgs.length)
        ? msgs.sublist(0, upToMessageIndex + 1)
        : msgs;

    final newId = _uuid.v4();
    final now = DateTime.now();
    final forked = AgentSession(
      id: newId,
      projectId: projectId,
      title: '${source.title} (Fork)',
      createdAt: now,
      updatedAt: now,
      todos: source.todos,
      mode: source.mode,
      parentSessionId: source.id,
      customSystemPrompt: source.customSystemPrompt,
    );
    await _db.upsertSession(forked);

    for (final m in slice) {
      await _db.upsertMessage(
        ChatMessage(
          id: _uuid.v4(),
          sessionId: newId,
          role: m.role,
          content: m.content,
          createdAt: m.createdAt,
          status: m.status,
          thinking: m.thinking,
          attachments: m.attachments,
          fileCards: m.fileCards,
          errorDetail: m.errorDetail,
          toolName: m.toolName,
        ),
      );
    }

    final updatedMap = Map<String, List<AgentSession>>.from(
      state.sessionsByProject,
    );
    updatedMap[projectId] = [forked, ...list];
    state = state.copyWith(
      sessionsByProject: updatedMap,
      activeProjectId: projectId,
      activeSessionId: forked.id,
    );
    await ref.read(agentSessionProvider.notifier).loadSession(forked.id);
    return forked;
  }

  Future<String?> exportSessionJson(String sessionId) async {
    final sessions = await _db.loadSessions();
    final sess = sessions.where((s) => s.id == sessionId).firstOrNull;
    if (sess == null) return null;
    final msgs = await _db.loadMessages(sessionId);
    return ChatExportCodec.encodeSession(session: sess, messages: msgs);
  }

  Future<AgentSession> importSessionJson(
    String projectId,
    String rawJson,
  ) async {
    final decoded = ChatExportCodec.decodeSession(rawJson);
    final now = DateTime.now();
    final newId = _uuid.v4();
    final session = AgentSession(
      id: newId,
      projectId: projectId,
      title: decoded.title,
      createdAt: now,
      updatedAt: now,
      todos: decoded.todos,
      mode: decoded.mode,
      customSystemPrompt: decoded.customSystemPrompt,
    );
    await _db.upsertSession(session);

    for (var i = 0; i < decoded.rawMessages.length; i++) {
      final rm = decoded.rawMessages[i];
      final role = MessageRole.values.firstWhere(
        (r) => r.name == (rm['role'] as String?),
        orElse: () => MessageRole.user,
      );
      final status = MessageStatus.values.firstWhere(
        (s) => s.name == (rm['status'] as String?),
        orElse: () => MessageStatus.done,
      );
      final createdAtMs =
          (rm['created_at'] as num?)?.toInt() ?? now.millisecondsSinceEpoch + i;
      await _db.upsertMessage(
        ChatMessage(
          id: _uuid.v4(),
          sessionId: newId,
          role: role,
          content: (rm['content'] as String?) ?? '',
          createdAt: DateTime.fromMillisecondsSinceEpoch(createdAtMs),
          status: status,
          thinking: rm['thinking'] as String?,
        ),
      );
    }

    final list = state.sessionsByProject[projectId] ?? const [];
    final updatedMap = Map<String, List<AgentSession>>.from(
      state.sessionsByProject,
    );
    updatedMap[projectId] = [session, ...list];
    state = state.copyWith(
      sessionsByProject: updatedMap,
      activeProjectId: projectId,
      activeSessionId: session.id,
    );
    await ref.read(agentSessionProvider.notifier).loadSession(session.id);
    return session;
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
    this.usageTotals = const {
      'promptTokens': 0,
      'completionTokens': 0,
      'requests': 0,
    },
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
  Future<void> Function()? _activeCliStopper;

  @override
  AgentSessionState build() => const AgentSessionState();

  DatabaseService get _db => ref.read(databaseServiceProvider);
  CredentialVault get _vault => ref.read(credentialVaultProvider);
  AgentRuntime get _runtime => ref.read(agentRuntimeProvider);
  SandboxedFileSystem get _fs => ref.read(sandboxedFsProvider);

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
    final stopper = _activeCliStopper;
    _activeCliStopper = null;
    if (stopper != null) {
      unawaited(stopper());
    }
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
      state = state.copyWith(queuedPrompts: [...state.queuedPrompts, prompt]);
      return;
    }

    final workspace = ref.read(workspaceProvider);
    final project = workspace.activeProject;
    final session = workspace.activeSession;
    if (project == null || session == null) return;

    final providerState = ref.read(providersProvider);
    final activeProvider = providerState.activeProvider;
    final apiKey = await _vault.getProviderKey(activeProvider.id);

    final expansion = PromptExpander.expand(prompt);
    if (expansion.suggestedMode != null &&
        expansion.suggestedMode != state.mode) {
      setMode(expansion.suggestedMode!);
    }
    if (expansion.memoryToSave != null) {
      await ref
          .read(memoryProvider.notifier)
          .addMemory(
            scope: MemoryScope.project,
            projectId: project.id,
            title: 'User Rule (/remember)',
            content: expansion.memoryToSave!,
          );
    }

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
    final activeAgent = ref.read(cliAgentsProvider).activeAgent;

    if (activeAgent != CliAgentKind.api) {
      await _runViaCliAgent(
        agent: activeAgent,
        projectId: project.id,
        projectRoot: project.rootPath,
        sessionId: session.id,
        assistantId: assistantId,
        assistantCreatedAt: assistantPlaceholder.createdAt,
        prompt: expansion.expandedPrompt,
      );
      if (state.queuedPrompts.isNotEmpty && !_cancelRequested) {
        final nextPrompt = state.queuedPrompts.first;
        state = state.copyWith(queuedPrompts: state.queuedPrompts.sublist(1));
        await sendPrompt(nextPrompt);
      }
      return;
    }

    final result = await _runtime.run(
      projectId: project.id,
      projectName: project.name,
      projectRoot: project.rootPath,
      mode: state.mode,
      provider: activeProvider,
      apiKey: apiKey,
      history: historyBefore,
      initialTodos: state.todos,
      userPrompt: expansion.expandedPrompt,
      attachments: attachments,
      mcpServers: providerState.mcpServers,
      mcpTokens: mcpTokens,
      compactionThreshold: expansion.requestCompaction
          ? 0.15
          : settings.compactionThreshold,
      autoVerify: settings.autoVerify,
      customInstructions: settings.customInstructions,
      sessionCustomPrompt: session.customSystemPrompt,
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
          ref
              .read(workspaceProvider.notifier)
              .updateSessionInCache(updatedSess);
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
      state = state.copyWith(queuedPrompts: state.queuedPrompts.sublist(1));
      await sendPrompt(nextPrompt);
    }
  }

  Future<Map<String, String>> _snapshotWorkspaceFiles(
    String projectRoot,
  ) async {
    final out = <String, String>{};
    try {
      final files = await _fs.listAllFiles(projectRoot);
      for (final rel in files.take(120)) {
        if (rel.startsWith('.codepulse/') ||
            rel.startsWith('.git/') ||
            rel.startsWith('node_modules/')) {
          continue;
        }
        try {
          final text = await _fs.readFile(projectRoot, rel);
          if (text.length <= 250000) out[rel] = text;
        } catch (_) {}
      }
    } catch (_) {}
    return out;
  }

  Future<List<FileCardAction>> _buildCliFileCards(
    String projectRoot,
    Map<String, String> before,
  ) async {
    final after = await _snapshotWorkspaceFiles(projectRoot);
    final cards = <FileCardAction>[];
    for (final entry in after.entries) {
      final prev = before[entry.key];
      if (prev == entry.value) continue;
      final diffInfo = SurgicalEditEngine.buildUnifiedDiff(
        before: prev ?? '',
        after: entry.value,
        filePath: entry.key,
      );
      cards.add(
        FileCardAction(
          relativePath: entry.key,
          operation: prev == null ? 'Created' : 'Edited',
          addedLines: diffInfo.added,
          removedLines: diffInfo.removed,
          unifiedDiff: diffInfo.diff,
        ),
      );
      if (cards.length >= 12) break;
    }
    return cards;
  }

  void _applyCliStreamUpdate(String assistantId, CliStreamUpdate u) {
    final touched = List<String>.from(state.telemetry.touchedFiles);
    if (u.touchedFile != null &&
        u.touchedFile!.isNotEmpty &&
        !touched.contains(u.touchedFile)) {
      touched.add(u.touchedFile!);
    }
    final steps = List<String>.from(state.telemetry.recentSteps);
    if (u.toolTitle != null && u.toolTitle!.isNotEmpty) {
      final stepLabel = u.toolDetail != null && u.toolDetail!.isNotEmpty
          ? '${u.toolTitle}: ${u.toolDetail}'
          : u.toolTitle!;
      steps.add(stepLabel);
      if (steps.length > 20) steps.removeAt(0);
      addActivityLog(
        ActivityLogEntry(
          id: _uuid.v4(),
          timestamp: DateTime.now(),
          category: u.toolCategory ?? 'TOOL',
          title: u.toolTitle!,
          detail: u.toolDetail ?? '',
          isError: u.isError,
        ),
      );
    }

    state = state.copyWith(
      todos: u.todos ?? state.todos,
      messages: (u.text == null && u.thinking == null)
          ? state.messages
          : state.messages
                .map(
                  (m) => m.id == assistantId
                      ? m.copyWith(
                          content: u.text ?? m.content,
                          thinking: u.thinking ?? m.thinking,
                        )
                      : m,
                )
                .toList(),
      telemetry: state.telemetry.copyWith(
        phase: u.phase ?? state.telemetry.phase,
        touchedFiles: touched,
        recentSteps: steps,
        streamingFile: u.streamingFile ?? state.telemetry.streamingFile,
      ),
    );
  }

  Future<void> _runViaCliAgent({
    required CliAgentKind agent,
    required String projectId,
    required String projectRoot,
    required String sessionId,
    required String assistantId,
    required DateTime assistantCreatedAt,
    required String prompt,
  }) async {
    _cancelRequested = false;
    state = state.copyWith(
      telemetry: state.telemetry.copyWith(
        isRunning: true,
        phase: 'Running ${agent.title}…',
        touchedFiles: const [],
        recentSteps: const [],
        clearStreamingFile: true,
      ),
    );
    addActivityLog(
      ActivityLogEntry(
        id: _uuid.v4(),
        timestamp: DateTime.now(),
        category: agent.id.toUpperCase(),
        title: 'Running ${agent.title}',
        detail: prompt,
      ),
    );

    final beforeSnapshot = await _snapshotWorkspaceFiles(projectRoot);
    final liveThinking = StringBuffer();

    try {
      final engine = await ref
          .read(cliAgentsProvider.notifier)
          .ensureBridgeReady(workspaceDir: projectRoot, requiredAgent: agent);
      if (!engine.running) {
        throw Exception(
          engine.error ?? 'Local Go IDE Engine is not running on this device. Start it from CLI Agents & OAuth Manager.',
        );
      }

      final svc = ref.read(cliAgentsServiceProvider);
      void handleUpdate(CliStreamUpdate u) {
        if (u.thinking != null && u.thinking!.isNotEmpty) {
          liveThinking.clear();
          liveThinking.write(u.thinking);
        }
        _applyCliStreamUpdate(assistantId, u);
      }

      late final CliPromptResult res;
      switch (agent) {
        case CliAgentKind.claude:
          res = await svc.sendClaudePrompt(
            baseUrl: engine.baseUrl,
            headerName: engine.headerName,
            cwd: projectRoot,
            prompt: prompt,
            onUpdate: handleUpdate,
            onRegisterStop: (stop) => _activeCliStopper = stop,
          );
        case CliAgentKind.opencode:
          await svc.startOpenCode(engine.baseUrl, engine.headerName);
          res = await svc.sendOpenCodePrompt(
            baseUrl: engine.baseUrl,
            headerName: engine.headerName,
            cwd: projectRoot,
            prompt: prompt,
            onUpdate: handleUpdate,
            onRegisterStop: (stop) => _activeCliStopper = stop,
          );
        case CliAgentKind.codex:
          await svc.startCodex(engine.baseUrl, engine.headerName);
          res = await svc.sendCodexPrompt(
            baseUrl: engine.baseUrl,
            headerName: engine.headerName,
            cwd: projectRoot,
            prompt: prompt,
            onUpdate: handleUpdate,
            onRegisterStop: (stop) => _activeCliStopper = stop,
          );
        case CliAgentKind.agy:
          final status = await svc.fetchStatus(
            engine.baseUrl,
            engine.headerName,
            CliAgentKind.agy,
          );
          if (!status.installed) {
            throw Exception(
              'agy CLI is not installed yet. Open CLI Agents & OAuth Manager to install it inside Termux.',
            );
          }
          res = CliPromptResult(
            text:
                'AGY Hub status verified (${status.version.isEmpty ? "installed" : status.version}). '
                'Account: ${status.accountLabel.isEmpty ? "Not signed in — open CLI Agents Manager to log in" : status.accountLabel}.',
          );
        case CliAgentKind.api:
          res = const CliPromptResult(text: '');
      }

      final fileCards = await _buildCliFileCards(projectRoot, beforeSnapshot);
      final thinkingText = res.thinking.isNotEmpty
          ? res.thinking
          : liveThinking.toString();
      final finalMsg = ChatMessage(
        id: assistantId,
        sessionId: sessionId,
        role: MessageRole.assistant,
        content: res.text.trim().isEmpty ? 'Done.' : res.text,
        createdAt: assistantCreatedAt,
        status: _cancelRequested ? MessageStatus.blocked : MessageStatus.done,
        thinking: thinkingText.isEmpty ? null : thinkingText,
        fileCards: fileCards,
      );
      state = state.copyWith(
        messages: state.messages
            .map((m) => m.id == assistantId ? finalMsg : m)
            .toList(),
        telemetry: state.telemetry.copyWith(
          isRunning: false,
          phase: _cancelRequested ? 'Stopped' : 'Idle',
          clearStreamingFile: true,
        ),
        clearPendingApproval: true,
      );
      await _db.upsertMessage(finalMsg);
      await ref.read(workspaceProvider.notifier).refreshFiles();
    } catch (e) {
      final errText = e.toString().replaceFirst('Exception: ', '');
      final errMsg = ChatMessage(
        id: assistantId,
        sessionId: sessionId,
        role: MessageRole.assistant,
        content: 'CLI Agent (${agent.title}) failed: $errText',
        createdAt: assistantCreatedAt,
        status: MessageStatus.failed,
        thinking: liveThinking.isEmpty ? null : liveThinking.toString(),
        errorDetail: errText,
      );
      addActivityLog(
        ActivityLogEntry(
          id: _uuid.v4(),
          timestamp: DateTime.now(),
          category: agent.id.toUpperCase(),
          title: '${agent.title} error',
          detail: errText,
          isError: true,
        ),
      );
      state = state.copyWith(
        messages: state.messages
            .map((m) => m.id == assistantId ? errMsg : m)
            .toList(),
        telemetry: state.telemetry.copyWith(
          isRunning: false,
          phase: 'Error',
          clearStreamingFile: true,
        ),
        clearPendingApproval: true,
      );
      await _db.upsertMessage(errMsg);
    } finally {
      _activeCliStopper = null;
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
    await ref
        .read(sandboxedFsProvider)
        .writeFileAtomic(
          projectId: proj.id,
          projectRoot: proj.rootPath,
          relativePath: backup.relativePath,
          content: backup.previousContent,
          reason: 'Restore backup ${backup.id.substring(0, 6)}',
        );
    await ref.read(workspaceProvider.notifier).refreshFiles();
  }

  Future<String> computeCurrentDiff(
    String relativePath,
    String backupId,
  ) async {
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
  const ShellLine({
    required this.text,
    this.isCommand = false,
    this.isError = false,
  });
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

// Notes & To-Do State
class NotesNotifier extends Notifier<List<NoteItem>> {
  @override
  List<NoteItem> build() {
    Future.microtask(refresh);
    return const [];
  }

  DatabaseService get _db => ref.read(databaseServiceProvider);

  Future<void> refresh() async {
    state = await _db.loadNotes();
  }

  Future<NoteItem> saveNote({
    String? existingId,
    required String title,
    required String content,
    String? projectId,
    bool isPinned = false,
    List<NoteTodoItem> todos = const [],
  }) async {
    final now = DateTime.now();
    final existing = existingId == null
        ? null
        : state.where((n) => n.id == existingId).firstOrNull;
    final item = NoteItem(
      id: existingId ?? _uuid.v4(),
      title: title.trim().isEmpty ? 'Untitled Note' : title.trim(),
      content: content,
      projectId: projectId,
      isPinned: isPinned,
      todos: todos,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
    await _db.upsertNote(item);
    await refresh();
    return item;
  }

  Future<void> togglePin(NoteItem note) async {
    final updated = note.copyWith(
      isPinned: !note.isPinned,
      updatedAt: DateTime.now(),
    );
    await _db.upsertNote(updated);
    await refresh();
  }

  Future<void> toggleTodo(NoteItem note, String todoId) async {
    final nextTodos = note.todos
        .map((t) => t.id == todoId ? t.copyWith(done: !t.done) : t)
        .toList();
    final updated = note.copyWith(todos: nextTodos, updatedAt: DateTime.now());
    await _db.upsertNote(updated);
    await refresh();
  }

  Future<void> deleteNote(String id) async {
    await _db.deleteNote(id);
    await refresh();
  }
}

final notesProvider = NotifierProvider<NotesNotifier, List<NoteItem>>(
  NotesNotifier.new,
);

// Agent Memory State (Global + Project Markdown)
class MemoryNotifier extends Notifier<List<MemoryEntry>> {
  @override
  List<MemoryEntry> build() {
    final activeProjId = ref.watch(
      workspaceProvider.select((w) => w.activeProjectId),
    );
    Future.microtask(() => refresh(projectId: activeProjId));
    return const [];
  }

  MemoryService get _service => ref.read(memoryServiceProvider);

  Future<void> refresh({String? projectId}) async {
    final pid = projectId ?? ref.read(workspaceProvider).activeProjectId;
    state = await _service.loadMemories(projectId: pid);
  }

  Future<void> addMemory({
    required MemoryScope scope,
    String? projectId,
    required String title,
    required String content,
    String? existingId,
  }) async {
    final proj = ref.read(workspaceProvider).activeProject;
    await _service.saveMemory(
      scope: scope,
      projectId: projectId ?? proj?.id,
      projectRoot: proj?.rootPath,
      title: title,
      content: content,
      existingId: existingId,
    );
    await refresh(projectId: proj?.id);
  }

  Future<void> deleteMemory(String id) async {
    final proj = ref.read(workspaceProvider).activeProject;
    await _service.deleteMemory(
      id,
      projectId: proj?.id,
      projectRoot: proj?.rootPath,
    );
    await refresh(projectId: proj?.id);
  }
}

final memoryProvider = NotifierProvider<MemoryNotifier, List<MemoryEntry>>(
  MemoryNotifier.new,
);

// Workspace Checkpoints / Snapshots State
class CheckpointsNotifier extends Notifier<List<WorkspaceSnapshot>> {
  @override
  List<WorkspaceSnapshot> build() {
    final activeProjId = ref.watch(
      workspaceProvider.select((w) => w.activeProjectId),
    );
    if (activeProjId != null) {
      Future.microtask(() => refresh(activeProjId));
    }
    return const [];
  }

  DatabaseService get _db => ref.read(databaseServiceProvider);
  SandboxedFileSystem get _fs => ref.read(sandboxedFsProvider);

  Future<void> refresh(String projectId) async {
    state = await _db.loadSnapshots(projectId);
  }

  Future<WorkspaceSnapshot?> createCheckpoint({required String label}) async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return null;
    final files = await _fs.listAllFiles(proj.rootPath);
    final filesContent = <String, String>{};
    for (final rel in files) {
      if (rel.startsWith('.codepulse/')) continue;
      try {
        final content = await _fs.readFile(proj.rootPath, rel);
        if (content.length <= 250000) {
          filesContent[rel] = content;
        }
      } catch (_) {}
    }
    final snap = WorkspaceSnapshot(
      id: _uuid.v4(),
      projectId: proj.id,
      label: label.trim().isEmpty ? 'Checkpoint' : label.trim(),
      filesCount: filesContent.length,
      filesContent: filesContent,
      createdAt: DateTime.now(),
    );
    await _db.insertSnapshot(snap);
    await refresh(proj.id);
    return snap;
  }

  Future<int> restoreCheckpoint(WorkspaceSnapshot snapshot) async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return 0;
    var restored = 0;
    for (final entry in snapshot.filesContent.entries) {
      await _fs.writeFileAtomic(
        projectId: proj.id,
        projectRoot: proj.rootPath,
        relativePath: entry.key,
        content: entry.value,
        reason: 'Restore checkpoint: ${snapshot.label}',
      );
      restored++;
    }
    await ref.read(workspaceProvider.notifier).refreshFiles();
    return restored;
  }

  Future<void> deleteCheckpoint(String id) async {
    final proj = ref.read(workspaceProvider).activeProject;
    await _db.deleteSnapshot(id);
    if (proj != null) await refresh(proj.id);
  }
}

final checkpointsProvider =
    NotifierProvider<CheckpointsNotifier, List<WorkspaceSnapshot>>(
      CheckpointsNotifier.new,
    );

// AntiGem Go Bridge & Remote Server Profiles
class BridgeState {
  const BridgeState({
    this.profiles = const [],
    this.testing = false,
    this.lastHealthMessage,
  });

  final List<BridgeProfile> profiles;
  final bool testing;
  final String? lastHealthMessage;

  BridgeProfile? get activeProfile {
    for (final p in profiles) {
      if (p.isActive) return p;
    }
    return profiles.isEmpty ? null : profiles.first;
  }

  BridgeState copyWith({
    List<BridgeProfile>? profiles,
    bool? testing,
    String? lastHealthMessage,
  }) => BridgeState(
    profiles: profiles ?? this.profiles,
    testing: testing ?? this.testing,
    lastHealthMessage: lastHealthMessage ?? this.lastHealthMessage,
  );
}

class BridgeNotifier extends Notifier<BridgeState> {
  @override
  BridgeState build() {
    Future.microtask(refresh);
    return const BridgeState();
  }

  DatabaseService get _db => ref.read(databaseServiceProvider);
  CredentialVault get _vault => ref.read(credentialVaultProvider);
  BridgeClient get _client => ref.read(bridgeClientProvider);

  Future<void> refresh() async {
    var profiles = await _db.loadBridgeProfiles();
    if (profiles.isEmpty) {
      final def = BridgeProfile(
        id: 'local_agy_bridge',
        name: 'Local Go IDE Server',
        baseUrl: 'http://127.0.0.1:41925',
        mode: 'bridge',
        isActive: true,
        lastStatus: 'Ready to test',
      );
      await _db.upsertBridgeProfile(def);
      profiles = [def];
    }
    final hydrated = <BridgeProfile>[];
    for (final p in profiles) {
      final hasKey = await _vault.hasBridgeKey(p.id);
      hydrated.add(p.copyWith(hasKey: hasKey));
    }
    state = state.copyWith(profiles: hydrated);
  }

  Future<void> saveProfile(BridgeProfile profile, {String? apiKey}) async {
    if (profile.isActive) {
      for (final existing in state.profiles) {
        if (existing.id != profile.id && existing.isActive) {
          await _db.upsertBridgeProfile(existing.copyWith(isActive: false));
        }
      }
    }
    await _db.upsertBridgeProfile(profile);
    if (apiKey != null) {
      await _vault.saveBridgeKey(profile.id, apiKey);
    }
    await refresh();
  }

  Future<void> setActive(String id) async {
    for (final p in state.profiles) {
      await _db.upsertBridgeProfile(p.copyWith(isActive: p.id == id));
    }
    await refresh();
  }

  Future<void> deleteProfile(String id) async {
    await _db.deleteBridgeProfile(id);
    await _vault.deleteBridgeKey(id);
    await refresh();
  }

  Future<BridgeHealthResult> testProfile(BridgeProfile profile) async {
    state = state.copyWith(testing: true);
    final key = await _vault.getBridgeKey(profile.id);
    final res = await _client.checkHealth(
      baseUrl: profile.baseUrl,
      apiKey: key,
    );
    final updated = profile.copyWith(lastStatus: res.message);
    await _db.upsertBridgeProfile(updated);
    await refresh();
    state = state.copyWith(testing: false, lastHealthMessage: res.message);
    return res;
  }
}

final bridgeProvider = NotifierProvider<BridgeNotifier, BridgeState>(
  BridgeNotifier.new,
);

// Standalone Mini-Apps Engine State
class MiniAppsNotifier extends Notifier<List<MiniAppManifest>> {
  @override
  List<MiniAppManifest> build() {
    Future.microtask(refresh);
    return const [];
  }

  MiniAppManager get _mgr => ref.read(miniAppManagerProvider);

  Future<void> refresh() async {
    state = await _mgr.discoverAll();
  }

  Future<MiniAppManifest> createStarter(String name) async {
    final created = await _mgr.createStarterMiniApp(name: name);
    await refresh();
    return created;
  }

  Future<MiniAppManifest?> installActiveProject() async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return null;
    final installed = await _mgr.installFromProject(
      projectRoot: proj.rootPath,
      name: proj.name,
      description: proj.description.isEmpty
          ? 'Installed from workspace ${proj.name}'
          : proj.description,
    );
    await refresh();
    return installed;
  }

  Future<void> updatePermissions(String id, Set<String> granted) async {
    await _mgr.saveGrantedPermissions(id, granted);
    await refresh();
  }

  Future<void> clearData(String id) async {
    await _mgr.clearAppData(id);
  }

  Future<void> deleteApp(MiniAppManifest app) async {
    await _mgr.deleteMiniApp(app.id, app.folderPath);
    await refresh();
  }
}

final miniAppsProvider =
    NotifierProvider<MiniAppsNotifier, List<MiniAppManifest>>(
      MiniAppsNotifier.new,
    );

// Built-in Android Go IDE Server Supervisor State
class LocalEngineUiState {
  const LocalEngineUiState({
    this.status = const LocalEngineStatus(),
    this.busy = false,
    this.probeResult,
  });

  final LocalEngineStatus status;
  final bool busy;
  final BridgeHealthResult? probeResult;

  LocalEngineUiState copyWith({
    LocalEngineStatus? status,
    bool? busy,
    BridgeHealthResult? probeResult,
  }) => LocalEngineUiState(
    status: status ?? this.status,
    busy: busy ?? this.busy,
    probeResult: probeResult ?? this.probeResult,
  );
}

class LocalEngineNotifier extends Notifier<LocalEngineUiState> {
  @override
  LocalEngineUiState build() {
    Future.microtask(initialize);
    return const LocalEngineUiState();
  }

  LocalEngineService get _svc => ref.read(localEngineServiceProvider);
  BridgeClient get _client => ref.read(bridgeClientProvider);

  Future<void> initialize() async {
    final s = await _svc.getStatus();
    state = state.copyWith(status: s);
    if (s.bundled && !s.running) {
      await start();
    }
  }

  Future<void> refresh() async {
    final s = await _svc.getStatus();
    state = state.copyWith(status: s);
  }

  Future<void> start({int port = 41925}) async {
    state = state.copyWith(busy: true);
    final proj = ref.read(workspaceProvider).activeProject;
    final s = await _svc.startEngine(port: port, workspaceDir: proj?.rootPath);
    state = state.copyWith(status: s, busy: false);
    if (s.running) {
      await Future.delayed(const Duration(milliseconds: 450));
      await probeApi();
    }
  }

  Future<void> stop() async {
    state = state.copyWith(busy: true);
    final s = await _svc.stopEngine();
    state = state.copyWith(status: s, busy: false);
  }

  Future<void> restart() async {
    await stop();
    await Future.delayed(const Duration(milliseconds: 300));
    await start(port: state.status.port);
  }

  Future<BridgeHealthResult> probeApi() async {
    final st = await _svc.getStatus();
    final res = await _client.checkHealth(
      baseUrl: st.baseUrl,
      customHeaderName: st.headerName,
    );
    final refreshed = await _svc.getStatus();
    state = state.copyWith(status: refreshed, probeResult: res);
    return res;
  }
}

final localEngineProvider =
    NotifierProvider<LocalEngineNotifier, LocalEngineUiState>(
      LocalEngineNotifier.new,
    );

// GitHub & Source Control State
class GitHubState {
  const GitHubState({
    this.hasToken = false,
    this.loading = false,
    this.account,
    this.repos = const [],
    this.searchResults = const [],
    this.localChanges = const [],
    this.baselineLabel,
    this.error,
  });

  final bool hasToken;
  final bool loading;
  final GitHubAccount? account;
  final List<GitHubRepo> repos;
  final List<GitHubRepo> searchResults;
  final List<WorkspaceFileChange> localChanges;
  final String? baselineLabel;
  final String? error;

  GitHubState copyWith({
    bool? hasToken,
    bool? loading,
    GitHubAccount? account,
    bool clearAccount = false,
    List<GitHubRepo>? repos,
    List<GitHubRepo>? searchResults,
    List<WorkspaceFileChange>? localChanges,
    String? baselineLabel,
    String? error,
    bool clearError = false,
  }) => GitHubState(
    hasToken: hasToken ?? this.hasToken,
    loading: loading ?? this.loading,
    account: clearAccount ? null : (account ?? this.account),
    repos: repos ?? this.repos,
    searchResults: searchResults ?? this.searchResults,
    localChanges: localChanges ?? this.localChanges,
    baselineLabel: baselineLabel ?? this.baselineLabel,
    error: clearError ? null : (error ?? this.error),
  );
}

class GitHubNotifier extends Notifier<GitHubState> {
  @override
  GitHubState build() {
    Future.microtask(initialize);
    return const GitHubState();
  }

  CredentialVault get _vault => ref.read(credentialVaultProvider);
  GitHubService get _gh => ref.read(githubServiceProvider);
  SandboxedFileSystem get _fs => ref.read(sandboxedFsProvider);
  DatabaseService get _db => ref.read(databaseServiceProvider);

  Future<void> initialize() async {
    final has = await _vault.hasGithubToken();
    state = state.copyWith(hasToken: has);
    await refreshLocalChanges();
    if (has) {
      await refreshAccountAndRepos();
    }
  }

  Future<void> saveTokenAndConnect(String token) async {
    await _vault.saveGithubToken(token);
    final has = await _vault.hasGithubToken();
    state = state.copyWith(hasToken: has, clearError: true);
    if (has) {
      await refreshAccountAndRepos();
    } else {
      state = state.copyWith(clearAccount: true, repos: const []);
    }
  }

  Future<void> signOut() async {
    await _vault.deleteGithubToken();
    state = state.copyWith(
      hasToken: false,
      clearAccount: true,
      repos: const [],
      clearError: true,
    );
  }

  Future<void> refreshAccountAndRepos() async {
    final token = await _vault.getGithubToken();
    if (token == null || token.trim().isEmpty) return;
    state = state.copyWith(loading: true, clearError: true);
    try {
      final account = await _gh.fetchAccount(token);
      final repos = await _gh.listRepos(token);
      state = state.copyWith(loading: false, account: account, repos: repos);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<void> searchPublic(String query) async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final token = await _vault.getGithubToken();
      final results = await _gh.searchRepositories(query, token: token);
      state = state.copyWith(loading: false, searchResults: results);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<String> cloneRepository({
    required String repoInput,
    String branch = '',
  }) async {
    final fullName = GitHubService.parseOwnerRepo(repoInput);
    if (fullName == null) {
      throw Exception('Enter a valid owner/repo or GitHub URL.');
    }
    state = state.copyWith(loading: true, clearError: true);
    try {
      final token = await _vault.getGithubToken();
      final zipBytes = await _gh.downloadRepoZipball(
        fullName: fullName,
        branch: branch,
        token: token,
      );
      final repoName = fullName.split('/').last;
      await ref
          .read(workspaceProvider.notifier)
          .createProject(
            name: repoName,
            template: ProjectTemplate.zipImport,
            description: 'Cloned from github.com/$fullName',
            zipBytes: zipBytes,
            stripZipTopDir: true,
          );
      await refreshLocalChanges();
      state = state.copyWith(loading: false);
      return fullName;
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
      rethrow;
    }
  }

  Future<GitHubRepo> createRepo({
    required String name,
    String description = '',
    bool isPrivate = true,
  }) async {
    final token = await _vault.getGithubToken();
    if (token == null || token.trim().isEmpty) {
      throw Exception('Sign in with a GitHub PAT first.');
    }
    final created = await _gh.createRepository(
      token: token,
      name: name,
      description: description,
      isPrivate: isPrivate,
    );
    await refreshAccountAndRepos();
    return created;
  }

  Future<({int pushed, List<String> errors})> pushActiveWorkspace({
    required String fullName,
    required String branch,
    required String commitMessage,
  }) async {
    final token = await _vault.getGithubToken();
    if (token == null || token.trim().isEmpty) {
      throw Exception('Sign in with a GitHub PAT first.');
    }
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) throw Exception('No active project');

    final files = await _fs.listAllFiles(proj.rootPath);
    final payloadMap = <String, String>{};
    for (final rel in files) {
      if (rel.startsWith('.codepulse/')) continue;
      try {
        payloadMap[rel] = await _fs.readFile(proj.rootPath, rel);
      } catch (_) {}
    }

    state = state.copyWith(loading: true, clearError: true);
    try {
      final res = await _gh.pushWorkspaceFiles(
        token: token,
        fullName: fullName,
        branch: branch,
        commitMessage: commitMessage,
        files: payloadMap,
      );
      state = state.copyWith(loading: false);
      return res;
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
      rethrow;
    }
  }

  Future<void> refreshLocalChanges() async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) {
      state = state.copyWith(localChanges: const [], baselineLabel: null);
      return;
    }
    final files = await _fs.listAllFiles(proj.rootPath);
    final currentMap = <String, String>{};
    for (final rel in files) {
      if (rel.startsWith('.codepulse/')) continue;
      try {
        currentMap[rel] = await _fs.readFile(proj.rootPath, rel);
      } catch (_) {}
    }
    final snaps = await _db.loadSnapshots(proj.id);
    final latest = snaps.isEmpty ? null : snaps.first;
    final baseline = latest?.filesContent ?? const <String, String>{};
    final changes = GitHubService.computeChangesAgainstSnapshot(
      currentFiles: currentMap,
      baselineFiles: baseline,
    );
    state = state.copyWith(
      localChanges: changes,
      baselineLabel: latest?.label ?? 'Initial Empty Baseline',
    );
  }
}

final githubProvider = NotifierProvider<GitHubNotifier, GitHubState>(
  GitHubNotifier.new,
);

// Agent Skills & SKILL.md Workflows State
class SkillsState {
  const SkillsState({this.skills = const [], this.loading = false, this.error});

  final List<AgentSkill> skills;
  final bool loading;
  final String? error;

  SkillsState copyWith({
    List<AgentSkill>? skills,
    bool? loading,
    String? error,
    bool clearError = false,
  }) => SkillsState(
    skills: skills ?? this.skills,
    loading: loading ?? this.loading,
    error: clearError ? null : (error ?? this.error),
  );
}

class SkillsNotifier extends Notifier<SkillsState> {
  @override
  SkillsState build() {
    Future.microtask(refresh);
    return const SkillsState();
  }

  SkillsManager get _mgr => ref.read(skillsManagerProvider);
  CredentialVault get _vault => ref.read(credentialVaultProvider);

  Future<void> refresh() async {
    state = state.copyWith(loading: true, clearError: true);
    try {
      final list = await _mgr.loadAll();
      state = state.copyWith(loading: false, skills: list);
    } catch (e) {
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<void> toggleEnabled(AgentSkill skill, bool enabled) async {
    await _mgr.setEnabled(skill.id, enabled);
    await refresh();
  }

  Future<AgentSkill> saveSkill({
    String? existingId,
    required String name,
    required String description,
    required String instructions,
    bool enabled = true,
  }) async {
    final saved = await _mgr.saveSkill(
      existingId: existingId,
      name: name,
      description: description,
      instructions: instructions,
      enabled: enabled,
    );
    await refresh();
    return saved;
  }

  Future<void> deleteSkill(String id) async {
    await _mgr.deleteSkill(id);
    await refresh();
  }

  Future<List<RepoDiscoveredSkill>> inspectGithubRepo(String repoInput) async {
    final token = await _vault.getGithubToken();
    return _mgr.discoverRepoSkills(repoInput: repoInput, githubToken: token);
  }

  Future<AgentSkill> installFromGithub(RepoDiscoveredSkill item) async {
    final token = await _vault.getGithubToken();
    final installed = await _mgr.installDiscoveredSkill(
      item,
      githubToken: token,
    );
    await refresh();
    return installed;
  }
}

final skillsProvider = NotifierProvider<SkillsNotifier, SkillsState>(
  SkillsNotifier.new,
);

// Termux / Linux Bootstrap Environment Manager State
class LinuxEnvState {
  const LinuxEnvState({
    this.status = const LinuxEnvStatus(),
    this.selectedSource = BootstrapSourceType.fullGithub,
    this.loading = false,
    this.initialLoaded = false,
  });

  final LinuxEnvStatus status;
  final BootstrapSourceType selectedSource;
  final bool loading;
  final bool initialLoaded;

  LinuxEnvState copyWith({
    LinuxEnvStatus? status,
    BootstrapSourceType? selectedSource,
    bool? loading,
    bool? initialLoaded,
  }) => LinuxEnvState(
    status: status ?? this.status,
    selectedSource: selectedSource ?? this.selectedSource,
    loading: loading ?? this.loading,
    initialLoaded: initialLoaded ?? this.initialLoaded,
  );
}

class LinuxEnvNotifier extends Notifier<LinuxEnvState> {
  StreamSubscription<LinuxEnvStatus>? _sub;
  bool _bridgeSyncedForInstall = false;

  @override
  LinuxEnvState build() {
    _sub?.cancel();
    _sub = _service.watchEvents().listen((snapshot) {
      final becameInstalled =
          !state.status.installed &&
          snapshot.installed &&
          snapshot.phase == EnvInstallerPhase.success;
      state = state.copyWith(
        status: snapshot,
        loading: false,
        initialLoaded: true,
      );
      if (becameInstalled && !_bridgeSyncedForInstall) {
        _bridgeSyncedForInstall = true;
        Future.microtask(_onBootstrapReady);
      }
    });
    ref.onDispose(() {
      _sub?.cancel();
      _sub = null;
    });
    Future.microtask(refresh);
    return const LinuxEnvState();
  }

  LinuxEnvService get _service => ref.read(linuxEnvServiceProvider);

  Future<void> _onBootstrapReady() async {
    await ref
        .read(appSettingsProvider.notifier)
        .setBootstrapGateDeferred(false);
    final engine = ref.read(cliAgentsProvider).engineStatus;
    if (engine.running) {
      await ref
          .read(cliAgentsProvider.notifier)
          .ensureBridgeReady(restart: true);
    }
    await ref.read(cliAgentsProvider.notifier).refreshAll();
  }

  void selectSource(BootstrapSourceType source) {
    state = state.copyWith(selectedSource: source);
  }

  Future<void> refresh() async {
    state = state.copyWith(loading: true);
    final status = await _service.getStatus();
    state = state.copyWith(status: status, loading: false, initialLoaded: true);
  }

  Future<bool> startInstall({
    BootstrapSourceType? sourceType,
    String? customUrl,
    String? localPath,
  }) async {
    _bridgeSyncedForInstall = false;
    final targetSource = sourceType ?? state.selectedSource;
    final ok = await _service.startInstall(
      sourceType: targetSource,
      customUrl: customUrl,
      localPath: localPath,
    );
    await refresh();
    return ok;
  }

  Future<void> cancelInstall() async {
    await _service.cancelInstall();
    await refresh();
  }

  Future<void> resetEnvironment({required bool wipeHome}) async {
    _bridgeSyncedForInstall = false;
    state = state.copyWith(loading: true);
    final updated = await _service.resetEnvironment(wipeHome: wipeHome);
    state = state.copyWith(status: updated ?? state.status, loading: false);
  }

  Future<void> clearLogs() async {
    await _service.clearLogs();
    await refresh();
  }
}

final linuxEnvProvider = NotifierProvider<LinuxEnvNotifier, LinuxEnvState>(
  LinuxEnvNotifier.new,
);

class NativeShellLine {
  const NativeShellLine({
    required this.text,
    this.isCommand = false,
    this.isError = false,
  });

  final String text;
  final bool isCommand;
  final bool isError;
}

class NativeShellNotifier extends Notifier<List<NativeShellLine>> {
  @override
  List<NativeShellLine> build() => const [
    NativeShellLine(
      text: 'Native Termux/Linux Shell ready. Run commands inside \$PREFIX/bin/bash or sh.',
    ),
  ];

  bool _running = false;
  bool get isRunning => _running;

  Future<void> run(String rawCommand) async {
    final trimmed = rawCommand.trim();
    if (trimmed.isEmpty) return;
    if (trimmed == 'clear') {
      state = const [];
      return;
    }

    final activeProj = ref.read(workspaceProvider).activeProject;
    state = [...state, NativeShellLine(text: '\$ $trimmed', isCommand: true)];
    _running = true;
    try {
      final res = await ref
          .read(linuxEnvServiceProvider)
          .executeCommand(
            command: trimmed,
            workingDir: activeProj?.rootPath,
            timeoutSeconds: 45,
          );
      final outText = res.output.isEmpty ? '(no output)' : res.output;
      state = [
        ...state,
        NativeShellLine(
          text:
              '$outText\n[${res.shellUsed} · exit ${res.exitCode} · ${res.durationMs}ms]',
          isError: res.exitCode != 0,
        ),
      ];
    } finally {
      _running = false;
    }
  }
}

final nativeShellProvider =
    NotifierProvider<NativeShellNotifier, List<NativeShellLine>>(
      NativeShellNotifier.new,
    );

// Persistent tmux-backed PTY terminal session
class TmuxTerminalState {
  const TmuxTerminalState({
    this.available,
    this.installing = false,
    this.busy = false,
    this.pane = '',
    this.session,
    this.message,
  });

  /// null = not checked yet, true/false = tmux found / missing.
  final bool? available;
  final bool installing;
  final bool busy;
  final String pane;
  final String? session;
  final String? message;

  TmuxTerminalState copyWith({
    bool? available,
    bool? installing,
    bool? busy,
    String? pane,
    String? session,
    String? message,
    bool clearMessage = false,
  }) => TmuxTerminalState(
    available: available ?? this.available,
    installing: installing ?? this.installing,
    busy: busy ?? this.busy,
    pane: pane ?? this.pane,
    session: session ?? this.session,
    message: clearMessage ? null : (message ?? this.message),
  );
}

class TmuxTerminalNotifier extends Notifier<TmuxTerminalState> {
  String? _bootstrappedFor;

  @override
  TmuxTerminalState build() {
    Future.microtask(() => _bootstrap());
    return const TmuxTerminalState();
  }

  TmuxService get _service => ref.read(tmuxServiceProvider);

  String? get _projectRoot => ref.read(workspaceProvider).activeProject?.rootPath;
  String? get _projectId => ref.read(workspaceProvider).activeProject?.id;

  Future<void> _bootstrap() async {
    final projectId = _projectId;
    final root = _projectRoot;
    if (projectId == null || root == null) return;
    if (_bootstrappedFor == projectId) return;
    _bootstrappedFor = projectId;

    final available = await _service.isAvailable(root);
    state = state.copyWith(available: available);
    if (!available) return;

    final session = TmuxService.sessionNameFor(projectId);
    final ensured = await _service.ensureSession(root, sessionName: session);
    if (ensured.isError) {
      state = state.copyWith(message: ensured.output);
      return;
    }
    state = state.copyWith(session: session, clearMessage: true);
    await refreshPane();
  }

  Future<void> refresh() async {
    _bootstrappedFor = null;
    state = const TmuxTerminalState();
    await _bootstrap();
  }

  Future<void> install() async {
    final root = _projectRoot;
    if (root == null || state.installing) return;
    state = state.copyWith(installing: true, clearMessage: true);
    final res = await _service.install(root);
    state = state.copyWith(installing: false);
    if (res.isError) {
      state = state.copyWith(message: res.output);
      return;
    }
    _bootstrappedFor = null;
    await _bootstrap();
  }

  Future<void> refreshPane() async {
    final root = _projectRoot;
    final session = state.session;
    if (root == null || session == null) return;
    final res = await _service.capturePane(root, sessionName: session);
    if (res.isError) {
      state = state.copyWith(message: res.output);
      return;
    }
    state = state.copyWith(pane: res.output, clearMessage: true);
  }

  Future<void> send(String text) async {
    final root = _projectRoot;
    final session = state.session;
    if (root == null || session == null || text.trim().isEmpty) return;
    state = state.copyWith(busy: true, clearMessage: true);
    final res = await _service.sendText(
      root,
      sessionName: session,
      text: text,
    );
    if (res.isError) {
      state = state.copyWith(busy: false, message: res.output);
      return;
    }
    // Give the shell a moment to render before capturing.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    state = state.copyWith(busy: false);
    await refreshPane();
  }

  Future<void> sendKey(String key) async {
    final root = _projectRoot;
    final session = state.session;
    if (root == null || session == null) return;
    final res = await _service.sendKey(
      root,
      sessionName: session,
      key: key,
    );
    if (res.isError) {
      state = state.copyWith(message: res.output);
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await refreshPane();
  }

  Future<void> restartSession() async {
    final root = _projectRoot;
    final session = state.session;
    if (root == null || session == null) return;
    state = state.copyWith(busy: true, clearMessage: true);
    await _service.killSession(root, sessionName: session);
    final ensured = await _service.ensureSession(root, sessionName: session);
    state = state.copyWith(busy: false);
    if (ensured.isError) {
      state = state.copyWith(message: ensured.output);
      return;
    }
    await refreshPane();
  }
}

final tmuxTerminalProvider =
    NotifierProvider<TmuxTerminalNotifier, TmuxTerminalState>(
      TmuxTerminalNotifier.new,
    );

// CLI Agents & OAuth Manager State (CLI-First: Claude Code, OpenCode, Codex, AGY + API Engine)
class CliAgentsState {
  const CliAgentsState({
    this.activeAgent = CliAgentKind.claude,
    this.enabledCliAgents = const {
      CliAgentKind.claude,
      CliAgentKind.opencode,
      CliAgentKind.codex,
    },
    this.engineStatus = const LocalEngineStatus(),
    this.statuses = const {},
    this.openCodeProviders = const [],
    this.agyAccounts = const [],
    this.claudeLogin,
    this.loading = false,
  });

  final CliAgentKind activeAgent;
  final Set<CliAgentKind> enabledCliAgents;
  final LocalEngineStatus engineStatus;
  final Map<CliAgentKind, CliAgentStatus> statuses;
  final List<OpenCodeProviderSummary> openCodeProviders;
  final List<AgyAccountInfo> agyAccounts;
  final ClaudeOAuthSession? claudeLogin;
  final bool loading;

  CliAgentStatus statusFor(CliAgentKind kind) =>
      statuses[kind] ?? CliAgentStatus(kind: kind);

  CliAgentsState copyWith({
    CliAgentKind? activeAgent,
    Set<CliAgentKind>? enabledCliAgents,
    LocalEngineStatus? engineStatus,
    Map<CliAgentKind, CliAgentStatus>? statuses,
    List<OpenCodeProviderSummary>? openCodeProviders,
    List<AgyAccountInfo>? agyAccounts,
    ClaudeOAuthSession? claudeLogin,
    bool clearClaudeLogin = false,
    bool? loading,
  }) => CliAgentsState(
    activeAgent: activeAgent ?? this.activeAgent,
    enabledCliAgents: enabledCliAgents ?? this.enabledCliAgents,
    engineStatus: engineStatus ?? this.engineStatus,
    statuses: statuses ?? this.statuses,
    openCodeProviders: openCodeProviders ?? this.openCodeProviders,
    agyAccounts: agyAccounts ?? this.agyAccounts,
    claudeLogin: clearClaudeLogin ? null : (claudeLogin ?? this.claudeLogin),
    loading: loading ?? this.loading,
  );
}

class CliAgentsNotifier extends Notifier<CliAgentsState> {
  Timer? _jobTimer;

  @override
  CliAgentsState build() {
    ref.onDispose(() {
      _jobTimer?.cancel();
      _jobTimer = null;
    });
    Future.microtask(_loadInitial);
    return const CliAgentsState();
  }

  CliAgentsService get _svc => ref.read(cliAgentsServiceProvider);
  LocalEngineService get _engine => ref.read(localEngineServiceProvider);

  Future<void> _loadInitial() async {
    final prefs = await SharedPreferences.getInstance();
    final activeId =
        prefs.getString('cp_active_agent') ?? CliAgentKind.claude.id;
    final enabledIds = prefs.getStringList('cp_enabled_cli_agents');
    final enabled = enabledIds == null
        ? const {CliAgentKind.claude, CliAgentKind.opencode, CliAgentKind.codex}
        : enabledIds
              .map(CliAgentKind.fromId)
              .where((k) => k.isCliBacked)
              .toSet();

    final chosenAgent = CliAgentKind.fromId(activeId);
    state = state.copyWith(
      activeAgent: chosenAgent,
      enabledCliAgents: enabled.isEmpty ? {CliAgentKind.claude} : enabled,
    );
    if (chosenAgent.isCliBacked) {
      try {
        final env = await ref.read(linuxEnvServiceProvider).getStatus();
        if (env.installed) {
          await ensureBridgeReady(requiredAgent: chosenAgent);
        }
      } catch (_) {}
    }
    await refreshAll();
  }

  Future<void> setActiveAgent(CliAgentKind kind) async {
    state = state.copyWith(activeAgent: kind);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('cp_active_agent', kind.id);
  }

  Future<void> toggleCliAgentEnabled(CliAgentKind kind, bool enabled) async {
    if (!kind.isCliBacked) return;
    final next = Set<CliAgentKind>.from(state.enabledCliAgents);
    if (enabled) {
      next.add(kind);
    } else if (next.length > 1) {
      next.remove(kind);
    }
    state = state.copyWith(enabledCliAgents: next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'cp_enabled_cli_agents',
      next.map((k) => k.id).toList(),
    );
  }

  Future<LocalEngineStatus> ensureBridgeReady({
    String? workspaceDir,
    bool restart = false,
    CliAgentKind? requiredAgent,
  }) async {
    if (requiredAgent != null &&
        requiredAgent.isCliBacked &&
        !state.enabledCliAgents.contains(requiredAgent)) {
      await toggleCliAgentEnabled(requiredAgent, true);
    }

    var status = await _engine.getStatus();
    final needsAgentRestart =
        requiredAgent != null &&
        requiredAgent.isCliBacked &&
        status.running &&
        !status.enabledAgents.contains(requiredAgent.id);
    if (!status.running || restart || needsAgentRestart) {
      final enabled = state.enabledCliAgents;
      status = await _engine.startEngine(
        workspaceDir:
            workspaceDir ?? ref.read(workspaceProvider).activeProject?.rootPath,
        enableHub: enabled.contains(CliAgentKind.agy),
        enableClaude: enabled.contains(CliAgentKind.claude),
        enableOpencode: enabled.contains(CliAgentKind.opencode),
        enableCodex: enabled.contains(CliAgentKind.codex),
        restartIfRunning: restart || needsAgentRestart,
      );
      if (status.running) {
        await _svc.waitForHealth(status.baseUrl);
      }
    }
    state = state.copyWith(engineStatus: status);
    return status;
  }

  Future<void> refreshAll() async {
    state = state.copyWith(loading: true);
    try {
      final eng = await _engine.getStatus();
      state = state.copyWith(engineStatus: eng);
      if (!eng.running) {
        state = state.copyWith(loading: false);
        return;
      }

      final nextStatuses = <CliAgentKind, CliAgentStatus>{};
      for (final kind in const [
        CliAgentKind.claude,
        CliAgentKind.opencode,
        CliAgentKind.codex,
        CliAgentKind.agy,
      ]) {
        nextStatuses[kind] = await _svc.fetchStatus(
          eng.baseUrl,
          eng.headerName,
          kind,
        );
      }

      var ocProviders = state.openCodeProviders;
      if (nextStatuses[CliAgentKind.opencode]?.running == true) {
        ocProviders = await _svc.fetchOpenCodeProviders(
          eng.baseUrl,
          eng.headerName,
        );
      }

      var agyAccounts = state.agyAccounts;
      if (nextStatuses[CliAgentKind.agy]?.disabled != true) {
        agyAccounts = await _svc.fetchAgyAccounts(eng.baseUrl, eng.headerName);
      }

      state = state.copyWith(
        statuses: nextStatuses,
        openCodeProviders: ocProviders,
        agyAccounts: agyAccounts,
        loading: false,
      );
    } catch (_) {
      state = state.copyWith(loading: false);
    }
  }

  Future<String?> installOrUpdateCli(
    CliAgentKind kind, {
    bool update = false,
  }) async {
    if (!ref.read(linuxEnvProvider).status.installed) {
      return 'Termux / Linux Rootfs must be installed before installing ${kind.title}.';
    }
    final eng = await ensureBridgeReady(requiredAgent: kind);
    if (!eng.running) {
      return eng.error ?? 'Go IDE Bridge could not start on this device.';
    }
    final job = await _svc.startInstallOrUpdate(
      eng.baseUrl,
      eng.headerName,
      kind,
      update: update,
    );
    final updated = Map<CliAgentKind, CliAgentStatus>.from(state.statuses);
    updated[kind] = state.statusFor(kind).copyWith(job: job);
    state = state.copyWith(statuses: updated);

    if (job.error != null && job.error!.isNotEmpty && !job.running) {
      return job.error;
    }

    _jobTimer?.cancel();
    _jobTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final latest = await _svc.fetchCliJob(
          eng.baseUrl,
          eng.headerName,
          kind,
        );
        final nextMap = Map<CliAgentKind, CliAgentStatus>.from(state.statuses);
        nextMap[kind] = state.statusFor(kind).copyWith(job: latest);
        state = state.copyWith(statuses: nextMap);
        if (!latest.running) {
          _jobTimer?.cancel();
          _jobTimer = null;
          await refreshAll();
        }
      } catch (_) {}
    });
    return null;
  }

  Future<ClaudeOAuthSession?> startClaudeLogin({
    String method = 'claudeai',
  }) async {
    final eng = await ensureBridgeReady();
    if (!eng.running) return null;
    final res = await _svc.startClaudeLogin(
      eng.baseUrl,
      eng.headerName,
      method: method,
    );
    if (res.session != null) {
      state = state.copyWith(claudeLogin: res.session);
    }
    return res.session;
  }

  Future<ClaudeOAuthSession?> submitClaudeCode(String code) async {
    final session = state.claudeLogin;
    if (session == null) return null;
    final eng = state.engineStatus;
    final res = await _svc.submitClaudeCode(
      eng.baseUrl,
      eng.headerName,
      loginId: session.loginId,
      code: code,
    );
    if (res.session != null) {
      state = state.copyWith(claudeLogin: res.session);
    }
    await refreshAll();
    return res.session;
  }

  Future<void> pollClaudeLogin() async {
    final session = state.claudeLogin;
    if (session == null || !state.engineStatus.running) return;
    final latest = await _svc.pollClaudeLogin(
      state.engineStatus.baseUrl,
      state.engineStatus.headerName,
      session.loginId,
    );
    if (latest != null) {
      state = state.copyWith(claudeLogin: latest);
      if (latest.state == 'success') {
        await refreshAll();
      }
    }
  }

  Future<void> logoutClaude() async {
    final eng = state.engineStatus;
    if (!eng.running) return;
    await _svc.logoutClaude(eng.baseUrl, eng.headerName);
    state = state.copyWith(clearClaudeLogin: true);
    await refreshAll();
  }
}

final cliAgentsProvider = NotifierProvider<CliAgentsNotifier, CliAgentsState>(
  CliAgentsNotifier.new,
);
