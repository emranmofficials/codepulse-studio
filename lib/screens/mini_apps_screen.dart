import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:webview_flutter/webview_flutter.dart';

import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../services/mini_app_manager.dart';

class MiniAppsScreen extends ConsumerStatefulWidget {
  const MiniAppsScreen({super.key});

  @override
  ConsumerState<MiniAppsScreen> createState() => _MiniAppsScreenState();
}

class _MiniAppsScreenState extends ConsumerState<MiniAppsScreen> {
  Future<void> _createStarterDialog() async {
    final nameCtrl = TextEditingController(text: 'Counter Studio');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Starter Mini-App'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Mini-App Name',
            hintText: 'Habit Tracker, JSON Formatter…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final created = await ref
                  .read(miniAppsProvider.notifier)
                  .createStarter(nameCtrl.text);
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (mounted) {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MiniAppRunnerScreen(manifest: created),
                  ),
                );
              }
            },
            child: const Text('Create & Run'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
  }

  Future<void> _showPermissionsDialog(MiniAppManifest app) async {
    final perms = app.permissions.isEmpty
        ? const ['storage', 'clipboard', 'notifications']
        : app.permissions;
    final current = Set<String>.from(app.grantedPermissions);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('Permissions · ${app.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final perm in perms)
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(perm),
                  value: current.contains(perm),
                  onChanged: (v) {
                    setDialogState(() {
                      if (v) {
                        current.add(perm);
                      } else {
                        current.remove(perm);
                      }
                    });
                  },
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                await ref
                    .read(miniAppsProvider.notifier)
                    .updatePermissions(app.id, current);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final apps = ref.watch(miniAppsProvider);
    final activeProj = ref.watch(
      workspaceProvider.select((w) => w.activeProject),
    );
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mini-Apps Studio'),
        actions: [
          if (activeProj != null)
            IconButton(
              tooltip: 'Install Active Project as Mini-App',
              icon: const Icon(Icons.install_mobile_rounded),
              onPressed: () async {
                final installed = await ref
                    .read(miniAppsProvider.notifier)
                    .installActiveProject();
                if (!context.mounted || installed == null) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Installed "${installed.name}" as Mini-App'),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.read(miniAppsProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createStarterDialog,
        icon: const Icon(Icons.add_box_outlined),
        label: const Text('New Mini-App'),
      ),
      body: apps.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.apps_rounded, size: 48, color: scheme.primary),
                    const SizedBox(height: 12),
                    Text(
                      'No Mini-Apps installed yet',
                      style: textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Run isolated HTML/JS Mini-Apps with persistent per-app KV storage, manifest validation, permission gates, and live JS console.',
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton.icon(
                          onPressed: _createStarterDialog,
                          icon: const Icon(Icons.bolt_rounded),
                          label: const Text('Create Starter App'),
                        ),
                        if (activeProj != null)
                          FilledButton.tonalIcon(
                            onPressed: () => ref
                                .read(miniAppsProvider.notifier)
                                .installActiveProject(),
                            icon: const Icon(Icons.install_mobile_rounded),
                            label: Text('Install ${activeProj.name}'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
              itemCount: apps.length,
              itemBuilder: (context, index) {
                final app = apps[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: app.isValid
                                  ? scheme.primaryContainer
                                  : scheme.errorContainer,
                              child: Icon(
                                app.isValid
                                    ? Icons.widgets_outlined
                                    : Icons.error_outline_rounded,
                                color: app.isValid
                                    ? scheme.onPrimaryContainer
                                    : scheme.error,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(app.name, style: textTheme.titleSmall),
                                  Text(
                                    '${app.id} · v${app.version}',
                                    style: pulse.monoStyle(
                                      context,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: app.isValid
                                  ? () => Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            MiniAppRunnerScreen(manifest: app),
                                      ),
                                    )
                                  : null,
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 18,
                              ),
                              label: const Text('Open'),
                            ),
                          ],
                        ),
                        if (app.description.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            app.description,
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        if (app.errors.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final err in app.errors)
                            Text(
                              '• $err',
                              style: textTheme.labelSmall?.copyWith(
                                color: scheme.error,
                              ),
                            ),
                        ],
                        if (app.warnings.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          for (final w in app.warnings)
                            Text(
                              '• $w',
                              style: textTheme.labelSmall?.copyWith(
                                color: pulse.amberWarning,
                              ),
                            ),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ActionChip(
                              avatar: const Icon(
                                Icons.security_rounded,
                                size: 15,
                              ),
                              label: Text(
                                'Permissions (${app.grantedPermissions.length}/${app.permissions.length})',
                              ),
                              onPressed: () => _showPermissionsDialog(app),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.cleaning_services_outlined,
                                size: 15,
                              ),
                              label: const Text('Clear KV Data'),
                              onPressed: () async {
                                await ref
                                    .read(miniAppsProvider.notifier)
                                    .clearData(app.id);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Cleared data for ${app.name}',
                                    ),
                                  ),
                                );
                              },
                            ),
                            ActionChip(
                              avatar: Icon(
                                Icons.delete_outline,
                                size: 15,
                                color: scheme.error,
                              ),
                              label: Text(
                                'Uninstall',
                                style: TextStyle(color: scheme.error),
                              ),
                              onPressed: () => ref
                                  .read(miniAppsProvider.notifier)
                                  .deleteApp(app),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class MiniAppRunnerScreen extends ConsumerStatefulWidget {
  const MiniAppRunnerScreen({super.key, required this.manifest});

  final MiniAppManifest manifest;

  @override
  ConsumerState<MiniAppRunnerScreen> createState() =>
      _MiniAppRunnerScreenState();
}

class _MiniAppRunnerScreenState extends ConsumerState<MiniAppRunnerScreen> {
  HttpServer? _server;
  WebViewController? _webCtrl;
  final List<String> _consoleLogs = [];
  final _evalCtrl = TextEditingController();
  bool _showConsole = false;

  @override
  void initState() {
    super.initState();
    _bootRunner();
  }

  @override
  void dispose() {
    _evalCtrl.dispose();
    _server?.close(force: true);
    super.dispose();
  }

  String _sdkBootstrapScript(MiniAppManifest app) {
    final infoJson = jsonEncode({
      'id': app.id,
      'name': app.name,
      'version': app.version,
      'permissions': app.permissions,
      'grantedPermissions': app.grantedPermissions.toList(),
    });
    return '''
<script>
(function() {
  if (window.__cpMiniAppSdk) return;
  window.__cpMiniAppSdk = true;
  var _pending = {};
  var _seq = 1;
  window.__cpResolveBridge = function(id, ok, value) {
    var entry = _pending[id];
    if (!entry) return;
    delete _pending[id];
    if (ok) entry.resolve(value);
    else entry.reject(new Error(value || 'Bridge error'));
  };
  function callBridge(action, payload) {
    return new Promise(function(resolve, reject) {
      var id = String(_seq++);
      _pending[id] = {resolve: resolve, reject: reject};
      window.CodePulseMiniBridge.postMessage(JSON.stringify({id: id, action: action, payload: payload || {}}));
    });
  }
  var api = {
    info: function() { return Promise.resolve($infoJson); },
    toast: function(msg) { return callBridge('toast', {message: String(msg)}); },
    kv: {
      get: function(k) { return callBridge('kv.get', {key: String(k)}); },
      set: function(k, v) { return callBridge('kv.set', {key: String(k), value: String(v)}); },
      remove: function(k) { return callBridge('kv.remove', {key: String(k)}); },
      keys: function() { return callBridge('kv.keys', {}); }
    },
    clipboard: {
      write: function(text) { return callBridge('clipboard.write', {text: String(text)}); }
    }
  };
  window.CodePulse = api;
  window.MiniApp = api;
  ['log', 'warn', 'error'].forEach(function(lvl) {
    var orig = console[lvl];
    console[lvl] = function() {
      var msg = Array.prototype.slice.call(arguments).map(function(a) {
        return typeof a === 'object' ? JSON.stringify(a) : String(a);
      }).join(' ');
      if (window.CodePulseMiniLog) {
        window.CodePulseMiniLog.postMessage('[' + lvl + '] ' + msg);
      }
      if (orig) orig.apply(console, arguments);
    };
  });
})();
</script>
''';
  }

  Future<void> _bootRunner() async {
    final app = widget.manifest;
    final mgr = ref.read(miniAppManagerProvider);
    final kv = await mgr.loadKv(app.id);

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;

    unawaited(
      server.forEach((HttpRequest req) async {
        try {
          var rel = req.uri.path.replaceFirst(RegExp(r'^/+'), '');
          if (rel.isEmpty) rel = app.entry;
          final canonicalRoot = p.canonicalize(app.folderPath);
          final candidate = p.canonicalize(p.join(canonicalRoot, rel));
          if (candidate != canonicalRoot &&
              !candidate.startsWith(
                '$canonicalRoot${Platform.pathSeparator}',
              )) {
            req.response
              ..statusCode = HttpStatus.forbidden
              ..write('Forbidden');
            await req.response.close();
            return;
          }
          final file = File(candidate);
          if (!await file.exists()) {
            req.response
              ..statusCode = HttpStatus.notFound
              ..write('Not found: $rel');
            await req.response.close();
            return;
          }
          final ext = p.extension(rel).toLowerCase();
          req.response.headers.contentType = switch (ext) {
            '.html' || '.htm' => ContentType.html,
            '.css' => ContentType('text', 'css', charset: 'utf-8'),
            '.js' => ContentType('application', 'javascript', charset: 'utf-8'),
            '.json' => ContentType.json,
            _ => ContentType.binary,
          };
          if (ext == '.html' || ext == '.htm') {
            var html = await file.readAsString();
            final shim = _sdkBootstrapScript(app);
            if (html.contains('<head>')) {
              html = html.replaceFirst('<head>', '<head>$shim');
            } else {
              html = '$shim$html';
            }
            req.response.write(html);
          } else {
            await req.response.addStream(file.openRead());
          }
          await req.response.close();
        } catch (e) {
          req.response
            ..statusCode = HttpStatus.internalServerError
            ..write('Error: $e');
          await req.response.close();
        }
      }),
    );

    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'CodePulseMiniLog',
        onMessageReceived: (msg) {
          if (mounted) {
            setState(() => _consoleLogs.add(msg.message));
          }
        },
      )
      ..addJavaScriptChannel(
        'CodePulseMiniBridge',
        onMessageReceived: (msg) async {
          final decoded = jsonDecode(msg.message) as Map<String, dynamic>;
          final reqId = decoded['id']?.toString() ?? '0';
          final action = decoded['action']?.toString() ?? '';
          final payload = decoded['payload'] is Map
              ? Map<String, dynamic>.from(decoded['payload'] as Map)
              : <String, dynamic>{};
          await _handleSdkCall(
            reqId: reqId,
            action: action,
            payload: payload,
            kv: kv,
            app: app,
            mgr: mgr,
          );
        },
      )
      ..loadRequest(Uri.parse('http://127.0.0.1:${server.port}/${app.entry}'));

    if (mounted) {
      setState(() => _webCtrl = ctrl);
    }
  }

  Future<void> _handleSdkCall({
    required String reqId,
    required String action,
    required Map<String, dynamic> payload,
    required Map<String, String> kv,
    required MiniAppManifest app,
    required MiniAppManager mgr,
  }) async {
    Future<void> reply(bool ok, Object? value) async {
      final jsVal = jsonEncode(value);
      await _webCtrl?.runJavaScript(
        'window.__cpResolveBridge(${jsonEncode(reqId)}, $ok, $jsVal);',
      );
    }

    switch (action) {
      case 'toast':
        final message = payload['message']?.toString() ?? '';
        if (mounted && message.isNotEmpty) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
        await reply(true, true);

      case 'kv.get':
        if (!app.grantedPermissions.contains('storage')) {
          await reply(false, 'Permission "storage" not granted');
          return;
        }
        final k = payload['key']?.toString() ?? '';
        await reply(true, kv[k]);

      case 'kv.set':
        if (!app.grantedPermissions.contains('storage')) {
          await reply(false, 'Permission "storage" not granted');
          return;
        }
        final k = payload['key']?.toString() ?? '';
        final v = payload['value']?.toString() ?? '';
        kv[k] = v;
        await mgr.saveKv(app.id, kv);
        await reply(true, true);

      case 'kv.remove':
        if (!app.grantedPermissions.contains('storage')) {
          await reply(false, 'Permission "storage" not granted');
          return;
        }
        final k = payload['key']?.toString() ?? '';
        kv.remove(k);
        await mgr.saveKv(app.id, kv);
        await reply(true, true);

      case 'kv.keys':
        if (!app.grantedPermissions.contains('storage')) {
          await reply(false, 'Permission "storage" not granted');
          return;
        }
        await reply(true, kv.keys.toList());

      case 'clipboard.write':
        if (!app.grantedPermissions.contains('clipboard')) {
          await reply(false, 'Permission "clipboard" not granted');
          return;
        }
        await Clipboard.setData(
          ClipboardData(text: payload['text']?.toString() ?? ''),
        );
        await reply(true, true);

      default:
        await reply(false, 'Unknown SDK action: $action');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pulse = context.pulseColors;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.manifest.name),
        actions: [
          IconButton(
            tooltip: 'Toggle Console',
            onPressed: () => setState(() => _showConsole = !_showConsole),
            icon: Icon(
              Icons.terminal_rounded,
              color: _showConsole ? scheme.primary : null,
            ),
          ),
          IconButton(
            tooltip: 'Reload Mini-App',
            onPressed: () => _webCtrl?.reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: _webCtrl == null
                ? const Center(child: CircularProgressIndicator())
                : WebViewWidget(controller: _webCtrl!),
          ),
          if (_showConsole)
            Container(
              height: 220,
              decoration: BoxDecoration(
                color: pulse.codeBg,
                border: Border(top: BorderSide(color: pulse.borderSubtle)),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.all(10),
                      itemCount: _consoleLogs.length,
                      itemBuilder: (c, i) => Text(
                        _consoleLogs[i],
                        style: pulse.monoStyle(c, color: pulse.codeText),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _evalCtrl,
                            style: pulse.monoStyle(
                              context,
                              color: pulse.codeText,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText: 'Eval JS inside Mini-App…',
                            ),
                            onSubmitted: (js) async {
                              if (js.trim().isEmpty) return;
                              final res = await _webCtrl
                                  ?.runJavaScriptReturningResult(js);
                              setState(() {
                                _consoleLogs.add('> $js\n< $res');
                              });
                              _evalCtrl.clear();
                            },
                          ),
                        ),
                      ],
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
