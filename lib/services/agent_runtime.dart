import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../core/storage/database_service.dart';
import '../core/storage/sandboxed_fs.dart';
import '../models/agent_models.dart';
import '../models/feature_models.dart';
import '../models/provider_models.dart';
import 'context_builder.dart';
import 'git_service.dart';
import 'llm_client.dart';
import 'mcp_client.dart';
import 'memory_service.dart';
import 'shell_executor.dart';
import 'skills_manager.dart';
import 'surgical_edit_engine.dart';
import 'tool_json_repairer.dart';

enum PromptIntent { chat, coding }

/// Classifies whether a user prompt is a casual greeting / Q&A (0 tool calls)
/// or an actionable coding/inspection command.
class IntentClassifier {
  IntentClassifier._();

  static final _casualPatterns = [
    RegExp(
      r'^(hi|hello|hey|yo|sup|hola|salam|assalamu)\b[!.\s?]*$',
      caseSensitive: false,
    ),
    RegExp(
      r'^(thanks|thank you|ok|okay|cool|nice|great)\b[!.\s?]*$',
      caseSensitive: false,
    ),
    RegExp(r'^(who are you|what can you do|help)\??$', caseSensitive: false),
  ];

  static final _codingKeywords = RegExp(
    r'\b(create|build|make|write|edit|fix|update|refactor|add|delete|remove|implement|debug|check|validate|test|style|css|html|js|javascript|dart|python|json|file|project|page|button|form|api|screen|component|app|commit|git)\b',
    caseSensitive: false,
  );

  static PromptIntent classify(String prompt, {bool hasAttachments = false}) {
    if (hasAttachments) return PromptIntent.coding;
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) return PromptIntent.chat;
    for (final pattern in _casualPatterns) {
      if (pattern.hasMatch(trimmed)) return PromptIntent.chat;
    }
    if (_codingKeywords.hasMatch(trimmed)) return PromptIntent.coding;
    if (trimmed.split(RegExp(r'\s+')).length <= 6 && trimmed.endsWith('?')) {
      return PromptIntent.chat;
    }
    return PromptIntent.coding;
  }
}

class AgentRunCallbacks {
  const AgentRunCallbacks({
    required this.onTelemetry,
    required this.onAssistantDelta,
    required this.onTodosUpdated,
    required this.onFileCard,
    required this.onActivityLog,
    required this.onRequestApproval,
    required this.isCancelled,
  });

  final void Function(TaskDetailsTelemetry telemetry) onTelemetry;
  final void Function(String content, String thinking) onAssistantDelta;
  final void Function(List<PlanTodo> todos) onTodosUpdated;
  final void Function(FileCardAction card) onFileCard;
  final void Function(ActivityLogEntry entry) onActivityLog;
  final Future<bool> Function(PendingApprovalRequest req) onRequestApproval;
  final bool Function() isCancelled;
}

class AgentRunResult {
  const AgentRunResult({
    required this.status,
    required this.finalText,
    required this.thinking,
    required this.fileCards,
    this.errorDetail,
  });

  final MessageStatus status;
  final String finalText;
  final String thinking;
  final List<FileCardAction> fileCards;
  final String? errorDetail;
}

/// Autonomous multi-turn coding agent runtime with 18 built-in tools,
/// MCP tool federation, supervised confirmation, 60% compaction, and stall recovery.
class AgentRuntime {
  AgentRuntime({
    required SandboxedFileSystem fs,
    required DatabaseService db,
    required ShellExecutor shell,
    required ContextBuilder contextBuilder,
    required LlmClient llm,
    required McpClient mcp,
    MemoryService? memory,
    SkillsManager? skills,
    GitService? git,
  }) : _fs = fs,
       _db = db,
       _shell = shell,
       _contextBuilder = contextBuilder,
       _llm = llm,
       _mcp = mcp,
       _memory = memory,
       _skills = skills,
       _git = git ?? GitService();

  final SandboxedFileSystem _fs;
  final DatabaseService _db;
  final ShellExecutor _shell;
  final ContextBuilder _contextBuilder;
  final LlmClient _llm;
  final McpClient _mcp;
  final MemoryService? _memory;
  final SkillsManager? _skills;
  final GitService _git;

  static const _uuid = Uuid();

