import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../core/router/app_router.dart';
import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';
import '../services/browser_helper.dart';
import '../services/cli_agents_service.dart';

class _BrowserTab {
  _BrowserTab({
    required this.id,
    required this.title,
    required this.url,
    required this.controller,
  });

  final String id;
  String title;
  String url;
  int progress = 100;
  bool desktopMode = false;
  final WebViewController controller;
}

class BrowserScreen extends ConsumerStatefulWidget {
  const BrowserScreen({super.key, this.initialUrl, this.oauthArgs});

  final String? initialUrl;
  final BrowserRouteArgs? oauthArgs;

  @override
  ConsumerState<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends ConsumerState<BrowserScreen> {
  static const _uuid = Uuid();
  final List<_BrowserTab> _tabs = [];
  int _activeIdx = 0;
  final _urlCtrl = TextEditingController();
  final _evalCtrl = TextEditingController();
  final List<String> _consoleLogs = [];
  bool _showConsole = false;
  String? _erudaSource;
  Timer? _oauthPollTimer;
  bool _oauthDone = false;
  bool _oauthSubmitting = false;
  String? _oauthMessage;

  _BrowserTab? get _activeTab =>
      _tabs.isEmpty ? null : _tabs[_activeIdx.clamp(0, _tabs.length - 1)];

  @override
  void initState() {
    super.initState();
    _addTab(
      widget.oauthArgs?.initialUrl ??
          widget.initialUrl ??
          'https://duckduckgo.com',
    );
    if (widget.oauthArgs?.oauthAgent != null) {
      _oauthPollTimer = Timer.periodic(
        const Duration(milliseconds: 1800),
        (_) => _pollOAuthCompletion(),
      );
    }
  }

  @override
  void dispose() {
    _oauthPollTimer?.cancel();
    _oauthPollTimer = null;
    _urlCtrl.dispose();
    _evalCtrl.dispose();
    super.dispose();
  }

  Future<void> _completeOAuthSuccess(String message) async {
    if (_oauthDone || !mounted) return;
    _oauthDone = true;
    _oauthPollTimer?.cancel();
    await ref.read(cliAgentsProvider.notifier).refreshAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    if (GoRouter.of(context).canPop()) {
      context.pop(true);
    }
  }

  Future<void> _pollOAuthCompletion() async {
    final args = widget.oauthArgs;
    final agent = args?.oauthAgent;
    if (agent == null || _oauthDone || _oauthSubmitting || !mounted) return;
    final eng = ref.read(cliAgentsProvider).engineStatus;
    if (!eng.running) return;
    final svc = ref.read(cliAgentsServiceProvider);

    try {
      switch (agent) {
        case CliAgentKind.claude:
          final loginId =
              args?.claudeLoginId ??
              ref.read(cliAgentsProvider).claudeLogin?.loginId;
          if (loginId != null && loginId.isNotEmpty) {
            final latest = await svc.pollClaudeLogin(
              eng.baseUrl,
              eng.headerName,
              loginId,
            );
            if (latest?.state == 'success') {
              await _completeOAuthSuccess('Claude Code authenticated!');
              return;
            }
          }
          final st = await svc.fetchStatus(
            eng.baseUrl,
            eng.headerName,
            CliAgentKind.claude,
          );
          if (st.loggedIn) {
            await _completeOAuthSuccess('Claude Code authenticated!');
          }
        case CliAgentKind.codex:
          final st = await svc.fetchStatus(
            eng.baseUrl,
            eng.headerName,
            CliAgentKind.codex,
          );
          if (st.loggedIn) {
            await _completeOAuthSuccess('Codex authenticated!');
          }
        case CliAgentKind.agy:
          final accts = await svc.fetchAgyAccounts(eng.baseUrl, eng.headerName);
          if (accts.any((a) => a.active)) {
            await _completeOAuthSuccess('AGY Hub account connected!');
          }
        case CliAgentKind.opencode:
          final st = await svc.fetchStatus(
            eng.baseUrl,
            eng.headerName,
            CliAgentKind.opencode,
          );
          if (st.loggedIn) {
            await _completeOAuthSuccess('OpenCode provider connected!');
          }
        case CliAgentKind.api:
          break;
      }
    } catch (_) {}
  }

  Future<bool> _handleOAuthUrl(String url, {bool beforeLoad = false}) async {
    final args = widget.oauthArgs;
    final agent = args?.oauthAgent;
    if (agent == null || _oauthDone || _oauthSubmitting) return false;

    final eng = ref.read(cliAgentsProvider).engineStatus;
    final svc = ref.read(cliAgentsServiceProvider);

    if (BrowserHelper.isLoopbackOAuthCallbackUrl(url)) {
      if (agent == CliAgentKind.opencode) {
        _oauthSubmitting = true;
        if (mounted) {
          setState(() => _oauthMessage = 'Forwarding OpenCode OAuth callback…');
        }
        try {
          final res = await svc.forwardOpenCodeCallback(
            eng.baseUrl,
            eng.headerName,
            url,
          );
          if (res.ok) {
            await _completeOAuthSuccess('OpenCode OAuth completed!');
          } else if (mounted) {
            setState(() => _oauthMessage = res.error ?? 'OAuth callback error');
          }
        } finally {
          _oauthSubmitting = false;
        }
        return beforeLoad;
      }

      if (agent == CliAgentKind.agy) {
        _oauthSubmitting = true;
        if (mounted) {
          setState(() => _oauthMessage = 'Forwarding AGY Hub callback…');
        }
        try {
          final res = await svc.forwardAgyCallback(
            eng.baseUrl,
            eng.headerName,
            url,
          );
          if (res.ok) {
            await _completeOAuthSuccess('AGY Hub account connected!');
          } else if (mounted) {
            setState(() => _oauthMessage = res.error ?? 'Callback error');
          }
        } finally {
          _oauthSubmitting = false;
        }
        return beforeLoad;
      }

      if (!beforeLoad) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await _pollOAuthCompletion();
      }
      return false;
    }

    if (agent == CliAgentKind.claude) {
      final code = BrowserHelper.extractClaudeOAuthCode(url);
      if (code != null) {
        _oauthSubmitting = true;
        if (mounted) {
          setState(
            () => _oauthMessage = 'Submitting Claude authorization code…',
          );
        }
        try {
          final res = await ref
              .read(cliAgentsProvider.notifier)
              .submitClaudeCode(code);
          if (res?.state == 'success') {
            await _completeOAuthSuccess('Claude Code authenticated!');
          } else {
            await _pollOAuthCompletion();
          }
        } finally {
          _oauthSubmitting = false;
        }
        return beforeLoad;
      }
    }
    return false;
  }

