import 'linux_env_service.dart';

/// Result of a git invocation, mirroring the workspace shell result shape.
class GitCommandResult {
  const GitCommandResult({required this.output, required this.exitCode});

  final String output;
  final int exitCode;

  bool get isError => exitCode != 0;
}

/// Runs a shell command string inside [workingDirectory] and reports its
/// combined output + exit code. The production implementation shells out
/// through the bundled Linux environment (Termux prefix) via
/// [LinuxEnvService.executeCommand]; tests inject a fake runner.
typedef GitCommandRunner =
    Future<GitCommandResult> Function(
      String command, {
      required String workingDirectory,
    });

/// Git operations for the agent runtime, executed through the app's native
/// Linux shell (where `git` lives in the Termux prefix on Android).
///
/// Only a fixed, safe command surface is exposed: `status`, `diff`, `init`,
/// and `add` + `commit`. Every path / message argument is shell-quoted and
/// validated so model-supplied values cannot inject extra shell syntax or
/// git options.
class GitService {
  GitService({GitCommandRunner? runner, LinuxEnvService? linuxEnv})
    : _runner =
          runner ??
          ((String command, {required String workingDirectory}) async {
            final env = linuxEnv ?? LinuxEnvService();
            final res = await env.executeCommand(
              command: command,
              workingDir: workingDirectory,
            );
            return GitCommandResult(output: res.output, exitCode: res.exitCode);
          });

  final GitCommandRunner _runner;

  /// Maximum diff payload returned to the model before truncation.
  static const maxDiffChars = 16000;

  /// Single-quote a value for safe interpolation into a POSIX shell command.
  static String shellQuote(String value) =>
      "'${value.replaceAll("'", r"'\''")}'";

  /// A path is safe to pass to git when it is relative, stays inside the
  /// workspace, and cannot be mistaken for a git option.
  static bool isSafeRelativePath(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.startsWith('-')) return false;
    if (trimmed.startsWith('/') || trimmed.contains('://')) return false;
    final segments = trimmed.replaceAll('\\', '/').split('/');
    if (segments.any((s) => s == '..')) return false;
    return true;
  }

  static GitCommandResult _invalid(String message) =>
      GitCommandResult(output: 'Invalid argument: $message', exitCode: 2);

  /// Rewrites common raw git failures into actionable guidance for the agent.
  GitCommandResult _mapResult(GitCommandResult res) {
    if (res.exitCode == 0) return res;
    final out = res.output;
    if (out.contains('not a git repository')) {
      return GitCommandResult(
        output:
            'This project is not a git repository yet. '
            'Call git_init first, or ask the user to initialize one.\n\n$out',
        exitCode: res.exitCode,
      );
    }
    if (res.exitCode == 127 ||
        out.contains('git: not found') ||
        out.contains('git: command not found')) {
      return GitCommandResult(
        output:
            'git is not available in the CodePulse Linux environment. '
            'Install the environment from Bootstrap / Linux Environment '
            'settings, then retry.\n\n$out',
        exitCode: res.exitCode,
      );
    }
    return res;
  }

  Future<GitCommandResult> _run(
    String projectRoot,
    String command,
  ) async {
    final res = await _runner(command, workingDirectory: projectRoot);
    return _mapResult(res);
  }

  /// `git status --short --branch` for the repository at [projectRoot],
  /// optionally scoped to a single relative [path].
  Future<GitCommandResult> status(String projectRoot, {String? path}) async {
    final buffer = StringBuffer('git status --short --branch');
    if (path != null && path.trim().isNotEmpty) {
      if (!isSafeRelativePath(path)) {
        return _invalid(
          'git_status path must be a relative workspace path without '
          '".." segments or a leading "-": "$path"',
        );
      }
      buffer.write(' -- ${shellQuote(path.trim())}');
    }
    return _run(projectRoot, buffer.toString());
  }

  /// Working-tree diff (or staged diff when [staged] is true), optionally
  /// scoped to a single relative [path]. Oversized diffs are truncated.
  Future<GitCommandResult> diff(
    String projectRoot, {
    String? path,
    bool staged = false,
  }) async {
    final buffer = StringBuffer('git diff --no-color');
    if (staged) buffer.write(' --cached');
    if (path != null && path.trim().isNotEmpty) {
      if (!isSafeRelativePath(path)) {
        return _invalid(
          'git_diff path must be a relative workspace path without '
          '".." segments or a leading "-": "$path"',
        );
      }
      buffer.write(' -- ${shellQuote(path.trim())}');
    }
    final res = await _run(projectRoot, buffer.toString());
    if (res.exitCode == 0 && res.output.length > maxDiffChars) {
      return GitCommandResult(
        output:
            '${res.output.substring(0, maxDiffChars)}\n'
            '... [diff truncated, ${res.output.length - maxDiffChars} more chars]',
        exitCode: res.exitCode,
      );
    }
    return res;
  }

  /// `git init` in [projectRoot]. Idempotent when already a repository.
  Future<GitCommandResult> init(String projectRoot) =>
      _run(projectRoot, 'git init');

  /// Stages changes and creates a commit with [message].
  ///
  /// When [paths] is non-empty only those relative paths are staged and
  /// committed; otherwise everything is staged (`git add -A`) when [addAll]
  /// is true, or only already-staged changes are committed when false.
  Future<GitCommandResult> commit(
    String projectRoot, {
    required String message,
    List<String> paths = const [],
    bool addAll = true,
  }) async {
    final cleanMessage = message.trim();
    if (cleanMessage.isEmpty) {
      return _invalid('git_commit requires a non-empty message.');
    }
    for (final path in paths) {
      if (!isSafeRelativePath(path)) {
        return _invalid(
          'git_commit paths must be relative workspace paths without '
          '".." segments or a leading "-": "$path"',
        );
      }
    }

    if (paths.isNotEmpty) {
      final quoted = paths.map((p) => shellQuote(p.trim())).join(' ');
      final addRes = await _run(projectRoot, 'git add -- $quoted');
      if (addRes.isError) return addRes;
    } else if (addAll) {
      final addRes = await _run(projectRoot, 'git add -A');
      if (addRes.isError) return addRes;
    }

    final buffer = StringBuffer(
      'git -c commit.gpgsign=false commit -m ${shellQuote(cleanMessage)}',
    );
    if (paths.isNotEmpty) {
      final quoted = paths.map((p) => shellQuote(p.trim())).join(' ');
      buffer.write(' -- $quoted');
    }
    return _run(projectRoot, buffer.toString());
  }
}