  static List<Map<String, Object?>> builtInToolSchemas({
    required ExecutionMode mode,
  }) {
    final readOnlyTools = [
      _fnSchema(
        'read_file',
        'Read the UTF-8 contents of a file inside the project workspace.',
        {
          'type': 'object',
          'properties': {
            'path': {'type': 'string', 'description': 'Relative file path'},
          },
          'required': ['path'],
        },
      ),
      _fnSchema(
        'grep',
        'Search for a text or regex pattern across workspace files.',
        {
          'type': 'object',
          'properties': {
            'pattern': {'type': 'string'},
            'path': {
              'type': 'string',
              'description': 'Optional single file path',
            },
          },
          'required': ['pattern'],
        },
      ),
      _fnSchema(
        'glob',
        'Find files in the workspace matching a glob pattern like *.js or *.html.',
        {
          'type': 'object',
          'properties': {
            'pattern': {'type': 'string'},
          },
          'required': ['pattern'],
        },
      ),
      _fnSchema(
        'git_status',
        'Show git status (current branch plus staged, unstaged, and untracked files) for the project repository. Read-only; optionally scoped to one relative file path.',
        {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': 'Optional relative file path',
            },
          },
        },
      ),
      _fnSchema(
        'git_diff',
        'Show the working-tree diff, or the staged diff when staged is true. Read-only; optionally scoped to one relative file path.',
        {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': 'Optional relative file path',
            },
            'staged': {
              'type': 'boolean',
              'description': 'When true, diff staged changes (--cached)',
            },
          },
        },
      ),
      _fnSchema(
        'git_log',
        'Show recent commit history, newest first. Read-only; optionally scoped to one relative file path.',
        {
          'type': 'object',
          'properties': {
            'limit': {
              'type': 'integer',
              'description': 'Max commits to show (1-100, default 20)',
            },
            'path': {
              'type': 'string',
              'description': 'Optional relative file path',
            },
          },
        },
      ),
      _fnSchema(
        'git_branch',
        'List local and remote-tracking branches with upstream and latest commit info. Read-only.',
        {'type': 'object', 'properties': {}},
      ),
      _fnSchema(
        'git_config_get',
        'Read a git config value such as user.name or user.email. Read-only.',
        {
          'type': 'object',
          'properties': {
            'key': {'type': 'string', 'description': 'Config key, e.g. user.email'},
          },
          'required': ['key'],
        },
      ),
      _fnSchema(
        'todo_write',
        'Create or update the step-by-step plan checklist shown to the user.',
        {
          'type': 'object',
          'properties': {
            'todos': {
              'type': 'array',
              'items': {
                'type': 'object',
                'properties': {
                  'id': {'type': 'string'},
                  'title': {'type': 'string'},
                  'status': {
                    'type': 'string',
                    'enum': ['pending', 'inProgress', 'completed', 'blocked'],
                  },
                },
                'required': ['id', 'title', 'status'],
              },
            },
          },
          'required': ['todos'],
        },
      ),
      _fnSchema(
        'save_memory',
        'Save a persistent fact, decision, or coding preference to global or project Markdown memory.',
        {
          'type': 'object',
          'properties': {
            'scope': {
              'type': 'string',
              'enum': ['project', 'global'],
            },
            'title': {'type': 'string'},
            'content': {'type': 'string'},
          },
          'required': ['title', 'content'],
        },
      ),
      _fnSchema(
        'finish',
        'Complete the task and present a concise verified summary to the user.',
        {
          'type': 'object',
          'properties': {
            'summary': {'type': 'string'},
          },
          'required': ['summary'],
        },
      ),
    ];

    if (mode == ExecutionMode.plan) {
      return readOnlyTools;
    }

    return [
      ...readOnlyTools,
      _fnSchema(
        'write_file',
        'Create a new file or overwrite an existing file atomically with backup.',
        {
          'type': 'object',
          'properties': {
            'path': {'type': 'string', 'description': 'Relative file path'},
            'content': {'type': 'string', 'description': 'Full file content'},
          },
          'required': ['path', 'content'],
        },
      ),
      _fnSchema(
        'edit_file',
        'Surgically replace an exact target block inside an existing file.',
        {
          'type': 'object',
          'properties': {
            'path': {'type': 'string'},
            'target': {'type': 'string'},
            'replacement': {'type': 'string'},
          },
          'required': ['path', 'target', 'replacement'],
        },
      ),
      _fnSchema(
        'run_command',
        'Run a safe workspace shell command (ls, tree, validate, check-html, check-css, check-js, check-json, grep, wc).',
        {
          'type': 'object',
          'properties': {
            'command': {'type': 'string'},
          },
          'required': ['command'],
        },
      ),
      _fnSchema(
        'preview_check',
        'Run static HTML, CSS, JS, JSON, and link integrity checks across the project.',
        {'type': 'object', 'properties': {}},
      ),
      _fnSchema(
        'git_init',
        'Initialize a git repository in the project root if one does not exist yet. Safe to call when a repository already exists.',
        {'type': 'object', 'properties': {}},
      ),
      _fnSchema(
        'git_commit',
        'Stage changes and create a git commit with the given message. Stages only the listed paths when paths is non-empty, otherwise all changes. Only call when the user asks to commit.',
        {
          'type': 'object',
          'properties': {
            'message': {
              'type': 'string',
              'description': 'Commit message',
            },
            'paths': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': 'Optional relative file paths to stage and commit',
            },
            'addAll': {
              'type': 'boolean',
              'description':
                  'When true (default) and paths is empty, stage all changes with git add -A',
            },
          },
          'required': ['message'],
        },
      ),
      _fnSchema(
        'git_config_set',
        'Set a git committer identity value (only user.name or user.email are allowed). Use when a commit fails because identity is not configured.',
        {
          'type': 'object',
          'properties': {
            'key': {
              'type': 'string',
              'description': 'Must be user.name or user.email',
            },
            'value': {'type': 'string', 'description': 'Value to set'},
          },
          'required': ['key', 'value'],
        },
      ),
    ];
  }

  static Map<String, Object?> _fnSchema(
    String name,
    String description,
    Map<String, Object?> parameters,
  ) => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };

  Future<AgentRunResult> run({
    required String projectId,
    required String projectName,
    required String projectRoot,
    required ExecutionMode mode,
    required AiProviderConfig provider,
    required String? apiKey,
    required List<ChatMessage> history,
    required List<PlanTodo> initialTodos,
    required String userPrompt,
    required List<Attachment> attachments,
    required List<McpServerConfig> mcpServers,
    required Map<String, String> mcpTokens,
    required double compactionThreshold,
    required bool autoVerify,
    required AgentRunCallbacks callbacks,
    String customInstructions = '',
    String sessionCustomPrompt = '',
  }) async {
    final startedAt = DateTime.now();
    final touchedFiles = <String>{};
    final recentSteps = <String>[];
    final fileCards = <FileCardAction>[];
    var currentTodos = List<PlanTodo>.from(initialTodos);
    var telemetry = TaskDetailsTelemetry(
      isRunning: true,
      phase: 'Analyzing prompt',
      contextWindow: provider.contextWindow,
    );
    callbacks.onTelemetry(telemetry);

    final intent = IntentClassifier.classify(
      userPrompt,
      hasAttachments: attachments.isNotEmpty,
    );

    // Convert persisted history into LLM conversation turns.
    final turns = <Map<String, Object?>>[];
    for (final m in history) {
      if (m.role == MessageRole.user) {
        turns.add(
          LlmClient.buildUserTurn(
            prompt: m.content,
            attachments: m.attachments,
          ),
        );
      } else if (m.role == MessageRole.assistant && m.content.isNotEmpty) {
        turns.add({'role': 'assistant', 'content': m.content});
      }
    }
    turns.add(
      LlmClient.buildUserTurn(prompt: userPrompt, attachments: attachments),
    );

    // Build MCP tool routing map
    final mcpRouteMap = <String, ({McpServerConfig server, McpToolDef tool})>{};
    final mcpSchemas = <Map<String, Object?>>[];
    for (final server in mcpServers.where((s) => s.enabled)) {
      for (final tool in server.tools) {
        final fullName = 'mcp_${server.id}_${tool.name}';
        mcpRouteMap[fullName] = (server: server, tool: tool);
        mcpSchemas.add(
          _fnSchema(
            fullName,
            '[MCP:${server.name}] ${tool.description}',
            tool.inputSchema,
          ),
        );
      }
    }

    final toolSchemas = intent == PromptIntent.chat
        ? const <Map<String, Object?>>[]
        : [...builtInToolSchemas(mode: mode), ...mcpSchemas];

    final maxTurns = intent == PromptIntent.chat ? 1 : 18;
    final textAccumulator = StringBuffer();
    final thinkingAccumulator = StringBuffer();

    try {
      for (var step = 0; step < maxTurns; step++) {
        if (callbacks.isCancelled()) {
          return AgentRunResult(
            status: MessageStatus.blocked,
            finalText: textAccumulator.toString(),
            thinking: thinkingAccumulator.toString(),
            fileCards: fileCards,
            errorDetail: 'Stopped by user. Add instructions below to resume.',
          );
        }

        final memoryBlock =
            await _memory?.formatPromptMemoryBlock(projectId: projectId) ?? '';
        final loadedSkills = await _skills?.loadAll() ?? const <AgentSkill>[];
        final skillsBlock = SkillsManager.formatPromptSkillsBlock(
          skills: loadedSkills,
          userPrompt: userPrompt,
        );
        final ctx = await _contextBuilder.build(
          projectName: projectName,
          projectRoot: projectRoot,
          mode: mode,
          todos: currentTodos,
          conversationTurns: turns,
          contextWindow: provider.contextWindow,
          compactionThreshold: compactionThreshold,
          customInstructions: customInstructions,
          sessionCustomPrompt: sessionCustomPrompt,
          memoryBlock: memoryBlock,
          skillsBlock: skillsBlock,
        );

        if (ctx.wasCompacted) {
          callbacks.onActivityLog(
            ActivityLogEntry(
              id: _uuid.v4(),
              timestamp: DateTime.now(),
              category: 'COMPACT',
              title: '60% Context Compaction Triggered',
              detail:
                  'Compacted older tool outputs (~${ctx.estimatedTokens} tokens across ${ctx.fileCount} files).',
            ),
          );
        }

        telemetry = telemetry.copyWith(
          phase: intent == PromptIntent.chat
              ? 'Generating reply'
              : 'Turn ${step + 1} · Reasoning',
          elapsedSeconds: DateTime.now().difference(startedAt).inSeconds,
          contextFilesCount: ctx.fileCount,
          estimatedTokens: ctx.estimatedTokens,
          wasCompacted: ctx.wasCompacted,
          clearStreamingFile: true,
        );
        callbacks.onTelemetry(telemetry);

        final turnText = StringBuffer();
        final turnThinking = StringBuffer();

        final llmRes = await _llm.generate(
          provider: provider,
          apiKey: apiKey,
          systemPrompt: ctx.systemPrompt,
          messages: ctx.messages,
          tools: toolSchemas,
          isCancelled: callbacks.isCancelled,
          onDelta: (delta) {
            if (delta.textDelta.isNotEmpty) {
              turnText.write(delta.textDelta);
              callbacks.onAssistantDelta(
                '${textAccumulator.toString()}${turnText.toString()}',
                '${thinkingAccumulator.toString()}${turnThinking.toString()}',
              );
            }
            if (delta.thinkingDelta.isNotEmpty) {
              turnThinking.write(delta.thinkingDelta);
              callbacks.onAssistantDelta(
                '${textAccumulator.toString()}${turnText.toString()}',
                '${thinkingAccumulator.toString()}${turnThinking.toString()}',
              );
            }
            if (delta.activeToolName == 'write_file' ||
                delta.activeToolName == 'edit_file') {
              final pathMatch = RegExp(r'"path"\s*:\s*"([^"]+)"')
                  .firstMatch(delta.toolArgsSoFar);
              final fileLabel = pathMatch?.group(1) ?? 'file';
              final bytes = utf8.encode(delta.toolArgsSoFar).length;
              final lines = delta.toolArgsSoFar.split(r'\n').length;
              telemetry = telemetry.copyWith(
                phase: 'Streaming ${delta.activeToolName}',
                streamingFile: fileLabel,
                streamingBytes: bytes,
                streamingLines: lines,
                elapsedSeconds: DateTime.now().difference(startedAt).inSeconds,
              );
              callbacks.onTelemetry(telemetry);
            }
          },
        );

        await _db.recordUsage(
          providerId: provider.id,
          modelId: provider.selectedModel,
          promptTokens: llmRes.promptTokens,
          completionTokens: llmRes.completionTokens,
        );

        if (llmRes.thinking.isNotEmpty) {
          thinkingAccumulator.writeln(llmRes.thinking);
        }
        if (llmRes.content.isNotEmpty) {
          if (textAccumulator.isNotEmpty) textAccumulator.writeln();
          textAccumulator.write(llmRes.content);
          callbacks.onAssistantDelta(
            textAccumulator.toString(),
            thinkingAccumulator.toString(),
          );
        }

        callbacks.onActivityLog(
          ActivityLogEntry(
            id: _uuid.v4(),
            timestamp: DateTime.now(),
            category: 'LLM',
            title: '${provider.name} · ${provider.selectedModel}',
            detail:
                'finish=${llmRes.finishReason}, toolCalls=${llmRes.toolCalls.length}, tokens=${llmRes.promptTokens}+${llmRes.completionTokens}',
          ),
        );

        // No tool calls -> done or token-limit recovery.
        if (llmRes.toolCalls.isEmpty) {
          if (llmRes.finishReason == 'length' &&
              intent == PromptIntent.coding &&
              step < maxTurns - 1) {
            turns.add({'role': 'assistant', 'content': llmRes.content});
            turns.add({
              'role': 'user',
              'content': 'Your previous output hit the token limit. Continue cleanly from where you left off using tool calls.',
            });
            continue;
          }

          if (autoVerify &&
              mode == ExecutionMode.build &&
              fileCards.isNotEmpty) {
            final check = await _shell.execute(
              projectRoot: projectRoot,
              rawCommand: 'validate',
            );
            callbacks.onActivityLog(
              ActivityLogEntry(
                id: _uuid.v4(),
                timestamp: DateTime.now(),
                category: 'VERIFY',
                title: 'Auto-Verification (validate)',
                detail: check.output,
                isError: check.exitCode != 0,
              ),
            );
          }

          telemetry = telemetry.copyWith(
            isRunning: false,
            phase: 'Completed',
            clearStreamingFile: true,
            elapsedSeconds: DateTime.now().difference(startedAt).inSeconds,
          );
          callbacks.onTelemetry(telemetry);

          return AgentRunResult(
            status: MessageStatus.done,
            finalText: textAccumulator.toString().trim(),
            thinking: thinkingAccumulator.toString().trim(),
            fileCards: fileCards,
          );
        }

        // Record assistant tool_calls turn
        turns.add({
          'role': 'assistant',
          'content': llmRes.content,
          'tool_calls': llmRes.toolCalls
              .map(
                (tc) => {
                  'id': tc.id,
                  'type': 'function',
                  'function': {'name': tc.name, 'arguments': tc.rawArguments},
                },
              )
              .toList(),
        });

        var finishedByTool = false;

        for (final call in llmRes.toolCalls) {
          if (callbacks.isCancelled()) break;

          final args = ToolJsonRepairer.parseOrRepair(call.rawArguments);
          telemetry = telemetry.copyWith(
            phase: 'Running ${call.name}',
            elapsedSeconds: DateTime.now().difference(startedAt).inSeconds,
          );
          callbacks.onTelemetry(telemetry);

          // Supervised confirmation gate for mutating or command tools.
          if (mode == ExecutionMode.supervised &&
              (call.name == 'write_file' ||
                  call.name == 'edit_file' ||
                  call.name == 'run_command' ||
                  call.name == 'git_init' ||
                  call.name == 'git_commit' ||
                  call.name == 'git_config_set')) {
            final approved = await callbacks.onRequestApproval(
              PendingApprovalRequest(
                id: call.id,
                toolName: call.name,
                summary:
                    '${call.name} on ${args['path'] ?? args['command'] ?? args['message'] ?? args['key'] ?? 'workspace'}',
                argumentsJson: const JsonEncoder.withIndent('  ').convert(args),
              ),
            );
            if (!approved) {
              turns.add({
                'role': 'tool',
                'tool_call_id': call.id,
                'name': call.name,
                'content': 'Action rejected by user in Supervised mode.',
              });
              recentSteps.add('Skipped ${call.name} (rejected)');
              continue;
            }
          }

          final toolOut = await _executeTool(
            callName: call.name,
            args: args,
            projectId: projectId,
            projectRoot: projectRoot,
            mode: mode,
            mcpRouteMap: mcpRouteMap,
            mcpTokens: mcpTokens,
            onTodos: (todos) {
              currentTodos = todos;
              callbacks.onTodosUpdated(todos);
            },
            onCard: (card) {
              touchedFiles.add(card.relativePath);
              fileCards.add(card);
              callbacks.onFileCard(card);
            },
            onFinished: () => finishedByTool = true,
          );

          recentSteps.add('${call.name} -> ${toolOut.shortNote}');
          telemetry = telemetry.copyWith(
            touchedFiles: touchedFiles.toList(),
            recentSteps: recentSteps.length > 8
                ? recentSteps.sublist(recentSteps.length - 8)
                : List<String>.from(recentSteps),
          );
          callbacks.onTelemetry(telemetry);

          callbacks.onActivityLog(
            ActivityLogEntry(
              id: _uuid.v4(),
              timestamp: DateTime.now(),
              category: mcpRouteMap.containsKey(call.name) ? 'MCP' : 'TOOL',
              title:
                  '${call.name} (${args['path'] ?? args['command'] ?? args['message'] ?? args['key'] ?? ''})',
              detail: toolOut.output.length > 400
                  ? '${toolOut.output.substring(0, 400)}...'
                  : toolOut.output,
              isError: toolOut.isError,
            ),
          );

          turns.add({
            'role': 'tool',
            'tool_call_id': call.id,
            'name': call.name,
            'content': toolOut.output,
          });
        }

        if (finishedByTool) {
          telemetry = telemetry.copyWith(
            isRunning: false,
            phase: 'Verified & Finished',
            clearStreamingFile: true,
            elapsedSeconds: DateTime.now().difference(startedAt).inSeconds,
          );
          callbacks.onTelemetry(telemetry);
          return AgentRunResult(
            status: MessageStatus.done,
            finalText: textAccumulator.toString().trim(),
            thinking: thinkingAccumulator.toString().trim(),
            fileCards: fileCards,
          );
        }
      }

      // Max turns reached — mid-plan stall recovery with Retry Input
      telemetry = telemetry.copyWith(
        isRunning: false,
        phase: 'Paused (Turn Limit)',
        clearStreamingFile: true,
      );
      callbacks.onTelemetry(telemetry);
      return AgentRunResult(
        status: MessageStatus.blocked,
        finalText: textAccumulator.toString().trim(),
        thinking: thinkingAccumulator.toString().trim(),
        fileCards: fileCards,
        errorDetail:
            'Reached max turns ($maxTurns) mid-plan. Enter instructions below to continue.',
      );
    } catch (e) {
      telemetry = telemetry.copyWith(
        isRunning: false,
        phase: 'Failed',
        clearStreamingFile: true,
      );
      callbacks.onTelemetry(telemetry);
      return AgentRunResult(
        status: MessageStatus.failed,
        finalText: textAccumulator.toString().trim(),
        thinking: thinkingAccumulator.toString().trim(),
        fileCards: fileCards,
        errorDetail: e.toString(),
      );
    }
  }

  Future<({String output, String shortNote, bool isError})> _executeTool({
    required String callName,
    required Map<String, Object?> args,
    required String projectId,
    required String projectRoot,
    required ExecutionMode mode,
    required Map<String, ({McpServerConfig server, McpToolDef tool})>
    mcpRouteMap,
    required Map<String, String> mcpTokens,
    required void Function(List<PlanTodo>) onTodos,
    required void Function(FileCardAction) onCard,
    required void Function() onFinished,
  }) async {
    try {
      if (mcpRouteMap.containsKey(callName)) {
        final route = mcpRouteMap[callName]!;
        final out = await _mcp.callTool(
          server: route.server,
          toolName: route.tool.name,
          arguments: args,
          bearerToken: mcpTokens[route.server.id],
        );
        return (output: out, shortNote: 'MCP ok', isError: false);
      }

      switch (callName) {
        case 'read_file':
          final path = (args['path'] as String?) ?? '';
          final content = await _fs.readFile(projectRoot, path);
          return (
            output: content,
            shortNote: 'read $path (${content.length} chars)',
            isError: false,
          );

        case 'write_file':
          if (mode == ExecutionMode.plan) {
            return (
              output: 'Blocked: write_file is disabled in Plan mode.',
              shortNote: 'blocked in Plan mode',
              isError: true,
            );
          }
          final path = (args['path'] as String?) ?? '';
          final content = (args['content'] as String?) ?? '';
          final existed = await _fs.exists(projectRoot, path);
          final prev = existed ? await _fs.readFile(projectRoot, path) : '';
          final backup = await _fs.writeFileAtomic(
            projectId: projectId,
            projectRoot: projectRoot,
            relativePath: path,
            content: content,
            reason: 'Agent write_file',
          );
          final diff = SurgicalEditEngine.buildUnifiedDiff(
            before: prev,
            after: content,
            filePath: path,
          );
          onCard(
            FileCardAction(
              relativePath: path,
              operation: existed ? 'Edited' : 'Created',
              addedLines: diff.added,
              removedLines: diff.removed,
              backupId: backup?.id,
              unifiedDiff: diff.diff,
            ),
          );
          return (
            output: 'Wrote $path (+${diff.added} / -${diff.removed} lines).',
            shortNote: '${existed ? 'updated' : 'created'} $path',
            isError: false,
          );

        case 'edit_file':
          if (mode == ExecutionMode.plan) {
            return (
              output: 'Blocked: edit_file is disabled in Plan mode.',
              shortNote: 'blocked in Plan mode',
              isError: true,
            );
          }
          final path = (args['path'] as String?) ?? '';
          final target = (args['target'] as String?) ?? '';
          final replacement = (args['replacement'] as String?) ?? '';
          final original = await _fs.readFile(projectRoot, path);
          final result = SurgicalEditEngine.applyEdit(
            originalContent: original,
            target: target,
            replacement: replacement,
            filePath: path,
          );
          if (!result.success) {
            return (
              output: result.error ?? 'Edit failed',
              shortNote: 'edit failed',
              isError: true,
            );
          }
          final backup = await _fs.writeFileAtomic(
            projectId: projectId,
            projectRoot: projectRoot,
            relativePath: path,
            content: result.updatedContent,
            reason: 'Agent edit_file',
          );
          onCard(
            FileCardAction(
              relativePath: path,
              operation: 'Edited',
              addedLines: result.addedLines,
              removedLines: result.removedLines,
              backupId: backup?.id,
              unifiedDiff: result.unifiedDiff,
            ),
          );
          return (
            output:
                'Edited $path (+${result.addedLines} / -${result.removedLines} lines).',
            shortNote: 'edited $path',
            isError: false,
          );

        case 'grep':
          final pattern = (args['pattern'] as String?) ?? '';
          final path = args['path'] as String?;
          final cmd = path != null && path.isNotEmpty
              ? 'grep "$pattern" "$path"'
              : 'grep "$pattern"';
          final res = await _shell.execute(
            projectRoot: projectRoot,
            rawCommand: cmd,
          );
          return (
            output: res.output,
            shortNote: 'grep "$pattern"',
            isError: res.exitCode > 1,
          );

        case 'glob':
          final pattern = (args['pattern'] as String?) ?? '*';
          final res = await _shell.execute(
            projectRoot: projectRoot,
            rawCommand: 'find -name "$pattern"',
          );
          return (
            output: res.output,
            shortNote: 'glob $pattern',
            isError: false,
          );

        case 'run_command':
          final cmd = (args['command'] as String?) ?? '';
          final res = await _shell.execute(
            projectRoot: projectRoot,
            rawCommand: cmd,
          );
          return (
            output: res.output,
            shortNote: '$cmd (exit ${res.exitCode})',
            isError: res.exitCode != 0,
          );

        case 'preview_check':
          final res = await _shell.execute(
            projectRoot: projectRoot,
            rawCommand: 'validate',
          );
          return (
            output: res.output,
            shortNote: res.exitCode == 0
                ? 'checks passed'
                : 'checks found issues',
            isError: res.exitCode != 0,
          );

        case 'git_status':
          final path = (args['path'] as String?)?.trim();
          final res = await _git.status(
            projectRoot,
            path: path == null || path.isEmpty ? null : path,
          );
          return (
            output: res.output,
            shortNote: res.exitCode == 0 ? 'git status' : 'git status failed',
            isError: res.isError,
          );

        case 'git_diff':
          final path = (args['path'] as String?)?.trim();
          final staged = args['staged'] == true;
          final res = await _git.diff(
            projectRoot,
            path: path == null || path.isEmpty ? null : path,
            staged: staged,
          );
          return (
            output: res.output,
            shortNote: staged ? 'git diff --cached' : 'git diff',
            isError: res.isError,
          );

        case 'git_init':
          if (mode == ExecutionMode.plan) {
            return (
              output: 'Blocked: git_init is disabled in Plan mode.',
              shortNote: 'blocked in Plan mode',
              isError: true,
            );
          }
          final res = await _git.init(projectRoot);
          return (
            output: res.output,
            shortNote: res.exitCode == 0
                ? 'git repository ready'
                : 'git_init failed',
            isError: res.isError,
          );

        case 'git_commit':
          if (mode == ExecutionMode.plan) {
            return (
              output: 'Blocked: git_commit is disabled in Plan mode.',
              shortNote: 'blocked in Plan mode',
              isError: true,
            );
          }
          final message = (args['message'] as String?) ?? '';
          final rawPaths = (args['paths'] as List<dynamic>?) ?? const [];
          final paths = rawPaths
              .whereType<String>()
              .where((p) => p.trim().isNotEmpty)
              .toList();
          final addAll = args['addAll'] != false;
          final res = await _git.commit(
            projectRoot,
            message: message,
            paths: paths,
            addAll: addAll,
          );
          return (
            output: res.output,
            shortNote: res.exitCode == 0
                ? 'committed "${message.trim()}"'
                : 'git_commit failed',
            isError: res.isError,
          );

        case 'git_log':
          final rawLimit = (args['limit'] as num?)?.toInt() ?? 20;
          final path = (args['path'] as String?)?.trim();
          final res = await _git.log(
            projectRoot,
            limit: rawLimit,
            path: path == null || path.isEmpty ? null : path,
          );
          return (
            output: res.output,
            shortNote: 'git log',
            isError: res.isError,
          );

        case 'git_branch':
          final res = await _git.branches(projectRoot);
          return (
            output: res.output,
            shortNote: 'git branch',
            isError: res.isError,
          );

        case 'git_config_get':
          final key = (args['key'] as String?) ?? '';
          final res = await _git.configGet(projectRoot, key);
          return (
            output: res.output,
            shortNote: 'git config $key',
            isError: res.isError,
          );

        case 'git_config_set':
          if (mode == ExecutionMode.plan) {
            return (
              output: 'Blocked: git_config_set is disabled in Plan mode.',
              shortNote: 'blocked in Plan mode',
              isError: true,
            );
          }
          final key = (args['key'] as String?) ?? '';
          final value = (args['value'] as String?) ?? '';
          final res = await _git.configSet(
            projectRoot,
            key: key,
            value: value,
          );
          return (
            output: res.output,
            shortNote: res.exitCode == 0
                ? 'set git config $key'
                : 'git_config_set failed',
            isError: res.isError,
          );

        case 'todo_write':
          final rawTodos = (args['todos'] as List<dynamic>?) ?? const [];
          final parsed = rawTodos
              .whereType<Map>()
              .map((t) => PlanTodo.fromJson(Map<String, Object?>.from(t)))
              .toList();
          onTodos(parsed);
          return (
            output: 'Updated plan checklist (${parsed.length} items).',
            shortNote: '${parsed.length} todos',
            isError: false,
          );

        case 'save_memory':
          final scope = MemoryScope.fromId(args['scope'] as String?);
          final title = (args['title'] as String?) ?? 'Agent Note';
          final content = (args['content'] as String?) ?? '';
          if (_memory != null && content.trim().isNotEmpty) {
            await _memory.saveMemory(
              scope: scope,
              projectId: projectId,
              projectRoot: projectRoot,
              title: title,
              content: content,
            );
            return (
              output: 'Saved ${scope.name} memory "$title".',
              shortNote: 'saved memory',
              isError: false,
            );
          }
          return (
            output: 'Memory not saved (empty content or service unavailable).',
            shortNote: 'memory skipped',
            isError: true,
          );

        case 'finish':
          onFinished();
          final summary = (args['summary'] as String?) ?? 'Task completed.';
          return (output: summary, shortNote: 'finished', isError: false);

        default:
          return (
            output: 'Unknown tool "$callName".',
            shortNote: 'unknown tool',
            isError: true,
          );
      }
    } catch (e) {
      return (output: 'Tool error: $e', shortNote: 'error', isError: true);
    }
  }
}
