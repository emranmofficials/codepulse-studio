/// Pure Dart utilities & JS scripts for CodePulse Studio's Developer Browser,
/// ported from AntiGem's `BrowserIdentity` and `ErudaHelper`.
class BrowserHelper {
  BrowserHelper._();

  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const String desktopUserAgent =
      'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static String normalizeUrlOrSearch(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return 'https://duckduckgo.com';
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('about:')) {
      return trimmed;
    }
    if (lower.startsWith('localhost') ||
        lower.startsWith('127.0.0.1') ||
        RegExp(r'^\d{1,3}(\.\d{1,3}){3}(:\d+)?').hasMatch(trimmed)) {
      return 'http://$trimmed';
    }
    if (!trimmed.contains(' ') && trimmed.contains('.')) {
      return 'https://$trimmed';
    }
    return 'https://duckduckgo.com/?q=${Uri.encodeQueryComponent(trimmed)}';
  }

  /// Pages where DevTools / scripts must never be injected.
  static bool isGoogleSignInUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.isEmpty) return false;
    return host == 'accounts.youtube.com' ||
        host == 'myaccount.google.com' ||
        RegExp(r'^accounts\.google\.[a-z.]+$').hasMatch(host);
  }

  static String buildErudaInjectJs(
    String erudaSource, {
    bool showImmediately = true,
  }) {
    return '''
(function() {
  try {
    if (typeof window.eruda === 'undefined') {
      (function() { var module, exports, define;
        $erudaSource
      }).call(window);
    }
    if (typeof window.eruda === 'undefined') return 'failed';
    if (!window.__eruda_inited) {
      window.eruda.init();
      window.__eruda_inited = true;
    }
    ${showImmediately ? 'window.eruda.show();' : ''}
    return 'ok';
  } catch (e) {
    return 'error:' + e;
  }
})();
''';
  }

  static const String erudaToggleJs = '''
(function() {
  try {
    if (typeof window.eruda === 'undefined') return 'missing';
    if (!window.__eruda_inited) {
      window.eruda.init();
      window.__eruda_inited = true;
      window.eruda.show();
      return 'shown';
    }
    var c = document.querySelector('.eruda-container') || document.getElementById('eruda');
    var visible = c ? (window.getComputedStyle(c).display !== 'none') : false;
    if (visible) { window.eruda.hide(); return 'hidden'; }
    window.eruda.show();
    return 'shown';
  } catch (e) {
    return 'error:' + e;
  }
})();
''';

  static const String extractPageTextJs = '''
(function() {
  try {
    var title = document.title || '';
    var text = (document.body && document.body.innerText) ? document.body.innerText : '';
    return JSON.stringify({
      title: title,
      url: location.href,
      text: text.slice(0, 12000)
    });
  } catch (e) {
    return JSON.stringify({ title: '', url: location.href, text: '' });
  }
})();
''';

  /// Matches OAuth loopback callback URLs like
  /// `http://127.0.0.1:1455/auth/callback?code=...&state=...` or `http://localhost:.../callback?...`.
  static bool isLoopbackOAuthCallbackUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'http') return false;
    final host = uri.host.toLowerCase();
    if (host != '127.0.0.1' && host != 'localhost') return false;
    if (!uri.hasPort) return false;
    final pathLower = uri.path.toLowerCase();
    final qp = uri.queryParameters;
    final hasAuthParams =
        qp.containsKey('code') ||
        qp.containsKey('state') ||
        qp.containsKey('error');
    return pathLower.contains('callback') || hasAuthParams;
  }

  /// Extracts Anthropic Claude Code OAuth `code#state` from either the redirect
  /// URL (`platform.claude.com/oauth/code/callback?code=...&state=...`) or page text.
  static String? extractClaudeOAuthCode(String? url, {String? pageText}) {
    if (url != null && url.trim().isNotEmpty) {
      final uri = Uri.tryParse(url.trim());
      if (uri != null) {
        final host = uri.host.toLowerCase();
        if (host.contains('claude.ai') ||
            host.contains('anthropic.com') ||
            host.contains('claude.com')) {
          final code = uri.queryParameters['code']?.trim() ?? '';
          final state = uri.queryParameters['state']?.trim() ?? '';
          if (code.length >= 12) {
            return state.isNotEmpty ? '$code#$state' : code;
          }
        }
      }
    }
    if (pageText != null && pageText.isNotEmpty) {
      final match = RegExp(r'\b([A-Za-z0-9_-]{16,}#[A-Za-z0-9_-]{8,})\b')
          .firstMatch(pageText);
      if (match != null) {
        return match.group(1);
      }
    }
    return null;
  }
}
