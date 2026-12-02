import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:webview_flutter/webview_flutter.dart';
import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';

class _ConsoleLogItem {
  const _ConsoleLogItem({
    required this.level,
    required this.message,
    required this.time,
  });

  final String level; // log | warn | error
  final String message;
  final String time;
}

class PreviewScreen extends ConsumerStatefulWidget {
  const PreviewScreen({super.key});

  @override
  ConsumerState<PreviewScreen> createState() => _PreviewScreenState();
}

class _PreviewScreenState extends ConsumerState<PreviewScreen> {
  HttpServer? _server;
  WebViewController? _webCtrl;
  final List<_ConsoleLogItem> _logs = [];
  bool _showConsole = false;
  bool _mobileFrame = false;
  String? _serverUrl;

  static const _consoleShim = '''
<script>
(function() {
  if (window.__cpHooked) return;
  window.__cpHooked = true;
  function send(level, args) {
    try {
      var msg = Array.prototype.slice.call(args).map(function(a) {
        return typeof a === 'object' ? JSON.stringify(a) : String(a);
      }).join(' ');
      if (window.CodePulseConsole) {
        window.CodePulseConsole.postMessage(JSON.stringify({level: level, message: msg}));
      }
    } catch (e) {}
  }
  ['log', 'warn', 'error'].forEach(function(lvl) {
    var orig = console[lvl];
    console[lvl] = function() {
      send(lvl, arguments);
      if (orig) orig.apply(console, arguments);
    };
  });
  window.addEventListener('error', function(e) {
    send('error', [e.message + ' (' + e.filename + ':' + e.lineno + ')']);
  });
  window.addEventListener('unhandledrejection', function(e) {
    send('error', ['Unhandled Promise Rejection: ' + e.reason]);
  });
})();
</script>
''';

  @override
  void initState() {
    super.initState();
    _startPreviewServer();
  }

  @override
  void dispose() {
    _server?.close(force: true);
    super.dispose();
  }

  Future<void> _startPreviewServer() async {
    final proj = ref.read(workspaceProvider).activeProject;
    if (proj == null) return;

    final fs = ref.read(sandboxedFsProvider);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;

    unawaited(
      server.forEach((HttpRequest req) async {
        try {
          var reqPath = req.uri.path;
          if (reqPath == '/' || reqPath.isEmpty) reqPath = '/index.html';
          final rel = reqPath.replaceFirst(RegExp(r'^/+'), '');
          final abs = fs.resolveSafePath(proj.rootPath, rel);
          final file = File(abs);
          if (!await file.exists()) {
            req.response
              ..statusCode = HttpStatus.notFound
              ..write('404 Not Found: $rel');
            await req.response.close();
            return;
          }

          final ext = p.extension(rel).toLowerCase();
          req.response.headers.contentType = _contentTypeFor(ext);

          if (ext == '.html' || ext == '.htm') {
            var html = await file.readAsString();
            if (html.contains('<head>')) {
              html = html.replaceFirst('<head>', '<head>$_consoleShim');
            } else {
              html = '$_consoleShim$html';
            }
            req.response.write(html);
          } else {
            await req.response.addStream(file.openRead());
          }
          await req.response.close();
        } catch (e) {
          req.response
            ..statusCode = HttpStatus.internalServerError
            ..write('Preview Error: $e');
          await req.response.close();
        }
      }),
    );

    final url = 'http://127.0.0.1:${server.port}/index.html';
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'CodePulseConsole',
        onMessageReceived: (msg) {
          try {
            final map = jsonDecode(msg.message) as Map<String, dynamic>;
            final now = TimeOfDay.now();
            final ts =
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
            if (mounted) {
              setState(() {
                _logs.add(
                  _ConsoleLogItem(
                    level: (map['level'] as String?) ?? 'log',
                    message: (map['message'] as String?) ?? '',
                    time: ts,
                  ),
                );
              });
            }
          } catch (_) {}
        },
      )
      ..loadRequest(Uri.parse(url));

