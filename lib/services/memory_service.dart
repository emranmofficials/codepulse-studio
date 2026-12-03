import 'package:uuid/uuid.dart';
import '../core/storage/database_service.dart';
import '../core/storage/sandboxed_fs.dart';
import '../models/feature_models.dart';

/// Persistent Markdown memory service modeled after AntiGem's AgentMemory
/// (Global scope across all projects + Project scope mirrored to `.codepulse/memory.md`).
class MemoryService {
  MemoryService({
    required DatabaseService db,
    required SandboxedFileSystem fs,
  })  : _db = db,
        _fs = fs;

  final DatabaseService _db;
  final SandboxedFileSystem _fs;
  static const _uuid = Uuid();

  Future<List<MemoryEntry>> loadMemories({String? projectId}) async {
    return _db.loadMemories(projectId: projectId);
  }

  Future<MemoryEntry> saveMemory({
    required MemoryScope scope,
    String? projectId,
    String? projectRoot,
    required String title,
    required String content,
    String? existingId,
  }) async {
    final entry = MemoryEntry(
      id: existingId ?? _uuid.v4(),
      scope: scope,
      projectId: scope == MemoryScope.project ? projectId : null,
      title: title.trim().isEmpty ? 'Untitled Memory' : title.trim(),
      content: content.trim(),
      updatedAt: DateTime.now(),
    );
    await _db.upsertMemory(entry);
    if (scope == MemoryScope.project &&
        projectId != null &&
        projectRoot != null) {
      await _syncProjectMarkdownFile(projectId: projectId, projectRoot: projectRoot);
    }
    return entry;
  }

  Future<void> deleteMemory(
    String id, {
    String? projectId,
    String? projectRoot,
  }) async {
    await _db.deleteMemory(id);
    if (projectId != null && projectRoot != null) {
      await _syncProjectMarkdownFile(projectId: projectId, projectRoot: projectRoot);
    }
  }

  Future<void> _syncProjectMarkdownFile({
    required String projectId,
    required String projectRoot,
  }) async {
    final all = await _db.loadMemories(projectId: projectId);
    final projectMemories = all
        .where((m) => m.scope == MemoryScope.project && m.projectId == projectId)
        .toList();
    final buf = StringBuffer('# CodePulse Project Memory\n\n');
    for (final m in projectMemories) {
      buf.writeln('## ${m.title}');
      buf.writeln(m.content);
      buf.writeln();
    }
    try {
      await _fs.writeFileAtomic(
        projectId: projectId,
        projectRoot: projectRoot,
        relativePath: '.codepulse/memory.md',
        content: buf.toString(),
        reason: 'Sync project memory.md',
      );
    } catch (_) {
      // Ignore sync errors if workspace root is not writable yet.
    }
  }

  /// Renders both global and active project memories as a compact prompt section.
  Future<String> formatPromptMemoryBlock({String? projectId}) async {
    final all = await _db.loadMemories(projectId: projectId);
    if (all.isEmpty) return '';

    final globalEntries =
        all.where((m) => m.scope == MemoryScope.global).toList();
    final projectEntries = all
        .where((m) => m.scope == MemoryScope.project && m.projectId == projectId)
        .toList();

    if (globalEntries.isEmpty && projectEntries.isEmpty) return '';

    final buf = StringBuffer();
    if (globalEntries.isNotEmpty) {
      buf.writeln('Global User & Style Memory:');
      for (final m in globalEntries.take(12)) {
        buf.writeln('- **${m.title}**: ${m.content}');
      }
      buf.writeln();
    }
    if (projectEntries.isNotEmpty) {
      buf.writeln('Active Project Memory (.codepulse/memory.md):');
      for (final m in projectEntries.take(15)) {
        buf.writeln('- **${m.title}**: ${m.content}');
      }
    }
    return buf.toString().trim();
  }
}
