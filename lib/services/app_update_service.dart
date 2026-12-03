import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.currentVersionCode,
    required this.currentVersionName,
    required this.downloadUrl,
    required this.changelog,
    this.isCritical = false,
    this.isBeta = false,
  });

  final int versionCode;
  final String versionName;
  final int currentVersionCode;
  final String currentVersionName;
  final String downloadUrl;
  final List<String> changelog;
  final bool isCritical;
  final bool isBeta;
}

class InstalledAppVersion {
  const InstalledAppVersion({
    required this.versionCode,
    required this.versionName,
  });

  final int versionCode;
  final String versionName;
}

/// AntiGem-style OTA app updater powered by GitHub `version.json`,
/// GitHub Releases APK assets, streaming download, and Android FileProvider installer.
class AppUpdateService {
  AppUpdateService({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final http.Client _http;

  static const _channel = MethodChannel('com.codepulse.studio/updater');
  static const defaultRepoUrl =
      'https://github.com/emranmofficials/codepulse-studio';
  static const defaultVersionJsonUrl =
      'https://raw.githubusercontent.com/emranmofficials/codepulse-studio/main/version.json';

  static String defaultApkUrlForVersion(String versionName) =>
      '$defaultRepoUrl/releases/download/v$versionName/CodePulse-Studio-v$versionName.apk';

  Future<InstalledAppVersion> getInstalledVersion() async {
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>(
        'getAppVersion',
      );
      if (map != null) {
        return InstalledAppVersion(
          versionCode: (map['versionCode'] as num?)?.toInt() ?? 1,
          versionName: (map['versionName'] as String?) ?? '1.0.0',
        );
      }
    } catch (_) {}
    return const InstalledAppVersion(versionCode: 1, versionName: '1.0.0');
  }

  /// Pure parser matching AntiGem's version.json schema (stable + optional beta block).
  static AppUpdateInfo? parseVersionJson({
    required String rawJson,
    required int currentVersionCode,
    required String currentVersionName,
    bool betaEnabled = false,
  }) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) return null;
    final json = Map<String, Object?>.from(decoded);

    final stableCode = (json['version_code'] as num?)?.toInt() ?? 0;
    final stableName = (json['version_name'] as String?) ?? '1.0.0';
    final stableChangelog = _parseChangelog(json['changelog']);

    var targetCode = stableCode;
    var targetName = stableName;
    var targetChangelog = stableChangelog;
    var targetUrl = (json['download_url'] as String?) ?? '';
    var isBetaRelease = false;

    if (betaEnabled && json['beta'] is Map) {
      final beta = Map<String, Object?>.from(json['beta'] as Map);
      final betaCode = (beta['version_code'] as num?)?.toInt() ?? 0;
      final betaName = (beta['version_name'] as String?) ?? '';
      if (betaCode > stableCode && betaName.isNotEmpty) {
        targetCode = betaCode;
        targetName = betaName;
        targetChangelog = _parseChangelog(beta['changelog']);
        targetUrl = (beta['download_url'] as String?) ?? '';
        isBetaRelease = true;
      }
    }

    if (targetCode <= currentVersionCode || targetName.isEmpty) {
      return null;
    }

    final minSupported =
        (json['min_supported_version_code'] as num?)?.toInt() ?? 0;
    final isCritical =
        (json['is_critical'] as bool?) == true ||
        currentVersionCode < minSupported;

    final resolvedUrl = targetUrl.trim().isNotEmpty
        ? targetUrl.trim()
        : defaultApkUrlForVersion(targetName);