    if (mounted) {
      setState(() {
        _serverUrl = url;
        _webCtrl = ctrl;
      });
    }
  }

  ContentType _contentTypeFor(String ext) {
    switch (ext) {
      case '.html':
      case '.htm':
        return ContentType.html;
      case '.css':
        return ContentType('text', 'css', charset: 'utf-8');
      case '.js':
      case '.mjs':
        return ContentType('application', 'javascript', charset: 'utf-8');
      case '.json':
        return ContentType.json;
      case '.svg':
        return ContentType('image', 'svg+xml');
      case '.png':
        return ContentType('image', 'png');
      case '.jpg':
      case '.jpeg':
        return ContentType('image', 'jpeg');
      default:
        return ContentType.text;
    }
  }

  @override
  Widget build(BuildContext context) {
    final proj = ref.watch(workspaceProvider.select((s) => s.activeProject));
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;
    final errorCount = _logs.where((l) => l.level == 'error').length;

    return Scaffold(
      appBar: AppBar(
        title: Text('Preview · ${proj?.name ?? ''}'),
        actions: [
          IconButton(
            tooltip: _mobileFrame ? 'Full Width' : 'Mobile Viewport (375px)',
            onPressed: () => setState(() => _mobileFrame = !_mobileFrame),
            icon: Icon(
              _mobileFrame
                  ? Icons.tablet_android_rounded
                  : Icons.smartphone_rounded,
            ),
          ),
          IconButton(
            tooltip: 'JS Console ($errorCount errors)',
            onPressed: () => setState(() => _showConsole = !_showConsole),
            icon: Badge(
              isLabelVisible: errorCount > 0,
              label: Text('$errorCount'),
              child: const Icon(Icons.bug_report_outlined),
            ),
          ),
          IconButton(
            tooltip: 'Reload',
            onPressed: () {
              setState(() => _logs.clear());
              _webCtrl?.reload();
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _webCtrl == null || _serverUrl == null
                ? const Center(child: CircularProgressIndicator())
                : Center(
                    child: Container(
                      width: _mobileFrame ? 375 : double.infinity,
                      decoration: _mobileFrame
                          ? BoxDecoration(
                              border: Border.all(color: scheme.outline, width: 2),
                              borderRadius: BorderRadius.circular(18),
                            )
                          : null,
                      clipBehavior: _mobileFrame ? Clip.antiAlias : Clip.none,
                      child: WebViewWidget(controller: _webCtrl!),
                    ),
                  ),
          ),
          if (_showConsole)
            Container(
              height: 210,
              decoration: BoxDecoration(
                color: pulse.obsidianPanel,
                border: Border(top: BorderSide(color: scheme.outline)),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        Text(
                          'JS Console (${_logs.length})',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const Spacer(),
                        if (errorCount > 0)
                          TextButton.icon(
                            onPressed: () {
                              final errs = _logs
                                  .where((l) => l.level == 'error')
                                  .map((l) => l.message)
                                  .join('\n');
                              context.go(AppRoutes.agent);
                              ref.read(agentSessionProvider.notifier).sendPrompt(
                                    'Fix these WebView JavaScript console errors:\n$errs',
                                  );
                            },
                            icon: const Icon(Icons.auto_fix_high, size: 16),
                            label: const Text('Fix with Agent'),
                          ),
                        IconButton(
                          tooltip: 'Clear Console',
                          onPressed: () => setState(() => _logs.clear()),
                          icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: _logs.isEmpty
                        ? Center(
                            child: Text(
                              'No console output yet.',
                              style: pulse.monoStyle(
                                context,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(8),
                            itemCount: _logs.length,
                            itemBuilder: (ctx, i) {
                              final item = _logs[i];
                              final color = switch (item.level) {
                                'error' => scheme.error,
                                'warn' => pulse.amberWarning,
                                _ => pulse.emeraldSuccess,
                              };
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: SelectableText(
                                  '[${item.time}] [${item.level.toUpperCase()}] ${item.message}',
                                  style: pulse.monoStyle(context, color: color),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
