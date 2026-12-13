import '../core/storage/sandboxed_fs.dart';
import '../models/agent_models.dart';

class BuiltContext {
  const BuiltContext({
    required this.systemPrompt,
    required this.messages,
    required this.fileCount,
    required this.estimatedTokens,
    required this.wasCompacted,
  });

  final String systemPrompt;
  final List<Map<String, Object?>> messages;
  final int fileCount;
  final int estimatedTokens;
  final bool wasCompacted;
}

/// Builds workspace-aware system context and performs automatic 60% context
/// compaction on older tool outputs and large historical write payloads.
class ContextBuilder {
  ContextBuilder({required SandboxedFileSystem fs}) : _fs = fs;

  final SandboxedFileSystem _fs;

  static int estimateTokens(String text) => (text.length / 4).ceil();

  Future<BuiltContext> build({
    required String projectName,
    required String projectRoot,
    required ExecutionMode mode,
    required List<PlanTodo> todos,
    required List<Map<String, Object?>> conversationTurns,
    required int contextWindow,
    double compactionThreshold = 0.60,
    String? activeFilePath,
    String customInstructions = '',
    String sessionCustomPrompt = '',
    String memoryBlock = '',
    String skillsBlock = '',
  }) async {
    final files = await _fs.listAllFiles(projectRoot);
    final treePreview = files.isEmpty
        ? '(empty workspace)'
        : files.take(120).map((f) => '- $f').join('\n');

    final todoSection = todos.isEmpty
        ? 'No plan todos yet.'
        : todos.map((t) => '- [${t.status.name}] ${t.title}').join('\n');

    final modeDirective = switch (mode) {
      ExecutionMode.build => 'MODE: BUILD. Autonomously inspect files, plan with todo_write for multi-step tasks, implement clean code with write_file/edit_file, verify with preview_check or run_command, and finish with a concise verified summary.',
      ExecutionMode.plan => 'MODE: PLAN ONLY. Analyze the workspace and produce a clear architectural plan using todo_write and text. DO NOT call write_file, edit_file, git_init, git_commit, or mutating commands. (git_status and git_diff are read-only.)',
      ExecutionMode.supervised => 'MODE: SUPERVISED. Propose edits and commands carefully; the user will confirm each write_file, edit_file, run_command, git_init, or git_commit step before it executes.',
    };

    final systemPrompt =
        '''
You are CodePulse Agent, an autonomous AI coding engineer running inside CodePulse on Android.
Project: $projectName
$modeDirective

Workspace Files (${files.length} total):
$treePreview
${activeFilePath != null ? '\nCurrently Open File: $activeFilePath' : ''}

Current Plan Checklist:
$todoSection
${memoryBlock.trim().isNotEmpty ? '\nPersistent Agent Memory:\n$memoryBlock' : ''}
${skillsBlock.trim().isNotEmpty ? '\n$skillsBlock' : ''}
${customInstructions.trim().isNotEmpty ? '\nGlobal Instructions:\n$customInstructions' : ''}
${sessionCustomPrompt.trim().isNotEmpty ? '\nSession Custom System Prompt:\n$sessionCustomPrompt' : ''}

Rules:
- Keep all file paths relative to the project root (no leading / or ..).
- Prefer surgical edit_file for existing files when making targeted changes; use write_file for new files or full rewrites.
- Use save_memory when the user states a persistent preference, architectural decision, or rule to remember across chats.
- Always verify web projects with preview_check or run_command(validate) before calling finish.
- Use git_status/git_diff/git_log/git_branch to inspect repository changes. If the project is not a git repository yet, call git_init before other git tools. Review git_diff before git_commit, and only commit when the user asks you to. If a commit fails for missing identity, check git_config_get(user.email) and set user.name/user.email with git_config_set only when the user provides them.
''';

    var turns = conversationTurns
        .map((m) => Map<String, Object?>.from(m))
        .toList();

    var totalChars =
        systemPrompt.length +
        turns.fold<int>(0, (acc, m) => acc + m.toString().length);
    var estimatedTokens = (totalChars / 4).ceil();
    var wasCompacted = false;

    final triggerTokens = (contextWindow * compactionThreshold).round();
    if (estimatedTokens >= triggerTokens && turns.length > 4) {
      turns = _compactOlderTurns(turns);
      wasCompacted = true;
      totalChars =
          systemPrompt.length +
          turns.fold<int>(0, (acc, m) => acc + m.toString().length);
      estimatedTokens = (totalChars / 4).ceil();
    }

    return BuiltContext(
      systemPrompt: systemPrompt,
      messages: turns,
      fileCount: files.length,
      estimatedTokens: estimatedTokens,
      wasCompacted: wasCompacted,
    );
  }

  /// Compacts older tool outputs and large historical write_file payloads
  /// while keeping the most recent 4 turns intact.
  List<Map<String, Object?>> _compactOlderTurns(
    List<Map<String, Object?>> turns,
  ) {
    const keepRecent = 4;
    final cutoff = turns.length - keepRecent;
    final compacted = <Map<String, Object?>>[];

    for (var i = 0; i < turns.length; i++) {
      final turn = Map<String, Object?>.from(turns[i]);
      if (i < cutoff) {
        final role = turn['role'] as String?;
        if (role == 'tool') {
          final content = (turn['content'] as String?) ?? '';
          if (content.length > 360) {
            turn['content'] =
                '${content.substring(0, 220)}\n... [compacted ${content.length - 220} chars]';
          }
        } else if (role == 'assistant' && turn['tool_calls'] is List) {
          final calls = (turn['tool_calls'] as List)
              .map((c) => Map<String, Object?>.from(c as Map))
              .toList();
          for (final call in calls) {
            final fn = call['function'];
            if (fn is Map && fn['name'] == 'write_file') {
              final args = (fn['arguments'] as String?) ?? '';
              if (args.length > 400) {
                call['function'] = {
                  'name': 'write_file',
                  'arguments':
                      '${args.substring(0, 180)}... [compacted payload]"}',
                };
              }
            }
          }
          turn['tool_calls'] = calls;
        }
      }
      compacted.add(turn);
    }
    return compacted;
  }
}