  Future<void> _tryExtractClaudeDomCode(
    WebViewController ctrl,
    String url,
  ) async {
    final args = widget.oauthArgs;
    if (args?.oauthAgent != CliAgentKind.claude ||
        _oauthDone ||
        _oauthSubmitting) {
      return;
    }
    if (!url.contains('claude.ai') &&
        !url.contains('claude.com') &&
        !url.contains('anthropic.com')) {
      return;
    }
    try {
      final raw = await ctrl.runJavaScriptReturningResult(
        'document.body ? document.body.innerText : ""',
      );
      var text = raw.toString();
      if (text.startsWith('"') && text.endsWith('"')) {
        text = jsonDecode(text) as String;
      }
      final code = BrowserHelper.extractClaudeOAuthCode(url, pageText: text);
      if (code != null) {
        _oauthSubmitting = true;
        if (mounted) {
          setState(
            () => _oauthMessage =
                'Detected Claude auth code — finishing sign-in…',
          );
        }
        try {
          final res = await ref
              .read(cliAgentsProvider.notifier)
              .submitClaudeCode(code);
          if (res?.state == 'success') {
            await _completeOAuthSuccess('Claude Code authenticated!');
          }
        } finally {
          _oauthSubmitting = false;
        }
      }
    } catch (_) {}
  }

