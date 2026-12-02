import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../core/storage/sandboxed_fs.dart';

class ShellCommandResult {
  const ShellCommandResult({
    required this.output,
    required this.exitCode,
  });

  final String output;
  final int exitCode;
}

/// Executes safe, sandboxed workspace shell inspection & validation commands
/// (commands, help, ls, tree, pwd, cat, head, tail, wc, grep, find, validate,
/// lint, check-html, check-css, check-js, check-json).
class ShellExecutor {
  ShellExecutor({required SandboxedFileSystem fs}) : _fs = fs;

  final SandboxedFileSystem _fs;

  static const availableCommands = <String, String>{
    'commands': 'List all available workspace shell commands',
    'help': 'Show shell usage and command list',
    'ls': 'List files in project root or subdirectory (ls [dir])',
    'tree': 'Display hierarchical project file tree',
    'pwd': 'Print active workspace root path',
    'cat <file>': 'Print full contents of a file',
    'head [-n N] <file>': 'Print first N lines of a file (default 20)',
    'tail [-n N] <file>': 'Print last N lines of a file (default 20)',
    'wc [file]': 'Count lines, words, and bytes',
    'grep <pattern> [file]': 'Search text/regex across workspace files',
    'find [-name *.ext]': 'Find files matching a glob pattern',
    'validate': 'Run static syntax & reference checks across workspace',
    'lint': 'Alias for validate',
    'check-html': 'Validate HTML markup, viewport meta, and local links',
    'check-css': 'Validate CSS syntax and balanced braces',
    'check-js': 'Validate JavaScript syntax and bracket balance',
    'check-json': 'Validate JSON files across workspace',
  };

  static const _deniedBinaries = {
    'rm',
    'su',
    'sudo',
    'chmod',
    'chown',
    'dd',
    'mkfs',
    'reboot',
    'shutdown',
    'curl',
    'wget',
    'nc',
  };

  Future<ShellCommandResult> execute({
    required String projectRoot,
    required String rawCommand,
  }) async {
    final trimmed = rawCommand.trim();
    if (trimmed.isEmpty) {
      return const ShellCommandResult(output: '', exitCode: 0);
    }

    final tokens = _tokenize(trimmed);
    if (tokens.isEmpty) {
      return const ShellCommandResult(output: '', exitCode: 0);
    }

    final cmd = tokens.first.toLowerCase();
    final args = tokens.sublist(1);

    if (_deniedBinaries.contains(cmd)) {
      return ShellCommandResult(
        output: 'Denied: "$cmd" is blocked by workspace sandbox security.',
        exitCode: 126,
      );
    }

    try {
      switch (cmd) {
        case 'commands':
        case 'help':
          final buf = StringBuffer('Workspace Shell Commands:\n');
          availableCommands.forEach((k, v) {
            buf.writeln('  ${k.padRight(22)} $v');
          });
          return ShellCommandResult(output: buf.toString().trimRight(), exitCode: 0);

        case 'pwd':
          return ShellCommandResult(output: projectRoot, exitCode: 0);

        case 'ls':
          final target = args.isEmpty ? '' : args.first;
          final entries = await _fs.listDirectory(projectRoot, relativeDir: target);
          if (entries.isEmpty) {
            return const ShellCommandResult(output: '(empty)', exitCode: 0);
          }
          final lines = entries.map((e) {
            final tag = e.isDirectory ? '[DIR] ' : '${e.sizeBytes.toString().padLeft(6)}B ';
            return '$tag${e.name}';
          });
          return ShellCommandResult(output: lines.join('\n'), exitCode: 0);

        case 'tree':
          final files = await _fs.listAllFiles(projectRoot);
          if (files.isEmpty) {
            return const ShellCommandResult(output: '(empty workspace)', exitCode: 0);
          }
          final buf = StringBuffer('.\n');
          for (var i = 0; i < files.length; i++) {
            final prefix = i == files.length - 1 ? '└── ' : '├── ';
            buf.writeln('$prefix${files[i]}');
          }
          return ShellCommandResult(output: buf.toString().trimRight(), exitCode: 0);

        case 'cat':
          if (args.isEmpty) {
            return const ShellCommandResult(output: 'Usage: cat <file>', exitCode: 2);
          }
          final content = await _fs.readFile(projectRoot, args.first);
          return ShellCommandResult(output: content, exitCode: 0);

        case 'head':
          return await _headOrTail(projectRoot, args, isHead: true);

        case 'tail':
          return await _headOrTail(projectRoot, args, isHead: false);

        case 'wc':
          return await _wordCount(projectRoot, args);

        case 'grep':
          return await _grep(projectRoot, args);

        case 'find':
          return await _find(projectRoot, args);

        case 'validate':
        case 'lint':
          return await _validateAll(projectRoot);

        case 'check-html':
          return await _checkHtml(projectRoot);

        case 'check-css':
          return await _checkCss(projectRoot);

        case 'check-js':
          return await _checkJs(projectRoot);

        case 'check-json':
          return await _checkJson(projectRoot);

        default:
          return ShellCommandResult(
            output: 'Unknown command "$cmd". Type "commands" to list built-in tools.',
            exitCode: 127,
          );
      }
    } on SecurityPathException catch (e) {
      return ShellCommandResult(output: e.toString(), exitCode: 1);
    } catch (e) {
      return ShellCommandResult(output: 'Error: $e', exitCode: 1);
    }
  }

