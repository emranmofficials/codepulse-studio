/// Persistent terminal sessions backed by tmux inside the bundled Linux env.
///
/// The native bridge executes one-shot shell commands (no raw PTY handle in
/// Dart), so a real PTY is obtained by keeping a tmux session alive and
/// controlling it: `new-session`, `capture-pane`, `send-keys`, `kill-session`.
/// This mirrors AntiGem's LocalPtySession/TmuxControlParser model without
/// native JNI/NDK work.
library;

import 'linux_env_service.dart';

class TmuxCommandResult {
  const TmuxCommandResult({required this.output, required this.exitCode});

  final String output;
  final int exitCode;

  bool get isError => exitCode != 0;
}

class TmuxSessionInfo {
  const TmuxSessionInfo({
    required this.name,
    required this.windows,
    required this.attached,
  });

  final String name;
  final int windows;
  final bool attached;

  static TmuxSessionInfo? parse(String line) {
    final parts = line.trim().split('|');
    if (parts.length < 3) return null;
    final name = parts[0].trim();
    if (name.isEmpty) return null;
    return TmuxSessionInfo(
      name: name,
      windows: int.tryParse(parts[1].trim()) ?? 0,
      attached: parts[2].trim() == '1',
    );
  }
}

typedef TmuxCommandRunner =
    Future<TmuxCommandResult> Function(
      String command, {
      required String workingDirectory,
      int timeoutSeconds,
    });

/// Controls tmux sessions for interactive terminals.
class TmuxService {
  TmuxService({TmuxCommandRunner? runner, LinuxEnvService? linuxEnv})
    : _runner =
          runner ??
          ((String command,
              {required String workingDirectory,
              int timeoutSeconds = 30}) async {
            final env = linuxEnv ?? LinuxEnvService();
            final res = await env.executeCommand(
              command: command,
              workingDir: workingDirectory,
              timeoutSeconds: timeoutSeconds,
            );
            return TmuxCommandResult(
              output: res.output,
              exitCode: res.exitCode,
            );
          });

  final TmuxCommandRunner _runner;

  /// Session names are namespaced so CodePulse never touches the user's
  /// unrelated tmux sessions.
  static const sessionPrefix = 'cp_';

  /// Keys the UI/agent may send. Anything else is rejected so a key name can
  /// never be smuggled in as a tmux argument.
  static const allowedKeys = {
    'Enter',
    'Tab',
    'Escape',
    'BSpace',
    'Up',
    'Down',
    'Left',
    'Right',
    'Home',
    'End',
    'PageUp',
    'PageDown',
    'C-c',
    'C-d',
    'C-l',
    'C-z',
    'C-a',
    'C-e',
    'C-u',
    'C-k',
  };

  static String shellQuote(String value) =>
      "'${value.replaceAll("'", r"'\''")}'";

  /// Derives a safe tmux session name from a project id.
  static String sessionNameFor(String projectId) {
    final cleaned = projectId
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    final trimmed = cleaned.length > 40 ? cleaned.substring(0, 40) : cleaned;
    return '$sessionPrefix${trimmed.isEmpty ? 'default' : trimmed}';
  }

  static bool isOwnedSession(String name) => name.startsWith(sessionPrefix);

  /// True when tmux is reachable from the Linux environment.
  Future<bool> isAvailable(String projectRoot) async {
    final res = await _runner(
      'command -v tmux >/dev/null 2>&1 && echo yes || echo no',
      workingDirectory: projectRoot,
    );
    return res.output.trim().endsWith('yes');
  }

  /// Installs tmux through pkg/apt inside the Linux environment.
  Future<TmuxCommandResult> install(String projectRoot) => _runner(
    'pkg install -y tmux 2>/dev/null || apt-get install -y tmux',
    workingDirectory: projectRoot,
    timeoutSeconds: 300,
  );