  Future<void> _addTab(String rawUrl) async {
    final targetUrl = BrowserHelper.normalizeUrlOrSearch(rawUrl);
    final tabId = _uuid.v4();
    late final _BrowserTab tab;
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(BrowserHelper.mobileUserAgent)
      ..addJavaScriptChannel(
        'CodePulseBrowserLog',
        onMessageReceived: (msg) {
          if (mounted) {
            setState(() => _consoleLogs.add(msg.message));
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (!mounted) return;
            setState(() => tab.progress = p);
          },
          onNavigationRequest: (request) {
            if (widget.oauthArgs?.oauthAgent != null &&
                BrowserHelper.isLoopbackOAuthCallbackUrl(request.url)) {
              final agent = widget.oauthArgs!.oauthAgent!;
              if (agent == CliAgentKind.opencode || agent == CliAgentKind.agy) {
                unawaited(_handleOAuthUrl(request.url, beforeLoad: true));
                return NavigationDecision.prevent;
              }
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            if (!mounted) return;
            setState(() {
              tab.url = url;
              if (_activeTab?.id == tab.id) _urlCtrl.text = url;
            });
          },
          onPageFinished: (url) async {
            if (!mounted) return;
            String title = url;
            if (!BrowserHelper.isGoogleSignInUrl(url)) {
              try {
                final t = await tab.controller.runJavaScriptReturningResult(
                  'document.title',
                );
                final parsed = t.toString().replaceAll(RegExp(r'^"|"$'), '');
                if (parsed.isNotEmpty) title = parsed;
              } catch (_) {}
              await _hookConsole(tab.controller);
              await _tryExtractClaudeDomCode(tab.controller, url);
            }
            await _handleOAuthUrl(url, beforeLoad: false);
            if (mounted) {
              setState(() {
                tab.url = url;
                tab.title = title;
                tab.progress = 100;
                if (_activeTab?.id == tab.id) _urlCtrl.text = url;
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(targetUrl));

    tab = _BrowserTab(
      id: tabId,
      title: 'New Tab',
      url: targetUrl,
      controller: ctrl,
    );
    setState(() {
      _tabs.add(tab);
      _activeIdx = _tabs.length - 1;
      _urlCtrl.text = targetUrl;
    });
  }

  Future<void> _hookConsole(WebViewController ctrl) async {
    const hookJs = '''
(function(){
  if(window.__cpBrowserConsoleHooked) return;
  window.__cpBrowserConsoleHooked = true;
  ['log','warn','error'].forEach(function(lvl){
    var orig = console[lvl];
    console[lvl] = function(){
      try {
        var msg = Array.prototype.slice.call(arguments).map(function(a){
          return typeof a === 'object' ? JSON.stringify(a) : String(a);
        }).join(' ');
        if(window.CodePulseBrowserLog){
          window.CodePulseBrowserLog.postMessage('['+lvl+'] '+msg);
        }
      } catch(e){}
      if(orig) orig.apply(console, arguments);
    };
  });
})();
''';
    try {
      await ctrl.runJavaScript(hookJs);
    } catch (_) {}
  }

  Future<void> _toggleEruda() async {
    final tab = _activeTab;
    if (tab == null) return;
    if (BrowserHelper.isGoogleSignInUrl(tab.url)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'DevTools disabled on Google Sign-In pages for security.',
          ),
        ),
      );
      return;
    }
    try {
      final res = await tab.controller.runJavaScriptReturningResult(
        BrowserHelper.erudaToggleJs,
      );
      final status = res.toString().replaceAll('"', '');
      if (status == 'missing') {
        _erudaSource ??= await rootBundle.loadString('assets/eruda/eruda.js');
        await tab.controller.runJavaScript(
          BrowserHelper.buildErudaInjectJs(_erudaSource!),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('DevTools error: $e')));
      }
    }
  }

  Future<void> _sendPageToAgent() async {
    final tab = _activeTab;
    if (tab == null) return;
    if (BrowserHelper.isGoogleSignInUrl(tab.url)) return;
    try {
      final raw = await tab.controller.runJavaScriptReturningResult(
        BrowserHelper.extractPageTextJs,
      );
      var str = raw.toString();
      if (str.startsWith('"') && str.endsWith('"')) {
        str = jsonDecode(str) as String;
      }
      final map = Map<String, Object?>.from(jsonDecode(str) as Map);
      final title = (map['title'] as String?) ?? tab.title;
      final url = (map['url'] as String?) ?? tab.url;
      final text = (map['text'] as String?) ?? '';

      await ref
          .read(agentSessionProvider.notifier)
          .sendPrompt(
            'Analyze this web page from CodePulse Browser:\n'
            'Title: $title\nURL: $url\n\nExtracted Text:\n$text',
          );
      if (mounted) {
        context.go(AppRoutes.agent);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed to read page: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tab = _activeTab;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final pulse = context.pulseColors;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 6,
        title: TextField(
          controller: _urlCtrl,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.go,
          style: textTheme.bodyMedium,
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Search or enter URL…',
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          onSubmitted: (val) {
            final url = BrowserHelper.normalizeUrlOrSearch(val);
            tab?.controller.loadRequest(Uri.parse(url));
          },
        ),
        actions: [
          IconButton(
            tooltip: 'Eruda Mobile DevTools',
            onPressed: _toggleEruda,
            icon: const Icon(Icons.bug_report_outlined),
          ),
          IconButton(
            tooltip: 'Send Page to Agent',
            onPressed: _sendPageToAgent,
            icon: Icon(Icons.auto_awesome_outlined, color: scheme.primary),
          ),
          PopupMenuButton<String>(
            onSelected: (action) async {
              if (tab == null) return;
              switch (action) {
                case 'desktop':
                  setState(() => tab.desktopMode = !tab.desktopMode);
                  await tab.controller.setUserAgent(
                    tab.desktopMode
                        ? BrowserHelper.desktopUserAgent
                        : BrowserHelper.mobileUserAgent,
                  );
                  await tab.controller.reload();
                case 'console':
                  setState(() => _showConsole = !_showConsole);
                case 'copy_url':
                  await Clipboard.setData(ClipboardData(text: tab.url));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Copied URL')));
                case 'localhost':
                  await tab.controller.loadRequest(
                    Uri.parse('http://127.0.0.1:41925/api/health'),
                  );
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'desktop',
                child: Text(
                  tab?.desktopMode == true
                      ? 'Switch to Mobile Site'
                      : 'Request Desktop Site',
                ),
              ),
              PopupMenuItem(
                value: 'console',
                child: Text(
                  _showConsole ? 'Hide Console Drawer' : 'Show Console Drawer',
                ),
              ),
              const PopupMenuItem(
                value: 'copy_url',
                child: Text('Copy Page URL'),
              ),
              const PopupMenuItem(
                value: 'localhost',
                child: Text('Inspect Go Engine (:41925/api/health)'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.oauthArgs?.oauthAgent != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: scheme.primaryContainer.withAlpha(85),
              child: Row(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _oauthMessage ??
                          'Auto-OAuth active for ${widget.oauthArgs!.oauthAgent!.title} · Callbacks are captured automatically.',
                      style: textTheme.labelMedium?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      final u = tab?.url ?? widget.oauthArgs!.initialUrl;
                      ref.read(appUpdateServiceProvider).openExternalUrl(u);
                    },
                    child: const Text('External Browser'),
                  ),
                ],
              ),
            ),
          if (tab != null && tab.progress < 100)
            LinearProgressIndicator(value: tab.progress / 100.0),
          // Multi-tab strip + Back/Forward/Reload
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: pulse.obsidianPanel,
              border: Border(bottom: BorderSide(color: pulse.borderSubtle)),
            ),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 16),
                  onPressed: () async {
                    if (await tab?.controller.canGoBack() ?? false) {
                      await tab?.controller.goBack();
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Forward',
                  icon: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                  onPressed: () async {
                    if (await tab?.controller.canGoForward() ?? false) {
                      await tab?.controller.goForward();
                    }
                  },
                ),
                IconButton(
                  tooltip: 'Reload',
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  onPressed: () => tab?.controller.reload(),
                ),
                const VerticalDivider(width: 8),
                Expanded(
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: _tabs.length,
                    itemBuilder: (ctx, idx) {
                      final t = _tabs[idx];
                      final selected = idx == _activeIdx;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 5,
                        ),
                        child: InputChip(
                          selected: selected,
                          label: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onPressed: () {
                            setState(() {
                              _activeIdx = idx;
                              _urlCtrl.text = t.url;
                            });
                          },
                          onDeleted: _tabs.length > 1
                              ? () {
                                  setState(() {
                                    _tabs.removeAt(idx);
                                    _activeIdx = _activeIdx.clamp(
                                      0,
                                      _tabs.length - 1,
                                    );
                                    _urlCtrl.text = _activeTab?.url ?? '';
                                  });
                                }
                              : null,
                        ),
                      );
                    },
                  ),
                ),
                IconButton(
                  tooltip: 'New Tab',
                  icon: const Icon(Icons.add_rounded, size: 20),
                  onPressed: () => _addTab('https://duckduckgo.com'),
                ),
              ],
            ),
          ),
          Expanded(
            child: tab == null
                ? const SizedBox.shrink()
                : WebViewWidget(
                    key: ValueKey(tab.id),
                    controller: tab.controller,
                  ),
          ),
          if (_showConsole)
            Container(
              height: 200,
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
                    child: TextField(
                      controller: _evalCtrl,
                      style: pulse.monoStyle(context, color: pulse.codeText),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Eval JavaScript on active tab…',
                      ),
                      onSubmitted: (js) async {
                        if (js.trim().isEmpty || tab == null) return;
                        if (BrowserHelper.isGoogleSignInUrl(tab.url)) return;
                        final res = await tab.controller
                            .runJavaScriptReturningResult(js);
                        setState(() => _consoleLogs.add('> $js\n< $res'));
                        _evalCtrl.clear();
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
