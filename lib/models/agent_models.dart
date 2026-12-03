import 'dart:convert';

enum ExecutionMode {
  build('Build', 'Autonomous multi-turn coding & verification'),
  plan('Plan', 'Architecture & step breakdown without editing files'),
  supervised('Supervised', 'Requests confirmation before edits or commands');

  const ExecutionMode(this.label, this.description);
  final String label;
  final String description;

  static ExecutionMode fromId(String? value) {
    return ExecutionMode.values.firstWhere(
      (m) => m.name == value,
      orElse: () => ExecutionMode.build,
    );
  }
}

enum MessageRole { user, assistant, system, tool }

enum MessageStatus { done, running, blocked, failed }

enum TodoStatus { pending, inProgress, completed, blocked }

class PlanTodo {
  const PlanTodo({
    required this.id,
    required this.title,
    required this.status,
  });

  final String id;
  final String title;
  final TodoStatus status;

  PlanTodo copyWith({String? title, TodoStatus? status}) => PlanTodo(
        id: id,
        title: title ?? this.title,
        status: status ?? this.status,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'status': status.name,
      };

  factory PlanTodo.fromJson(Map<String, Object?> json) => PlanTodo(
        id: (json['id'] as String?) ?? '',
        title: (json['title'] as String?) ?? '',
        status: TodoStatus.values.firstWhere(
          (s) => s.name == json['status'],
          orElse: () => TodoStatus.pending,
        ),
      );
}

class Attachment {
  const Attachment({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.isImage,
    this.localPath,
    this.base64Data,
    this.textContent,
    this.sizeBytes = 0,
  });

  final String id;
  final String name;
  final String mimeType;
  final bool isImage;
  final String? localPath;
  final String? base64Data;
  final String? textContent;
  final int sizeBytes;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'mimeType': mimeType,
        'isImage': isImage,
        'localPath': localPath,
        'base64Data': base64Data,
        'textContent': textContent,
        'sizeBytes': sizeBytes,
      };

  factory Attachment.fromJson(Map<String, Object?> json) => Attachment(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? 'attachment',
        mimeType: (json['mimeType'] as String?) ?? 'application/octet-stream',
        isImage: (json['isImage'] as bool?) ?? false,
        localPath: json['localPath'] as String?,
        base64Data: json['base64Data'] as String?,
        textContent: json['textContent'] as String?,
        sizeBytes: (json['sizeBytes'] as int?) ?? 0,
      );
}

class FileCardAction {
  const FileCardAction({
    required this.relativePath,
    required this.operation,
    required this.addedLines,
    required this.removedLines,
    this.backupId,
    this.unifiedDiff,
  });

  final String relativePath;
  final String operation; // Created | Edited
  final int addedLines;
  final int removedLines;
  final String? backupId;
  final String? unifiedDiff;

  Map<String, Object?> toJson() => {
        'relativePath': relativePath,
        'operation': operation,
        'addedLines': addedLines,
        'removedLines': removedLines,
        'backupId': backupId,
        'unifiedDiff': unifiedDiff,
      };

