import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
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
    r'(\/\/[^\n]*|#[^\n]*|\/\*[\s\S]*?\*\/|"[^"\n]*"|'
    r"'[^'\n]*'|"
    r'\b(?:const|let|var|val|fun|func|def|class|struct|interface|enum|extends|implements|return|import|export|package|async|await|if|else|elif|for|while|switch|case|break|continue|try|catch|finally|throw|final|void|override|required|true|false|null|nil|None|doctype|html|head|body|div|span|script|style|link)\b)',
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
      if (token.startsWith('//') ||
          token.startsWith('/*') ||
          token.startsWith('#')) {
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
  final _findCtrl = TextEditingController();
  final _replaceCtrl = TextEditingController();
  final _editorFocus = FocusNode();
  final List<String> _undoStack = [];
  final List<String> _redoStack = [];
  String _savedContent = '';
  bool _loading = true;
  bool _isDirty = false;
  bool _suppressUndo = false;
  bool _wordWrap = true;
  bool _showFindBar = false;
  bool _caseSensitive = false;
  int _matchCursor = 0;
  List<Match> _matches = const [];
  double _basePinchFontSize = 13.5;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctrl == null) {
      final scheme = Theme.of(context).colorScheme;
      final pulse = context.pulseColors;
      final bg = pulse.codeBg;
      _ctrl = _SyntaxHighlightController(
        keywordColor: AppTheme.readableColor(scheme.primary, bg),
        stringColor: AppTheme.readableColor(pulse.emeraldSuccess, bg),
        commentColor:
            AppTheme.readableColor(scheme.onSurfaceVariant, bg, minContrast: 2.5),
      );
      _ctrl!.addListener(_onTextChanged);
      _loadFile();
    }
  }

  @override
  void dispose() {
    _ctrl?.removeListener(_onTextChanged);
    _ctrl?.dispose();
    _findCtrl.dispose();
    _replaceCtrl.dispose();
    _editorFocus.dispose();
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
    } else if (_showFindBar) {
      _recomputeMatches(jump: false);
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

  void _recomputeMatches({bool jump = true}) {
    final q = _findCtrl.text;
    final body = _ctrl?.text ?? '';
    if (q.isEmpty || body.isEmpty) {
      setState(() {
        _matches = const [];
        _matchCursor = 0;
      });
      return;
    }
    final pattern = RegExp(RegExp.escape(q), caseSensitive: _caseSensitive);
    final found = pattern.allMatches(body).toList();
    setState(() {
      _matches = found;
      _matchCursor = found.isEmpty ? 0 : _matchCursor.clamp(0, found.length - 1);
    });
    if (jump && found.isNotEmpty) {
      _selectMatch(_matchCursor);
    }
  }

  void _selectMatch(int index) {
    if (_matches.isEmpty || _ctrl == null) return;
    final m = _matches[index];
    _ctrl!.selection = TextSelection(baseOffset: m.start, extentOffset: m.end);
    _editorFocus.requestFocus();
  }

  void _findNext() {
    if (_matches.isEmpty) return;
    final next = (_matchCursor + 1) % _matches.length;
    setState(() => _matchCursor = next);
    _selectMatch(next);
  }

  void _findPrev() {
    if (_matches.isEmpty) return;
    final prev = (_matchCursor - 1 + _matches.length) % _matches.length;
    setState(() => _matchCursor = prev);
    _selectMatch(prev);
  }

  void _replaceCurrent() {
    if (_matches.isEmpty || _ctrl == null) return;
    final m = _matches[_matchCursor];
    final replacement = _replaceCtrl.text;
    final updated = _ctrl!.text.replaceRange(m.start, m.end, replacement);
    _ctrl!.text = updated;
    _recomputeMatches(jump: true);
  }

  void _replaceAll() {
    final q = _findCtrl.text;
    if (q.isEmpty || _ctrl == null) return;
    final pattern = RegExp(RegExp.escape(q), caseSensitive: _caseSensitive);
    final count = pattern.allMatches(_ctrl!.text).length;
    if (count == 0) return;
    _ctrl!.text = _ctrl!.text.replaceAll(pattern, _replaceCtrl.text);
    _recomputeMatches(jump: false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Replaced $count occurrence(s)')),
    );
  }

  Future<void> _showGoToLineDialog() async {
    final lineCtrl = TextEditingController();
    final totalLines = (_ctrl?.text ?? '').split('\n').length;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Go to Line'),
        content: TextField(
          controller: lineCtrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Line number (1–$totalLines)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final lineNum =
                  (int.tryParse(lineCtrl.text.trim()) ?? 1).clamp(1, totalLines);
              Navigator.of(ctx).pop();
              final text = _ctrl?.text ?? '';
              var offset = 0;
              var currentLine = 1;
              while (currentLine < lineNum && offset < text.length) {
                final nl = text.indexOf('\n', offset);
                if (nl == -1) {
                  offset = text.length;
                  break;
                }
                offset = nl + 1;
                currentLine++;
              }
              _ctrl?.selection = TextSelection.collapsed(offset: offset);
              _editorFocus.requestFocus();
            },
            child: const Text('Jump'),
          ),
        ],
      ),
    );
    lineCtrl.dispose();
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
    final textTheme = Theme.of(context).textTheme;
    final editorFontSize =
        ref.watch(appSettingsProvider.select((s) => s.editorFontSize));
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
              tooltip: 'Find & Replace',
              onPressed: () => setState(() => _showFindBar = !_showFindBar),
              icon: Icon(
                Icons.find_in_page_outlined,
                color: _showFindBar ? scheme.primary : null,
              ),
            ),
            IconButton(
              tooltip: 'Save',
              onPressed: _isDirty ? _save : null,
              icon: Icon(
                Icons.save_rounded,
                color: _isDirty ? pulse.emeraldSuccess : null,
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (action) async {
                switch (action) {
                  case 'goto':
                    await _showGoToLineDialog();
                  case 'wrap':
                    setState(() => _wordWrap = !_wordWrap);
                  case 'zoom_in':
                    await ref
                        .read(appSettingsProvider.notifier)
                        .setEditorFontSize(editorFontSize + 1.5);
                  case 'zoom_out':
                    await ref
                        .read(appSettingsProvider.notifier)
                        .setEditorFontSize(editorFontSize - 1.5);
                  case 'backups':
                    await _showBackups();
                  case 'preview':
                    if (_isDirty) await _save();
                    if (context.mounted) context.push(AppRoutes.preview);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'goto',
                  child: Text('Go to Line…'),
                ),
                PopupMenuItem(
                  value: 'wrap',
                  child: Text(_wordWrap ? 'Disable Word Wrap' : 'Enable Word Wrap'),
                ),
                PopupMenuItem(
                  value: 'zoom_in',
                  child: Text('Zoom In (${editorFontSize.toStringAsFixed(1)}sp)'),
                ),
                const PopupMenuItem(
                  value: 'zoom_out',
                  child: Text('Zoom Out'),
                ),
                const PopupMenuItem(
                  value: 'backups',
                  child: Text('Backup Snapshots'),
                ),
                const PopupMenuItem(
                  value: 'preview',
                  child: Text('Live WebView Preview'),
                ),
              ],
            ),
          ],
        ),
        body: _loading || _ctrl == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (_showFindBar)
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      decoration: BoxDecoration(
                        color: pulse.obsidianPanel,
                        border: Border(
                          bottom: BorderSide(color: pulse.borderSubtle),
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _findCtrl,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    hintText: 'Find…',
                                    suffixText: _matches.isEmpty
                                        ? '0'
                                        : '${_matchCursor + 1}/${_matches.length}',
                                  ),
                                  onChanged: (_) => _recomputeMatches(),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Case sensitive',
                                icon: Icon(
                                  Icons.text_fields_rounded,
                                  color: _caseSensitive ? scheme.primary : null,
                                ),
                                onPressed: () {
                                  setState(
                                      () => _caseSensitive = !_caseSensitive);
                                  _recomputeMatches();
                                },
                              ),
                              IconButton(
                                tooltip: 'Previous match',
                                icon: const Icon(Icons.keyboard_arrow_up),
                                onPressed: _findPrev,
                              ),
                              IconButton(
                                tooltip: 'Next match',
                                icon: const Icon(Icons.keyboard_arrow_down),
                                onPressed: _findNext,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _replaceCtrl,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    hintText: 'Replace with…',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: _replaceCurrent,
                                child: const Text('Replace'),
                              ),
                              const SizedBox(width: 6),
                              TextButton(
                                onPressed: _replaceAll,
                                child: const Text('All'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: GestureDetector(
                      onScaleStart: (_) => _basePinchFontSize = editorFontSize,
                      onScaleUpdate: (details) {
                        if ((details.scale - 1.0).abs() > 0.04) {
                          ref
                              .read(appSettingsProvider.notifier)
                              .setEditorFontSize(
                                _basePinchFontSize * details.scale,
                              );
                        }
                      },
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            width: 46,
                            color: pulse.obsidianPanel,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: SingleChildScrollView(
                              physics: const NeverScrollableScrollPhysics(),
                              child: Column(
                                children: [
                                  for (var i = 1;
                                      i <= lineCount && i <= 800;
                                      i++)
                                    Text(
                                      '$i',
                                      style: pulse.monoStyle(
                                        context,
                                        color: scheme.onSurfaceVariant,
                                        height: 1.5,
                                      ).copyWith(fontSize: editorFontSize),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          VerticalDivider(width: 1, color: scheme.outlineVariant),
                          Expanded(
                            child: Container(
                              color: pulse.codeBg,
                              child: _wordWrap
                                  ? TextField(
                                      controller: _ctrl,
                                      focusNode: _editorFocus,
                                      maxLines: null,
                                      expands: true,
                                      keyboardType: TextInputType.multiline,
                                      style: pulse.monoStyle(
                                        context,
                                        color: pulse.codeText,
                                        height: 1.5,
                                      ).copyWith(fontSize: editorFontSize),
                                      decoration: const InputDecoration(
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        filled: false,
                                        contentPadding: EdgeInsets.all(14),
                                      ),
                                    )
                                  : SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: SizedBox(
                                        width: 1400,
                                        child: TextField(
                                          controller: _ctrl,
                                          focusNode: _editorFocus,
                                          maxLines: null,
                                          expands: true,
                                          keyboardType: TextInputType.multiline,
                                          style: pulse.monoStyle(
                                            context,
                                            color: pulse.codeText,
                                            height: 1.5,
                                          ).copyWith(fontSize: editorFontSize),
                                          decoration: const InputDecoration(
                                            border: InputBorder.none,
                                            enabledBorder: InputBorder.none,
                                            focusedBorder: InputBorder.none,
                                            filled: false,
                                            contentPadding: EdgeInsets.all(14),
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: pulse.obsidianPanel,
                      border: Border(top: BorderSide(color: pulse.borderSubtle)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          '$lineCount lines · ${_wordWrap ? 'Wrap ON' : 'Wrap OFF'} · ${editorFontSize.toStringAsFixed(1)}sp (pinch to zoom)',
                          style: textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
