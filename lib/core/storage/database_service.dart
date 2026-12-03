import 'dart:convert';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../../models/agent_models.dart';
import '../../models/feature_models.dart';
import '../../models/project_models.dart';
import '../../models/provider_models.dart';

/// SQLite persistence layer for projects, sessions, messages, backups,
/// provider overrides, MCP servers, and usage metrics.
class DatabaseService {
  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    final dbDir = await getDatabasesPath();
    final dbPath = p.join(dbDir, 'codepulse_studio.db');
    _db = await openDatabase(
      dbPath,
      version: 2,
      onCreate: (database, version) async {
        await database.execute('''
          CREATE TABLE projects (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            root_path TEXT NOT NULL,
            template_id TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            description TEXT DEFAULT ''
          )
        ''');

        await database.execute('''
          CREATE TABLE sessions (
            id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL,
            title TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            todos_json TEXT NOT NULL,
            mode TEXT NOT NULL,
            compaction_count INTEGER DEFAULT 0,
            is_pinned INTEGER DEFAULT 0,
            is_archived INTEGER DEFAULT 0,
            parent_session_id TEXT,
            custom_system_prompt TEXT DEFAULT ''
          )
        ''');

        await database.execute('''
          CREATE TABLE messages (
            id TEXT PRIMARY KEY,
            session_id TEXT NOT NULL,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            status TEXT NOT NULL,
            thinking TEXT,
            attachments_json TEXT NOT NULL,
            file_cards_json TEXT NOT NULL,
            error_detail TEXT,
            tool_name TEXT
          )
        ''');

        await database.execute('''
          CREATE TABLE file_backups (
            id TEXT PRIMARY KEY,
            project_id TEXT NOT NULL,
            relative_path TEXT NOT NULL,
            previous_content TEXT NOT NULL,
            new_content TEXT NOT NULL,
            reason TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE provider_configs (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            base_url TEXT NOT NULL,
            api_format TEXT NOT NULL,
            auth_type TEXT NOT NULL,
            discovered_models_json TEXT NOT NULL,
            selected_model TEXT NOT NULL,
            supports_streaming INTEGER NOT NULL,
            supports_tool_calling INTEGER NOT NULL,
            supports_vision INTEGER NOT NULL,
            context_window INTEGER NOT NULL,
            is_custom INTEGER NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE mcp_servers (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            endpoint_url TEXT NOT NULL,
            transport TEXT NOT NULL,
            enabled INTEGER NOT NULL,
            tools_json TEXT NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE usage_metrics (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            provider_id TEXT NOT NULL,
            model_id TEXT NOT NULL,
            prompt_tokens INTEGER NOT NULL,
            completion_tokens INTEGER NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');

        await _createV2Tables(database);
      },
      onUpgrade: (database, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          final cols = await database.rawQuery('PRAGMA table_info(sessions)');
          final colNames = cols.map((r) => r['name']?.toString()).toSet();
          if (!colNames.contains('is_pinned')) {
            await database.execute(
              'ALTER TABLE sessions ADD COLUMN is_pinned INTEGER DEFAULT 0',
            );
          }
          if (!colNames.contains('is_archived')) {
            await database.execute(
              'ALTER TABLE sessions ADD COLUMN is_archived INTEGER DEFAULT 0',
            );
          }
          if (!colNames.contains('parent_session_id')) {
            await database.execute(
              'ALTER TABLE sessions ADD COLUMN parent_session_id TEXT',
            );
          }
          if (!colNames.contains('custom_system_prompt')) {
            await database.execute(
              "ALTER TABLE sessions ADD COLUMN custom_system_prompt TEXT DEFAULT ''",
            );
          }
          await _createV2Tables(database);
        }
      },
    );
    return _db!;
  }

  // Projects
  Future<List<Project>> loadProjects() async {
    final database = await db;
    final rows = await database.query('projects', orderBy: 'updated_at DESC');
    return rows.map(Project.fromMap).toList();
  }

  Future<void> upsertProject(Project project) async {
    final database = await db;
    await database.insert(
      'projects',
      project.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteProject(String projectId) async {
    final database = await db;
    await database.transaction((txn) async {
      final sessions = await txn.query(
        'sessions',
        columns: ['id'],
        where: 'project_id = ?',
        whereArgs: [projectId],
      );
      for (final s in sessions) {
        await txn.delete(
          'messages',
          where: 'session_id = ?',
          whereArgs: [s['id']],
        );
      }
      await txn.delete('sessions', where: 'project_id = ?', whereArgs: [projectId]);
      await txn.delete('file_backups', where: 'project_id = ?', whereArgs: [projectId]);
      await txn.delete('projects', where: 'id = ?', whereArgs: [projectId]);
    });
  }

  // Sessions
  Future<List<AgentSession>> loadSessions({String? projectId}) async {
    final database = await db;
    final rows = await database.query(
      'sessions',
      where: projectId != null ? 'project_id = ?' : null,
      whereArgs: projectId != null ? [projectId] : null,
      orderBy: 'updated_at DESC',
    );
    return rows.map(AgentSession.fromMap).toList();
  }

  Future<void> upsertSession(AgentSession session) async {
    final database = await db;
    await database.insert(
      'sessions',
      session.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSession(String sessionId) async {
    final database = await db;
    await database.transaction((txn) async {
      await txn.delete('messages', where: 'session_id = ?', whereArgs: [sessionId]);
      await txn.delete('sessions', where: 'id = ?', whereArgs: [sessionId]);
    });
  }

  // Messages
  Future<List<ChatMessage>> loadMessages(String sessionId) async {
    final database = await db;
    final rows = await database.query(
      'messages',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'created_at ASC',
    );
    return rows.map(ChatMessage.fromMap).toList();
  }

  Future<void> upsertMessage(ChatMessage msg) async {
    final database = await db;
    await database.insert(
      'messages',
      msg.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearSessionMessages(String sessionId) async {
    final database = await db;
    await database.delete('messages', where: 'session_id = ?', whereArgs: [sessionId]);
  }

  // File Backups
  Future<void> insertBackup(FileBackup backup) async {
    final database = await db;
    await database.insert(
      'file_backups',
      backup.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<FileBackup>> loadBackups(String projectId, {String? relativePath}) async {
    final database = await db;
    final rows = await database.query(
      'file_backups',
      where: relativePath != null
          ? 'project_id = ? AND relative_path = ?'
          : 'project_id = ?',
      whereArgs: relativePath != null ? [projectId, relativePath] : [projectId],
      orderBy: 'created_at DESC',
      limit: 50,
    );
    return rows.map(FileBackup.fromMap).toList();
  }

  Future<FileBackup?> getBackupById(String backupId) async {
    final database = await db;
    final rows = await database.query(
      'file_backups',
      where: 'id = ?',
      whereArgs: [backupId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return FileBackup.fromMap(rows.first);
  }

  // Provider Config Overrides & Custom Providers
  Future<List<AiProviderConfig>> loadSavedProviderConfigs() async {
    final database = await db;
    final rows = await database.query('provider_configs');
    return rows.map((row) {
      final modelsRaw = row['discovered_models_json'] as String;
      final models = (jsonDecode(modelsRaw) as List<dynamic>).cast<String>();
      final isCustom = (row['is_custom'] as int) == 1;
      return AiProviderConfig(
        id: row['id'] as String,
        name: row['name'] as String,
        baseUrl: row['base_url'] as String,
        apiFormat: ApiFormat.fromId(row['api_format'] as String?),
        authType: AuthType.fromId(row['auth_type'] as String?),
        category: isCustom ? ProviderCategory.custom : ProviderCategory.cloud,
        discoveredModels: models,
        selectedModel: row['selected_model'] as String,
        supportsStreaming: (row['supports_streaming'] as int) == 1,
        supportsToolCalling: (row['supports_tool_calling'] as int) == 1,
        supportsVision: (row['supports_vision'] as int) == 1,
        contextWindow: row['context_window'] as int,
        isCustom: isCustom,
      );
    }).toList();
  }

  Future<void> upsertProviderConfig(AiProviderConfig config) async {
    final database = await db;
    await database.insert(
      'provider_configs',
      {
        'id': config.id,
        'name': config.name,
        'base_url': config.baseUrl,
        'api_format': config.apiFormat.name,
        'auth_type': config.authType.name,
        'discovered_models_json': jsonEncode(config.discoveredModels),
        'selected_model': config.selectedModel,
        'supports_streaming': config.supportsStreaming ? 1 : 0,
        'supports_tool_calling': config.supportsToolCalling ? 1 : 0,
        'supports_vision': config.supportsVision ? 1 : 0,
        'context_window': config.contextWindow,
        'is_custom': config.isCustom ? 1 : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteCustomProvider(String providerId) async {
    final database = await db;
    await database.delete(
      'provider_configs',
      where: 'id = ? AND is_custom = 1',
      whereArgs: [providerId],
    );
  }

  // MCP Servers
  Future<List<McpServerConfig>> loadMcpServers() async {
    final database = await db;
    final rows = await database.query('mcp_servers');
    return rows.map((row) {
      final toolsRaw = jsonDecode(row['tools_json'] as String) as List<dynamic>;
      return McpServerConfig(
        id: row['id'] as String,
        name: row['name'] as String,
        endpointUrl: row['endpoint_url'] as String,
        transport: McpTransport.fromId(row['transport'] as String?),
        enabled: (row['enabled'] as int) == 1,
        tools: toolsRaw
            .map((e) => McpToolDef.fromJson(Map<String, Object?>.from(e as Map)))
            .toList(),
      );
    }).toList();
  }

  Future<void> upsertMcpServer(McpServerConfig server) async {
    final database = await db;
    await database.insert(
      'mcp_servers',
      {
        'id': server.id,
        'name': server.name,
        'endpoint_url': server.endpointUrl,
        'transport': server.transport.name,
        'enabled': server.enabled ? 1 : 0,
        'tools_json': jsonEncode(server.tools.map((t) => t.toJson()).toList()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteMcpServer(String id) async {
    final database = await db;
    await database.delete('mcp_servers', where: 'id = ?', whereArgs: [id]);
  }

  // Usage Metrics
  Future<void> recordUsage({
    required String providerId,
    required String modelId,
    required int promptTokens,
    required int completionTokens,
  }) async {
    final database = await db;
    await database.insert('usage_metrics', {
      'provider_id': providerId,
      'model_id': modelId,
      'prompt_tokens': promptTokens,
      'completion_tokens': completionTokens,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<Map<String, int>> loadUsageTotals() async {
    final database = await db;
    final rows = await database.rawQuery('''
      SELECT
        COALESCE(SUM(prompt_tokens), 0) AS prompt_sum,
        COALESCE(SUM(completion_tokens), 0) AS completion_sum,
        COUNT(*) AS requests_count
      FROM usage_metrics
    ''');
    final row = rows.first;
    return {
      'promptTokens': (row['prompt_sum'] as num?)?.toInt() ?? 0,
      'completionTokens': (row['completion_sum'] as num?)?.toInt() ?? 0,
      'requests': (row['requests_count'] as num?)?.toInt() ?? 0,
    };
  }

  Future<void> clearUsageMetrics() async {
    final database = await db;
    await database.delete('usage_metrics');
  }

  Future<void> _createV2Tables(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS notes (
        id TEXT PRIMARY KEY,
        project_id TEXT,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        is_pinned INTEGER DEFAULT 0,
        todos_json TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    await database.execute('''
      CREATE TABLE IF NOT EXISTS memory_entries (
        id TEXT PRIMARY KEY,
        scope TEXT NOT NULL,
        project_id TEXT,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');

    await database.execute('''
      CREATE TABLE IF NOT EXISTS workspace_snapshots (
        id TEXT PRIMARY KEY,
        project_id TEXT NOT NULL,
        label TEXT NOT NULL,
        files_count INTEGER NOT NULL,
        files_json TEXT NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');

    await database.execute('''
      CREATE TABLE IF NOT EXISTS bridge_profiles (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        base_url TEXT NOT NULL,
        mode TEXT NOT NULL,
        ssh_host TEXT DEFAULT '',
        ssh_port INTEGER DEFAULT 22,
        ssh_user TEXT DEFAULT '',
        is_active INTEGER DEFAULT 0,
        last_status TEXT DEFAULT ''
      )
    ''');
  }

  // Notes & To-Do
  Future<List<NoteItem>> loadNotes() async {
    final database = await db;
    final rows = await database.query(
      'notes',
      orderBy: 'is_pinned DESC, updated_at DESC',
    );
    return rows.map(NoteItem.fromMap).toList();
  }

  Future<void> upsertNote(NoteItem note) async {
    final database = await db;
    await database.insert(
      'notes',
      note.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteNote(String id) async {
    final database = await db;
    await database.delete('notes', where: 'id = ?', whereArgs: [id]);
  }

  // Persistent Agent Memory
  Future<List<MemoryEntry>> loadMemories({String? projectId}) async {
    final database = await db;
    final rows = projectId == null
        ? await database.query('memory_entries', orderBy: 'updated_at DESC')
        : await database.query(
            'memory_entries',
            where: "scope = 'global' OR project_id = ?",
            whereArgs: [projectId],
            orderBy: 'updated_at DESC',
          );
    return rows.map(MemoryEntry.fromMap).toList();
  }

  Future<void> upsertMemory(MemoryEntry entry) async {
    final database = await db;
    await database.insert(
      'memory_entries',
      entry.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteMemory(String id) async {
    final database = await db;
    await database.delete('memory_entries', where: 'id = ?', whereArgs: [id]);
  }

  // Workspace Checkpoints / Snapshots
  Future<List<WorkspaceSnapshot>> loadSnapshots(String projectId) async {
    final database = await db;
    final rows = await database.query(
      'workspace_snapshots',
      where: 'project_id = ?',
      whereArgs: [projectId],
      orderBy: 'created_at DESC',
      limit: 30,
    );
    return rows.map(WorkspaceSnapshot.fromMap).toList();
  }

  Future<void> insertSnapshot(WorkspaceSnapshot snapshot) async {
    final database = await db;
    await database.insert(
      'workspace_snapshots',
      snapshot.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSnapshot(String id) async {
    final database = await db;
    await database.delete('workspace_snapshots', where: 'id = ?', whereArgs: [id]);
  }

  // AntiGem Bridge / Remote Profiles
  Future<List<BridgeProfile>> loadBridgeProfiles() async {
    final database = await db;
    final rows = await database.query('bridge_profiles');
    return rows.map(BridgeProfile.fromMap).toList();
  }

  Future<void> upsertBridgeProfile(BridgeProfile profile) async {
    final database = await db;
    await database.insert(
      'bridge_profiles',
      profile.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteBridgeProfile(String id) async {
    final database = await db;
    await database.delete('bridge_profiles', where: 'id = ?', whereArgs: [id]);
  }
}