  factory FileCardAction.fromJson(Map<String, Object?> json) => FileCardAction(
        relativePath: (json['relativePath'] as String?) ?? '',
        operation: (json['operation'] as String?) ?? 'Edited',
        addedLines: (json['addedLines'] as int?) ?? 0,
        removedLines: (json['removedLines'] as int?) ?? 0,
        backupId: json['backupId'] as String?,
        unifiedDiff: json['unifiedDiff'] as String?,
      );
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.sessionId,
    required this.role,
    required this.content,
    required this.createdAt,
    this.status = MessageStatus.done,
    this.thinking,
    this.attachments = const [],
    this.fileCards = const [],
    this.errorDetail,
    this.toolName,
  });

  final String id;
  final String sessionId;
  final MessageRole role;
  final String content;
  final DateTime createdAt;
  final MessageStatus status;
  final String? thinking;
  final List<Attachment> attachments;
  final List<FileCardAction> fileCards;
  final String? errorDetail;
  final String? toolName;

  ChatMessage copyWith({
    String? content,
    MessageStatus? status,
    String? thinking,
    List<Attachment>? attachments,
    List<FileCardAction>? fileCards,
    String? errorDetail,
  }) {
    return ChatMessage(
      id: id,
      sessionId: sessionId,
      role: role,
      content: content ?? this.content,
      createdAt: createdAt,
      status: status ?? this.status,
      thinking: thinking ?? this.thinking,
      attachments: attachments ?? this.attachments,
      fileCards: fileCards ?? this.fileCards,
      errorDetail: errorDetail ?? this.errorDetail,
      toolName: toolName,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'session_id': sessionId,
        'role': role.name,
        'content': content,
        'created_at': createdAt.millisecondsSinceEpoch,
        'status': status.name,
        'thinking': thinking,
        'attachments_json': jsonEncode(attachments.map((e) => e.toJson()).toList()),
        'file_cards_json': jsonEncode(fileCards.map((e) => e.toJson()).toList()),
        'error_detail': errorDetail,
        'tool_name': toolName,
      };

  factory ChatMessage.fromMap(Map<String, Object?> map) {
    final attRaw = map['attachments_json'] as String?;
    final cardRaw = map['file_cards_json'] as String?;
    return ChatMessage(
      id: map['id'] as String,
      sessionId: map['session_id'] as String,
      role: MessageRole.values.firstWhere(
        (r) => r.name == map['role'],
        orElse: () => MessageRole.assistant,
      ),
      content: (map['content'] as String?) ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      status: MessageStatus.values.firstWhere(
        (s) => s.name == map['status'],
        orElse: () => MessageStatus.done,
      ),
      thinking: map['thinking'] as String?,
      attachments: attRaw == null
          ? const []
          : (jsonDecode(attRaw) as List<dynamic>)
              .map((e) => Attachment.fromJson(Map<String, Object?>.from(e as Map)))
              .toList(),
      fileCards: cardRaw == null
          ? const []
          : (jsonDecode(cardRaw) as List<dynamic>)
              .map((e) => FileCardAction.fromJson(Map<String, Object?>.from(e as Map)))
              .toList(),
      errorDetail: map['error_detail'] as String?,
      toolName: map['tool_name'] as String?,
    );
  }
}

class AgentSession {
  const AgentSession({
    required this.id,
    required this.projectId,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.todos = const [],
    this.mode = ExecutionMode.build,
    this.compactionCount = 0,
    this.isPinned = false,
    this.isArchived = false,
    this.parentSessionId,
    this.customSystemPrompt = '',
  });

  final String id;
  final String projectId;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<PlanTodo> todos;
  final ExecutionMode mode;
  final int compactionCount;
  final bool isPinned;
  final bool isArchived;
  final String? parentSessionId;
  final String customSystemPrompt;

  AgentSession copyWith({
    String? title,
    DateTime? updatedAt,
    List<PlanTodo>? todos,
    ExecutionMode? mode,
    int? compactionCount,
    bool? isPinned,
    bool? isArchived,
    String? parentSessionId,
    String? customSystemPrompt,
  }) {
    return AgentSession(
      id: id,
      projectId: projectId,
      title: title ?? this.title,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      todos: todos ?? this.todos,
      mode: mode ?? this.mode,
      compactionCount: compactionCount ?? this.compactionCount,
      isPinned: isPinned ?? this.isPinned,
      isArchived: isArchived ?? this.isArchived,
      parentSessionId: parentSessionId ?? this.parentSessionId,
      customSystemPrompt: customSystemPrompt ?? this.customSystemPrompt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'project_id': projectId,
        'title': title,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
        'todos_json': jsonEncode(todos.map((t) => t.toJson()).toList()),
        'mode': mode.name,
        'compaction_count': compactionCount,
        'is_pinned': isPinned ? 1 : 0,
        'is_archived': isArchived ? 1 : 0,
        'parent_session_id': parentSessionId,
        'custom_system_prompt': customSystemPrompt,
      };

  factory AgentSession.fromMap(Map<String, Object?> map) {
    final todosRaw = map['todos_json'] as String?;
    return AgentSession(
      id: map['id'] as String,
      projectId: map['project_id'] as String,
      title: (map['title'] as String?) ?? 'New Session',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
      todos: todosRaw == null
          ? const []
          : (jsonDecode(todosRaw) as List<dynamic>)
              .map((e) => PlanTodo.fromJson(Map<String, Object?>.from(e as Map)))
              .toList(),
      mode: ExecutionMode.fromId(map['mode'] as String?),
      compactionCount: (map['compaction_count'] as int?) ?? 0,
      isPinned: ((map['is_pinned'] as int?) ?? 0) == 1,
      isArchived: ((map['is_archived'] as int?) ?? 0) == 1,
      parentSessionId: map['parent_session_id'] as String?,
      customSystemPrompt: (map['custom_system_prompt'] as String?) ?? '',
    );
  }
}

/// Portable JSON export/import codec for sharing chats (AntiGem-compatible).
class ChatExportCodec {
  ChatExportCodec._();

