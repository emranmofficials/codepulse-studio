import '../models/agent_models.dart';

class SlashCommandDef {
  const SlashCommandDef({
    required this.command,
    required this.title,
    required this.description,
    required this.promptPrefix,
    this.suggestedMode,
  });

  final String command;
  final String title;
  final String description;
  final String promptPrefix;
  final ExecutionMode? suggestedMode;
}

class PromptExpansionResult {
  const PromptExpansionResult({
    required this.expandedPrompt,
    this.matchedCommand,
    this.suggestedMode,
    this.memoryToSave,
    this.requestCompaction = false,
  });

  final String expandedPrompt;
  final String? matchedCommand;
  final ExecutionMode? suggestedMode;
  final String? memoryToSave;
  final bool requestCompaction;
}

/// AntiGem-style slash command registry and prompt expander (`/review`, `/fix`,
/// `/plan`, `/test`, `/refactor`, `/explain`, `/security`, `/remember`, `/compact`).
class PromptExpander {
  PromptExpander._();

  static const List<SlashCommandDef> commands = [
    SlashCommandDef(
      command: '/plan',
      title: 'Architectural Plan',
      description: 'Break task into ordered implementation steps without premature edits',
      promptPrefix:
          'Analyze the codebase first, produce a step-by-step implementation plan using todo_write, and highlight risks or edge cases before editing:',
      suggestedMode: ExecutionMode.plan,
    ),
    SlashCommandDef(
      command: '/review',
      title: 'Code Review',
      description: 'Audit workspace code for bugs, security gaps, and quality improvements',
      promptPrefix:
          'Perform a thorough code review of the relevant workspace files. Report correctness bugs, edge cases, UI/a11y issues, and performance findings with exact file paths:',
    ),
    SlashCommandDef(
      command: '/fix',
      title: 'Diagnose & Fix',
      description: 'Inspect failing behavior, apply surgical fixes, and verify',
      promptPrefix:
          'Diagnose the root cause by reading the affected files, apply clean surgical edits, and run validate / preview_check to verify:',
      suggestedMode: ExecutionMode.build,
    ),
    SlashCommandDef(
      command: '/test',
      title: 'Validate & Test',
      description: 'Run workspace validation checks and verify runtime behavior',
      promptPrefix:
          'Run workspace validation checks (validate, preview_check, check-html/css/js/json), inspect any failures, and verify end-to-end correctness:',
    ),
    SlashCommandDef(
      command: '/refactor',
      title: 'Clean Refactor',
      description: 'Extract shared helpers and simplify structure while keeping behavior intact',
      promptPrefix:
          'Refactor the code cleanly to eliminate duplication and improve modularity without altering existing external behavior:',
    ),
    SlashCommandDef(
      command: '/explain',
      title: 'Explain Architecture',
      description: 'Concise code walkthrough of data flow and components',
      promptPrefix:
          'Inspect the relevant files and give a concise, structured walkthrough of how components, state, and data flow work:',
    ),
    SlashCommandDef(
      command: '/security',
      title: 'Security Audit',
      description: 'Check XSS, injection, secret exposure, and unsafe storage patterns',
      promptPrefix:
          'Audit this workspace for security vulnerabilities (XSS, unsafe innerHTML, secret leaks, input validation, path handling) and summarize concrete fixes:',
    ),
    SlashCommandDef(
      command: '/remember',
      title: 'Save Agent Memory',
      description: 'Persist a fact or coding rule into project Markdown memory',
      promptPrefix: 'Save this note into persistent agent memory:',
    ),
    SlashCommandDef(
      command: '/compact',
      title: 'Compact Context',
      description: 'Summarize conversation progress and trim stale tool outputs',
      promptPrefix:
          'Summarize the current progress, decisions made, and open tasks concisely so we can continue cleanly with minimal context:',
    ),
  ];

  static List<SlashCommandDef> matchPrefix(String input) {
    final trimmed = input.trimLeft();
    if (!trimmed.startsWith('/')) return const [];
    final firstToken = trimmed.split(RegExp(r'\s+')).first.toLowerCase();
    return commands
        .where((c) => c.command.startsWith(firstToken))
        .toList();
  }

  static PromptExpansionResult expand(String rawInput) {
    final trimmed = rawInput.trim();
    if (!trimmed.startsWith('/')) {
      return PromptExpansionResult(expandedPrompt: trimmed);
    }

    final spaceIdx = trimmed.indexOf(RegExp(r'\s'));
    final cmdToken =
        (spaceIdx == -1 ? trimmed : trimmed.substring(0, spaceIdx)).toLowerCase();
    final rest = spaceIdx == -1 ? '' : trimmed.substring(spaceIdx + 1).trim();

    if (cmdToken == '/remember') {
      return PromptExpansionResult(
        expandedPrompt: rest.isEmpty
            ? 'Review the conversation and save important project rules via save_memory.'
            : 'Remember for future sessions: $rest',
        matchedCommand: '/remember',
        memoryToSave: rest.isEmpty ? null : rest,
      );
    }

    if (cmdToken == '/compact') {
      return PromptExpansionResult(
        expandedPrompt: rest.isEmpty
            ? commands.firstWhere((c) => c.command == '/compact').promptPrefix
            : '${commands.firstWhere((c) => c.command == '/compact').promptPrefix}\n\nFocus: $rest',
        matchedCommand: '/compact',
        requestCompaction: true,
      );
    }

    for (final def in commands) {
      if (def.command == cmdToken) {
        final body = rest.isEmpty
            ? def.promptPrefix
            : '${def.promptPrefix}\n\nUser target: $rest';
        return PromptExpansionResult(
          expandedPrompt: body,
          matchedCommand: def.command,
          suggestedMode: def.suggestedMode,
        );
      }
    }

    return PromptExpansionResult(expandedPrompt: trimmed);
  }
}
