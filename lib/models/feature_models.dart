import 'dart:convert';

class NoteTodoItem {
  const NoteTodoItem({
    required this.id,
    required this.text,
    this.done = false,
  });

  final String id;
  final String text;
  final bool done;

  NoteTodoItem copyWith({String? text, bool? done}) => NoteTodoItem(
        id: id,
        text: text ?? this.text,
        done: done ?? this.done,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'text': text,
        'done': done,
      };

  factory NoteTodoItem.fromJson(Map<String, Object?> map) => NoteTodoItem(
        id: (map['id'] as String?) ?? '',
        text: (map['text'] as String?) ?? '',
        done: (map['done'] as bool?) ?? false,
      );
}

class NoteItem {
  const NoteItem({
    required this.id,
    required this.title,
    required this.content,
    this.projectId,
    this.isPinned = false,
    this.todos = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String content;
  final String? projectId;
  final bool isPinned;
  final List<NoteTodoItem> todos;
  final DateTime createdAt;
  final DateTime updatedAt;

  NoteItem copyWith({
    String? title,
    String? content,
    String? projectId,
    bool clearProject = false,
    bool? isPinned,
    List<NoteTodoItem>? todos,
    DateTime? updatedAt,
  }) =>
      NoteItem(
        id: id,
        title: title ?? this.title,
        content: content ?? this.content,
        projectId: clearProject ? null : (projectId ?? this.projectId),
        isPinned: isPinned ?? this.isPinned,
        todos: todos ?? this.todos,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'project_id': projectId,
        'title': title,
        'content': content,
        'is_pinned': isPinned ? 1 : 0,
        'todos_json': jsonEncode(todos.map((t) => t.toJson()).toList()),
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory NoteItem.fromMap(Map<String, Object?> map) {
    final todosRaw = map['todos_json'] as String?;
    return NoteItem(
      id: map['id'] as String,
      projectId: map['project_id'] as String?,
      title: (map['title'] as String?) ?? 'Untitled Note',
      content: (map['content'] as String?) ?? '',
      isPinned: ((map['is_pinned'] as int?) ?? 0) == 1,
      todos: todosRaw == null
          ? const []
          : (jsonDecode(todosRaw) as List<dynamic>)
              .map(
                (e) => NoteTodoItem.fromJson(
                  Map<String, Object?>.from(e as Map),
                ),
              )
              .toList(),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }
}

enum MemoryScope {
  global,
  project;

  static MemoryScope fromId(String? id) =>
      id == 'global' ? MemoryScope.global : MemoryScope.project;
}

class MemoryEntry {
  const MemoryEntry({
    required this.id,
    required this.scope,
    this.projectId,
    required this.title,
    required this.content,
    required this.updatedAt,
  });

  final String id;
  final MemoryScope scope;
  final String? projectId;
  final String title;
  final String content;
  final DateTime updatedAt;

  MemoryEntry copyWith({
    MemoryScope? scope,
    String? projectId,
    String? title,
    String? content,
    DateTime? updatedAt,
  }) =>
      MemoryEntry(
        id: id,
        scope: scope ?? this.scope,
        projectId: projectId ?? this.projectId,
        title: title ?? this.title,
        content: content ?? this.content,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'scope': scope.name,
        'project_id': projectId,
        'title': title,
        'content': content,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory MemoryEntry.fromMap(Map<String, Object?> map) => MemoryEntry(
        id: map['id'] as String,
        scope: MemoryScope.fromId(map['scope'] as String?),
        projectId: map['project_id'] as String?,
        title: (map['title'] as String?) ?? 'Memory',
        content: (map['content'] as String?) ?? '',
        updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
      );
}

class WorkspaceSnapshot {
  const WorkspaceSnapshot({
    required this.id,
    required this.projectId,
    required this.label,
    required this.filesCount,
    required this.filesContent,
    required this.createdAt,
  });

  final String id;
  final String projectId;
  final String label;
  final int filesCount;
  final Map<String, String> filesContent;
  final DateTime createdAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'project_id': projectId,
        'label': label,
        'files_count': filesCount,
        'files_json': jsonEncode(filesContent),
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory WorkspaceSnapshot.fromMap(Map<String, Object?> map) {
    final decoded =
        jsonDecode((map['files_json'] as String?) ?? '{}') as Map<String, dynamic>;
    return WorkspaceSnapshot(
      id: map['id'] as String,
      projectId: map['project_id'] as String,
      label: (map['label'] as String?) ?? 'Checkpoint',
      filesCount: (map['files_count'] as int?) ?? decoded.length,
      filesContent: decoded.map((k, v) => MapEntry(k, v.toString())),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
    );
  }
}

class BridgeProfile {
  const BridgeProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.mode = 'bridge',
    this.sshHost = '',
    this.sshPort = 22,
    this.sshUser = '',
    this.isActive = false,
    this.hasKey = false,
    this.lastStatus = 'Not tested',
  });

  final String id;
  final String name;
  final String baseUrl;
  final String mode; // bridge | ssh_tunnel
  final String sshHost;
  final int sshPort;
  final String sshUser;
  final bool isActive;
  final bool hasKey;
  final String lastStatus;

  BridgeProfile copyWith({
    String? name,
    String? baseUrl,
    String? mode,
    String? sshHost,
    int? sshPort,
    String? sshUser,
    bool? isActive,
    bool? hasKey,
    String? lastStatus,
  }) =>
      BridgeProfile(
        id: id,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        mode: mode ?? this.mode,
        sshHost: sshHost ?? this.sshHost,
        sshPort: sshPort ?? this.sshPort,
        sshUser: sshUser ?? this.sshUser,
        isActive: isActive ?? this.isActive,
        hasKey: hasKey ?? this.hasKey,
        lastStatus: lastStatus ?? this.lastStatus,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'base_url': baseUrl,
        'mode': mode,
        'ssh_host': sshHost,
        'ssh_port': sshPort,
        'ssh_user': sshUser,
        'is_active': isActive ? 1 : 0,
        'last_status': lastStatus,
      };

  factory BridgeProfile.fromMap(Map<String, Object?> map) => BridgeProfile(
        id: map['id'] as String,
        name: (map['name'] as String?) ?? 'Bridge Server',
        baseUrl: (map['base_url'] as String?) ?? 'http://127.0.0.1:41925',
        mode: (map['mode'] as String?) ?? 'bridge',
        sshHost: (map['ssh_host'] as String?) ?? '',
        sshPort: (map['ssh_port'] as int?) ?? 22,
        sshUser: (map['ssh_user'] as String?) ?? '',
        isActive: ((map['is_active'] as int?) ?? 0) == 1,
        lastStatus: (map['last_status'] as String?) ?? 'Not tested',
      );
}

class NetworkLogEntry {
  const NetworkLogEntry({
    required this.id,
    required this.timestamp,
    required this.source,
    required this.method,
    required this.url,
    this.statusCode,
    required this.durationMs,
    this.requestHeaders = const {},
    this.requestPreview = '',
    this.responsePreview = '',
    this.error,
  });

  final String id;
  final DateTime timestamp;
  final String source; // LLM | MCP | BRIDGE | OTA
  final String method;
  final String url;
  final int? statusCode;
  final int durationMs;
  final Map<String, String> requestHeaders;
  final String requestPreview;
  final String responsePreview;
  final String? error;

  bool get isError =>
      error != null || (statusCode != null && statusCode! >= 400);
}