  Future<ShellCommandResult> _headOrTail(
    String projectRoot,
    List<String> args, {
    required bool isHead,
  }) async {
    var count = 20;
    String? file;
    for (var i = 0; i < args.length; i++) {
      if (args[i] == '-n' && i + 1 < args.length) {
        count = int.tryParse(args[i + 1]) ?? 20;
        i++;
      } else {
        file = args[i];
      }
    }
    if (file == null) {
      return ShellCommandResult(
        output: 'Usage: ${isHead ? 'head' : 'tail'} [-n N] <file>',
        exitCode: 2,
      );
    }
    final content = await _fs.readFile(projectRoot, file);
    final lines = content.split('\n');
    final sliced = isHead
        ? lines.take(count).toList()
        : (lines.length <= count ? lines : lines.sublist(lines.length - count));
    return ShellCommandResult(output: sliced.join('\n'), exitCode: 0);
  }

  Future<ShellCommandResult> _wordCount(
    String projectRoot,
    List<String> args,
  ) async {
    final targets = args.isNotEmpty ? args : await _fs.listAllFiles(projectRoot);
    if (targets.isEmpty) {
      return const ShellCommandResult(output: 'No files to count.', exitCode: 0);
    }
    final buf = StringBuffer();
    var totalLines = 0;
    var totalWords = 0;
    var totalBytes = 0;
    for (final rel in targets) {
      final content = await _fs.readFile(projectRoot, rel);
      final lines = content.isEmpty ? 0 : content.split('\n').length;
      final words = content.trim().isEmpty
          ? 0
          : content.trim().split(RegExp(r'\s+')).length;
      final bytes = utf8.encode(content).length;
      totalLines += lines;
      totalWords += words;
      totalBytes += bytes;
      buf.writeln(
        '${lines.toString().padLeft(6)} ${words.toString().padLeft(6)} ${bytes.toString().padLeft(7)} $rel',
      );
    }
    if (targets.length > 1) {
      buf.writeln(
        '${totalLines.toString().padLeft(6)} ${totalWords.toString().padLeft(6)} ${totalBytes.toString().padLeft(7)} total',
      );
    }
    return ShellCommandResult(output: buf.toString().trimRight(), exitCode: 0);
  }

  Future<ShellCommandResult> _grep(
    String projectRoot,
    List<String> args,
  ) async {
    if (args.isEmpty) {
      return const ShellCommandResult(
        output: 'Usage: grep <pattern> [file]',
        exitCode: 2,
      );
    }
    final pattern = args.first;
    final regex = RegExp(pattern, caseSensitive: false);
    final files = args.length > 1
        ? [args[1]]
        : await _fs.listAllFiles(projectRoot);

    final matches = <String>[];
    for (final rel in files) {
      try {
        final text = await _fs.readFile(projectRoot, rel);
        final lines = text.split('\n');
        for (var i = 0; i < lines.length; i++) {
          if (regex.hasMatch(lines[i])) {
            matches.add('$rel:${i + 1}: ${lines[i].trim()}');
            if (matches.length >= 120) break;
          }
        }
      } catch (_) {}
      if (matches.length >= 120) break;
    }
    if (matches.isEmpty) {
      return const ShellCommandResult(output: '(no matches)', exitCode: 1);
    }
    return ShellCommandResult(output: matches.join('\n'), exitCode: 0);
  }

