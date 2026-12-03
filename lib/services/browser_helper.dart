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
}