    return AppUpdateInfo(
      versionCode: targetCode,
      versionName: targetName,
      currentVersionCode: currentVersionCode,
      currentVersionName: currentVersionName,
      downloadUrl: resolvedUrl,
      changelog: targetChangelog,
      isCritical: isCritical,
      isBeta: isBetaRelease,
    );
  }

  static List<String> _parseChangelog(Object? raw) {
    if (raw is List) {
      final items = raw
          .map((e) => e?.toString().trim() ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
      if (items.isNotEmpty) return items;
    } else if (raw is String && raw.trim().isNotEmpty) {
      return [raw.trim()];
    }
    return const ['General performance optimizations and bug fixes.'];
  }

  Future<AppUpdateInfo?> checkForUpdates({
    String versionJsonUrl = defaultVersionJsonUrl,
    bool betaEnabled = false,
    bool verifyPublished = true,
  }) async {
    final installed = await getInstalledVersion();
    final res = await _http
        .get(
          Uri.parse(versionJsonUrl),
          headers: {
            'User-Agent': 'CodePulse-Updater/${installed.versionName}',
            'Cache-Control': 'no-cache',
          },
        )
        .timeout(const Duration(seconds: 15));

    if (res.statusCode == 404) {
      throw Exception('version.json not found on GitHub (HTTP 404).');
    }
    if (res.statusCode == 403) {
      throw Exception('GitHub rate limit reached or access denied (HTTP 403).');
    }
    if (res.statusCode >= 300) {
      throw Exception('Failed to check updates (HTTP ${res.statusCode}).');
    }

    final info = parseVersionJson(
      rawJson: res.body,
      currentVersionCode: installed.versionCode,
      currentVersionName: installed.versionName,
      betaEnabled: betaEnabled,
    );
    if (info == null) return null;

    if (verifyPublished) {
      final published = await _isPublished(
        info.downloadUrl,
        installed.versionName,
      );
      if (!published) return null;
    }

    return info;
  }

  Future<bool> _isPublished(String url, String currentVersion) async {
    try {
      final res = await _http
          .head(
            Uri.parse(url),
            headers: {'User-Agent': 'CodePulse-Updater/$currentVersion'},
          )
          .timeout(const Duration(seconds: 12));
      return res.statusCode >= 200 && res.statusCode < 400;
    } catch (_) {
      return false;
    }
  }

  /// Downloads APK into private app cache directory with streaming byte progress.
  Future<File> downloadApk({
    required String downloadUrl,
    required void Function(double progress, int downloadedBytes, int totalBytes)
    onProgress,
  }) async {
    final req = http.Request('GET', Uri.parse(downloadUrl));
    req.headers['User-Agent'] = 'CodePulse-Updater/1.0';
    final streamed = await _http.send(req).timeout(const Duration(seconds: 60));

    if (streamed.statusCode >= 300) {
      throw Exception('Download failed: HTTP ${streamed.statusCode}');
    }

    final totalBytes = streamed.contentLength ?? 0;
    final cacheDir = await getTemporaryDirectory();
    final outPath = p.join(
      cacheDir.path,
      'codepulse_update_${DateTime.now().millisecondsSinceEpoch}.apk',
    );
    final outFile = File(outPath);
    final sink = outFile.openWrite();
    var downloaded = 0;

    try {
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        downloaded += chunk.length;
        final progress = totalBytes > 0
            ? (downloaded / totalBytes).clamp(0.0, 1.0)
            : 0.0;
        onProgress(progress, downloaded, totalBytes);
      }
      await sink.flush();
      await sink.close();
      return outFile;
    } catch (e) {
      await sink.close();
      if (await outFile.exists()) {
        await outFile.delete();
      }
      rethrow;
    }
  }

  /// Launches Android's native PackageInstaller via FileProvider.
  /// Returns `'launched'` or `'needs_permission'` (opened Unknown Sources settings).
  Future<String> installApk(String apkPath) async {
    final status = await _channel.invokeMethod<String>('installApk', {
      'path': apkPath,
    });
    return status ?? 'launched';
  }

  Future<void> openExternalUrl(String url) async {
    await _channel.invokeMethod<bool>('openUrl', {'url': url});
  }

  Future<void> openGitHubReleases() async {
    await openExternalUrl('$defaultRepoUrl/releases');
  }
}