  Future<ShellCommandResult> _find(
    String projectRoot,
    List<String> args,
  ) async {
    String? globPattern;
    for (var i = 0; i < args.length; i++) {
      if (args[i] == '-name' && i + 1 < args.length) {
        globPattern = args[i + 1];
        i++;
      } else if (!args[i].startsWith('-')) {
        globPattern ??= args[i];
      }
    }
    final files = await _fs.listAllFiles(projectRoot);
    if (globPattern == null || globPattern.isEmpty) {
      return ShellCommandResult(output: files.join('\n'), exitCode: 0);
    }
    final regex = _globToRegExp(globPattern);
    final matched = files
        .where((f) => regex.hasMatch(p.basename(f)) || regex.hasMatch(f))
        .toList();
    return ShellCommandResult(
      output: matched.isEmpty ? '(no matches)' : matched.join('\n'),
      exitCode: 0,
    );
  }

  Future<ShellCommandResult> _validateAll(String projectRoot) async {
    final html = await _checkHtml(projectRoot);
    final css = await _checkCss(projectRoot);
    final js = await _checkJs(projectRoot);
    final jsonRes = await _checkJson(projectRoot);

    final combined = [
      '=== HTML ===\n${html.output}',
      '=== CSS ===\n${css.output}',
      '=== JS ===\n${js.output}',
      '=== JSON ===\n${jsonRes.output}',
    ].join('\n\n');

    final anyFail = html.exitCode != 0 ||
        css.exitCode != 0 ||
        js.exitCode != 0 ||
        jsonRes.exitCode != 0;
    return ShellCommandResult(output: combined, exitCode: anyFail ? 1 : 0);
  }

  Future<ShellCommandResult> _checkHtml(String projectRoot) async {
    final files = (await _fs.listAllFiles(projectRoot))
        .where((f) => f.endsWith('.html') || f.endsWith('.htm'))
        .toList();
    if (files.isEmpty) {
      return const ShellCommandResult(output: 'No HTML files found.', exitCode: 0);
    }
    final issues = <String>[];
    for (final rel in files) {
      final html = await _fs.readFile(projectRoot, rel);
      final lower = html.toLowerCase();
      if (!lower.contains('<!doctype html>')) {
        issues.add('$rel: Missing <!DOCTYPE html>');
      }
      if (!lower.contains('name="viewport"') && !lower.contains("name='viewport'")) {
        issues.add('$rel: Missing responsive viewport meta tag');
      }
      // Verify local src/href links resolve inside workspace.
      final refRegex = RegExp(r'''(?:src|href)=["']([^"']+)["']''');
      for (final match in refRegex.allMatches(html)) {
        final ref = match.group(1) ?? '';
        if (ref.isEmpty ||
            ref.startsWith('http://') ||
            ref.startsWith('https://') ||
            ref.startsWith('#') ||
            ref.startsWith('data:') ||
            ref.startsWith('mailto:')) {
          continue;
        }
        final cleanRef = ref.split('?').first.split('#').first;
        final resolvedRel = p.posix.normalize(
          p.posix.join(p.posix.dirname(rel) == '.' ? '' : p.posix.dirname(rel), cleanRef),
        );
        final abs = _fs.resolveSafePath(projectRoot, resolvedRel);
        if (!await File(abs).exists()) {
          issues.add('$rel: Broken local reference "$ref"');
        }
      }
    }
    if (issues.isEmpty) {
      return ShellCommandResult(
        output: 'OK: ${files.length} HTML file(s) passed checks.',
        exitCode: 0,
      );
    }
    return ShellCommandResult(output: issues.join('\n'), exitCode: 1);
  }

  Future<ShellCommandResult> _checkCss(String projectRoot) async {
    final files = (await _fs.listAllFiles(projectRoot))
        .where((f) => f.endsWith('.css'))
        .toList();
    if (files.isEmpty) {
      return const ShellCommandResult(output: 'No CSS files found.', exitCode: 0);
    }
    final issues = <String>[];
    for (final rel in files) {
      final css = await _fs.readFile(projectRoot, rel);
      final balance = _checkDelimiterBalance(css, checkParens: false);
      if (balance != null) {
        issues.add('$rel: $balance');
      }
    }
    if (issues.isEmpty) {
      return ShellCommandResult(
        output: 'OK: ${files.length} CSS file(s) passed brace check.',
        exitCode: 0,
      );
    }
    return ShellCommandResult(output: issues.join('\n'), exitCode: 1);
  }

