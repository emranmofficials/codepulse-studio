import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../models/project_models.dart';
import '../providers/app_providers.dart';

class _SyntaxHighlightController extends TextEditingController {
  _SyntaxHighlightController({
    required this.keywordColor,
    required this.stringColor,
    required this.commentColor,
  });

  final Color keywordColor;
  final Color stringColor;
  final Color commentColor;

  static final _tokenRegex = RegExp(
    r'(\/\/[^\n]*|\/\*[\s\S]*?\*\/|"[^"\n]*"|'
    r"'[^'\n]*'|"
    r'\b(?:const|let|var|function|return|import|export|async|await|if|else|for|while|class|final|void|true|false|null|doctype|html|head|body|div|script|style|link)\b)',
    caseSensitive: false,
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _tokenRegex.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start), style: style));
      }
      final token = m.group(0)!;
      Color color = keywordColor;
      if (token.startsWith('//') || token.startsWith('/*')) {
        color = commentColor;
      } else if (token.startsWith('"') || token.startsWith("'")) {
        color = stringColor;
      }
      spans.add(TextSpan(text: token, style: style?.copyWith(color: color)));
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: style));
    }
    return TextSpan(style: style, children: spans);
  }
}

class CodeEditorScreen extends ConsumerStatefulWidget {
  const CodeEditorScreen({super.key, required this.relativePath});

  final String relativePath;

  @override
  ConsumerState<CodeEditorScreen> createState() => _CodeEditorScreenState();
}

class _CodeEditorScreenState extends ConsumerState<CodeEditorScreen> {
  _SyntaxHighlightController? _ctrl;
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  String _savedContent = '';
  bool _loading = true;
  bool _isDirty = false;
  bool _suppressUndo = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctrl == null) {
      final scheme = Theme.of(context).colorScheme;
      final pulse = context.pulseColors;
      _ctrl = _SyntaxHighlightController(
        keywordColor: scheme.primary,
        stringColor: pulse.emeraldSuccess,
        commentColor: scheme.onSurfaceVariant,
      );
      _ctrl!.addListener(_onTextChanged);
      _loadFile();
    }
  }

  @override
  void dispose() {
    _ctrl?.removeListener(_onTextChanged);
    _ctrl?.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final text = _ctrl?.text ?? '';
    if (!_suppressUndo && (_undoStack.isEmpty || _undoStack.last != text)) {
      _undoStack.add(text);
      if (_undoStack.length > 60) _undoStack.removeAt(0);
      _redoStack.clear();
    }
    final dirty = text != _savedContent;
    if (dirty != _isDirty) {
      setState(() => _isDirty = dirty);
    }
  }

  Future<void> _loadFile() async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;
    try {
      final content = await ref
          .read(sandboxedFsProvider)
          .readFile(proj.rootPath, widget.relativePath);
      _suppressUndo = true;
      _ctrl?.text = content;
      _undoStack
        ..clear()
        ..add(content);
      _redoStack.clear();
      _savedContent = content;
      _suppressUndo = false;
      if (mounted) setState(() => _loading = false);
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null || _ctrl == null) return;
    await ref.read(sandboxedFsProvider).writeFileAtomic(
          projectId: proj.id,
          projectRoot: proj.rootPath,
          relativePath: widget.relativePath,
          content: _ctrl!.text,
          reason: 'Manual editor save',
        );
    setState(() {
      _savedContent = _ctrl!.text;
      _isDirty = false;
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved ${widget.relativePath}')),
    );
  }

  void _undo() {
    if (_undoStack.length <= 1 || _ctrl == null) return;
    final current = _undoStack.removeLast();
    _redoStack.add(current);
    _suppressUndo = true;
    _ctrl!.text = _undoStack.last;
    _suppressUndo = false;
    setState(() => _isDirty = _ctrl!.text != _savedContent);
  }

  void _redo() {
    if (_redoStack.isEmpty || _ctrl == null) return;
    final next = _redoStack.removeLast();
    _undoStack.add(next);
    _suppressUndo = true;
    _ctrl!.text = next;
    _suppressUndo = false;
    setState(() => _isDirty = _ctrl!.text != _savedContent);
  }

  Future<void> _showBackups() async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;
    final backups = await ref
        .read(databaseServiceProvider)
        .loadBackups(proj.id, relativePath: widget.relativePath);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => backups.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No backup snapshots for this file yet.'),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: backups.length,
              itemBuilder: (c, i) {
                final b = backups[i];
                final time = DateFormat('MMM d, HH:mm:ss').format(b.createdAt);
                return ListTile(
                  leading: const Icon(Icons.history_rounded),
                  title: Text(b.reason),
                  subtitle: Text(time),
                  trailing: FilledButton.tonal(
                    onPressed: () async {
                      Navigator.of(ctx).pop();
                      _suppressUndo = true;
                      _ctrl?.text = b.previousContent;
                      _suppressUndo = false;
                      await _save();
                    },
                    child: const Text('Restore'),
                  ),
                );
              },
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pulse = context.pulseColors;
    final scheme = Theme.of(context).colorScheme;
    final lineCount = (_ctrl?.text ?? '').split('\n').length;

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Unsaved Changes'),
            content: const Text('Save changes before leaving the editor?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Discard'),
              ),
              FilledButton(
                onPressed: () async {
                  await _save();
                  if (ctx.mounted) Navigator.of(ctx).pop(true);
                },
                child: const Text('Save & Exit'),
              ),
            ],
          ),
        );
        if (discard == true && context.mounted) {
          context.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            '${widget.relativePath}${_isDirty ? ' *' : ''}',
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: 'Undo',
              onPressed: _undoStack.length > 1 ? _undo : null,
              icon: const Icon(Icons.undo_rounded),
            ),
            IconButton(
              tooltip: 'Redo',
              onPressed: _redoStack.isNotEmpty ? _redo : null,
              icon: const Icon(Icons.redo_rounded),
            ),
            IconButton(
              tooltip: 'Backup Snapshots',
              onPressed: _showBackups,
              icon: const Icon(Icons.history_rounded),
            ),
            IconButton(
              tooltip: 'Live Preview',
              onPressed: () async {
                if (_isDirty) await _save();
                if (context.mounted) context.push(AppRoutes.preview);
              },
              icon: const Icon(Icons.play_arrow_rounded),
            ),
            IconButton(
              tooltip: 'Save',
              onPressed: _isDirty ? _save : null,
              icon: Icon(
                Icons.save_rounded,
                color: _isDirty ? pulse.emeraldSuccess : null,
              ),
            ),
          ],
        ),
        body: _loading || _ctrl == null
            ? const Center(child: CircularProgressIndicator())
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 44,
                    color: pulse.obsidianPanel,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: Column(
                        children: [
                          for (var i = 1; i <= lineCount && i <= 500; i++)
                            Text(
                              '$i',
                              style: pulse.monoStyle(
                                context,
                                color: scheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  VerticalDivider(width: 1, color: scheme.outlineVariant),
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      maxLines: null,
                      expands: true,
                      keyboardType: TextInputType.multiline,
                      style: pulse.monoStyle(context, height: 1.5),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.all(14),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