  static String encodeSession({
    required AgentSession session,
    required List<ChatMessage> messages,
  }) {
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'codepulse_chat_v1',
      'exported_at': DateTime.now().toIso8601String(),
      'session': {
        'title': session.title,
        'mode': session.mode.name,
        'custom_system_prompt': session.customSystemPrompt,
        'todos': session.todos.map((t) => t.toJson()).toList(),
      },
      'messages': messages
          .map(
            (m) => {
              'role': m.role.name,
              'content': m.content,
              'created_at': m.createdAt.millisecondsSinceEpoch,
              'status': m.status.name,
              if (m.thinking != null) 'thinking': m.thinking,
            },
          )
          .toList(),
    });
  }

  static ({
    String title,
    ExecutionMode mode,
    String customSystemPrompt,
    List<PlanTodo> todos,
    List<Map<String, Object?>> rawMessages,
  }) decodeSession(String rawJson) {
    final map = Map<String, Object?>.from(jsonDecode(rawJson) as Map);
    final sessMap = map['session'] is Map
        ? Map<String, Object?>.from(map['session'] as Map)
        : <String, Object?>{};
    final todosRaw = (sessMap['todos'] as List?) ?? const [];
    final todos = todosRaw
        .whereType<Map>()
        .map((e) => PlanTodo.fromJson(Map<String, Object?>.from(e)))
        .toList();
    final msgsRaw = ((map['messages'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, Object?>.from(e))
        .toList();
    return (
      title: (sessMap['title'] as String?)?.trim().isNotEmpty == true
          ? (sessMap['title'] as String).trim()
          : 'Imported Chat',
      mode: ExecutionMode.fromId(sessMap['mode'] as String?),
      customSystemPrompt:
          (sessMap['custom_system_prompt'] as String?) ?? '',
      todos: todos,
      rawMessages: msgsRaw,
    );
  }
}

class TaskDetailsTelemetry {
  const TaskDetailsTelemetry({
    this.isRunning = false,
    this.phase = 'Idle',
    this.elapsedSeconds = 0,
    this.streamingFile,
    this.streamingBytes = 0,
    this.streamingLines = 0,
    this.touchedFiles = const [],
    this.recentSteps = const [],
    this.contextFilesCount = 0,
    this.estimatedTokens = 0,
    this.contextWindow = 32768,
    this.wasCompacted = false,
  });

  final bool isRunning;
  final String phase;
  final int elapsedSeconds;
  final String? streamingFile;
  final int streamingBytes;
  final int streamingLines;
  final List<String> touchedFiles;
  final List<String> recentSteps;
  final int contextFilesCount;
  final int estimatedTokens;
  final int contextWindow;
  final bool wasCompacted;

  double get contextUsageRatio =>
      contextWindow <= 0 ? 0 : (estimatedTokens / contextWindow).clamp(0.0, 1.0);

  TaskDetailsTelemetry copyWith({
    bool? isRunning,
    String? phase,
    int? elapsedSeconds,
    String? streamingFile,
    bool clearStreamingFile = false,
    int? streamingBytes,
    int? streamingLines,
    List<String>? touchedFiles,
    List<String>? recentSteps,
    int? contextFilesCount,
    int? estimatedTokens,
    int? contextWindow,
    bool? wasCompacted,
  }) {
    return TaskDetailsTelemetry(
      isRunning: isRunning ?? this.isRunning,
      phase: phase ?? this.phase,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      streamingFile:
          clearStreamingFile ? null : (streamingFile ?? this.streamingFile),
      streamingBytes: streamingBytes ?? this.streamingBytes,
      streamingLines: streamingLines ?? this.streamingLines,
      touchedFiles: touchedFiles ?? this.touchedFiles,
      recentSteps: recentSteps ?? this.recentSteps,
      contextFilesCount: contextFilesCount ?? this.contextFilesCount,
      estimatedTokens: estimatedTokens ?? this.estimatedTokens,
      contextWindow: contextWindow ?? this.contextWindow,
      wasCompacted: wasCompacted ?? this.wasCompacted,
    );
  }
}

class ActivityLogEntry {
  const ActivityLogEntry({
    required this.id,
    required this.timestamp,
    required this.category,
    required this.title,
    required this.detail,
    this.isError = false,
  });

  final String id;
  final DateTime timestamp;
  final String category; // TOOL | LLM | VERIFY | COMPACT | MCP
  final String title;
  final String detail;
  final bool isError;
}

class PendingApprovalRequest {
  const PendingApprovalRequest({
    required this.id,
    required this.toolName,
    required this.summary,
    required this.argumentsJson,
  });

  final String id;
  final String toolName;
  final String summary;
  final String argumentsJson;
}