  Future<ShellCommandResult> _checkJs(String projectRoot) async {
    final files = (await _fs.listAllFiles(projectRoot))
        .where((f) => f.endsWith('.js') || f.endsWith('.mjs'))
        .toList();
    if (files.isEmpty) {
      return const ShellCommandResult(output: 'No JS files found.', exitCode: 0);
    }
    final issues = <String>[];
    for (final rel in files) {
      final js = await _fs.readFile(projectRoot, rel);
      final balance = _checkDelimiterBalance(js, checkParens: true);
      if (balance != null) {
        issues.add('$rel: $balance');
      }
    }
    if (issues.isEmpty) {
      return ShellCommandResult(
        output: 'OK: ${files.length} JS file(s) passed delimiter check.',
        exitCode: 0,
      );
    }
    return ShellCommandResult(output: issues.join('\n'), exitCode: 1);
  }

  Future<ShellCommandResult> _checkJson(String projectRoot) async {
    final files = (await _fs.listAllFiles(projectRoot))
        .where((f) => f.endsWith('.json'))
        .toList();
    if (files.isEmpty) {
      return const ShellCommandResult(output: 'No JSON files found.', exitCode: 0);
    }
    final issues = <String>[];
    for (final rel in files) {
      final raw = await _fs.readFile(projectRoot, rel);
      try {
        jsonDecode(raw);
      } catch (e) {
        issues.add('$rel: Invalid JSON ($e)');
      }
    }
    if (issues.isEmpty) {
      return ShellCommandResult(
        output: 'OK: ${files.length} JSON file(s) valid.',
        exitCode: 0,
      );
    }
    return ShellCommandResult(output: issues.join('\n'), exitCode: 1);
  }

  String? _checkDelimiterBalance(String source, {required bool checkParens}) {
    var braces = 0;
    var brackets = 0;
    var parens = 0;
    String? quote;
    var escaped = false;

    for (var i = 0; i < source.length; i++) {
      final ch = source[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (quote != null) {
        if (ch == r'\') {
          escaped = true;
        } else if (ch == quote) {
          quote = null;
        }
        continue;
      }
      if (ch == '"' || ch == "'" || ch == '`') {
        quote = ch;
        continue;
      }
      if (ch == '/' && i + 1 < source.length) {
        if (source[i + 1] == '/') {
          final nl = source.indexOf('\n', i);
          if (nl == -1) break;
          i = nl;
          continue;
        }
        if (source[i + 1] == '*') {
          final end = source.indexOf('*/', i + 2);
          if (end == -1) return 'Unclosed block comment /*';
          i = end + 1;
          continue;
        }
      }
      if (ch == '{') braces++;
      if (ch == '}') braces--;
      if (ch == '[') brackets++;
      if (ch == ']') brackets--;
      if (checkParens) {
        if (ch == '(') parens++;
        if (ch == ')') parens--;
      }
      if (braces < 0) return 'Unexpected closing "}"';
      if (brackets < 0) return 'Unexpected closing "]"';
      if (parens < 0) return 'Unexpected closing ")"';
    }
    if (braces != 0) return 'Unbalanced "{" / "}" (delta $braces)';
    if (brackets != 0) return 'Unbalanced "[" / "]" (delta $brackets)';
    if (checkParens && parens != 0) {
      return 'Unbalanced "(" / ")" (delta $parens)';
    }
    return null;
  }

  static RegExp _globToRegExp(String glob) {
    final escaped = RegExp.escape(glob)
        .replaceAll(r'\*', '.*')
        .replaceAll(r'\?', '.');
    return RegExp('^$escaped\$', caseSensitive: false);
  }

  static List<String> _tokenize(String input) {
    final tokens = <String>[];
    final buf = StringBuffer();
    String? quote;
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (quote != null) {
        if (ch == quote) {
          quote = null;
        } else {
          buf.write(ch);
        }
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch.trim().isEmpty) {
        if (buf.isNotEmpty) {
          tokens.add(buf.toString());
          buf.clear();
        }
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty) tokens.add(buf.toString());
    return tokens;
  }
}