  /// Lists CodePulse-owned sessions (prefix filtered).
  Future<({List<TmuxSessionInfo> sessions, TmuxCommandResult result})>
  listSessions(String projectRoot) async {
    final res = await _runner(
      "tmux list-sessions -F '#{session_name}|#{session_windows}|#{session_attached}' 2>/dev/null",
      workingDirectory: projectRoot,
    );
    final sessions = <TmuxSessionInfo>[];
    for (final line in res.output.split('\n')) {
      final info = TmuxSessionInfo.parse(line);
      if (info != null && isOwnedSession(info.name)) sessions.add(info);
    }
    return (sessions: sessions, result: res);
  }

  /// Creates [sessionName] detached when it does not exist yet.
  Future<TmuxCommandResult> ensureSession(
    String projectRoot, {
    required String sessionName,
    int cols = 200,
    int rows = 50,
  }) async {
    if (!isOwnedSession(sessionName)) {
      return const TmuxCommandResult(
        output: 'Refusing to manage a non-CodePulse tmux session.',
        exitCode: 2,
      );
    }
    final quoted = shellQuote(sessionName);
    return _runner(
      'tmux has-session -t $quoted 2>/dev/null || '
      'tmux new-session -d -s $quoted -x ${cols.clamp(40, 400)} '
      '-y ${rows.clamp(10, 200)}',
      workingDirectory: projectRoot,
    );
  }

  /// Captures the visible pane plus [historyLines] of scrollback.
  Future<TmuxCommandResult> capturePane(
    String projectRoot, {
    required String sessionName,
    int historyLines = 500,
  }) async {
    if (!isOwnedSession(sessionName)) {
      return const TmuxCommandResult(
        output: 'Refusing to capture a non-CodePulse tmux session.',
        exitCode: 2,
      );
    }
    return _runner(
      'tmux capture-pane -p -t ${shellQuote(sessionName)} '
      '-S -${historyLines.clamp(0, 5000)}',
      workingDirectory: projectRoot,
    );
  }

  /// Types [text] literally into the session, pressing Enter after each line.
  /// Literal mode (-l) prevents tmux from interpreting text as key names.
  Future<TmuxCommandResult> sendText(
    String projectRoot, {
    required String sessionName,
    required String text,
  }) async {
    if (!isOwnedSession(sessionName)) {
      return const TmuxCommandResult(
        output: 'Refusing to send to a non-CodePulse tmux session.',
        exitCode: 2,
      );
    }
    final quoted = shellQuote(sessionName);
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final parts = <String>[];
    for (final line in lines) {
      if (line.trim().isNotEmpty) {
        parts.add(
          'tmux send-keys -t $quoted -l -- ${shellQuote(line)}',
        );
      }
      parts.add('tmux send-keys -t $quoted Enter');
    }
    return _runner(parts.join(' && '), workingDirectory: projectRoot);
  }

  /// Sends a single named key (whitelist enforced).
  Future<TmuxCommandResult> sendKey(
    String projectRoot, {
    required String sessionName,
    required String key,
  }) async {
    if (!isOwnedSession(sessionName)) {
      return const TmuxCommandResult(
        output: 'Refusing to send to a non-CodePulse tmux session.',
        exitCode: 2,
      );
    }
    if (!allowedKeys.contains(key)) {
      return TmuxCommandResult(
        output: 'Unsupported key "$key". Allowed: ${allowedKeys.join(', ')}',
        exitCode: 2,
      );
    }
    return _runner(
      'tmux send-keys -t ${shellQuote(sessionName)} $key',
      workingDirectory: projectRoot,
    );
  }

  Future<TmuxCommandResult> killSession(
    String projectRoot, {
    required String sessionName,
  }) async {
    if (!isOwnedSession(sessionName)) {
      return const TmuxCommandResult(
        output: 'Refusing to kill a non-CodePulse tmux session.',
        exitCode: 2,
      );
    }
    return _runner(
      'tmux kill-session -t ${shellQuote(sessionName)} 2>/dev/null || true',
      workingDirectory: projectRoot,
    );
  }
}
