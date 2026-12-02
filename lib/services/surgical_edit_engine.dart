import 'dart:math' as math;

class SurgicalEditResult {
  const SurgicalEditResult({
    required this.success,
    required this.updatedContent,
    required this.unifiedDiff,
    required this.addedLines,
    required this.removedLines,
    this.error,
  });

  final bool success;
  final String updatedContent;
  final String unifiedDiff;
  final int addedLines;
  final int removedLines;
  final String? error;
}

/// Surgical search-and-replace engine with CRLF normalization, trimmed-line
/// fallback matching, and unified diff generation.
class SurgicalEditEngine {
  SurgicalEditEngine._();

  static SurgicalEditResult applyEdit({
    required String originalContent,
    required String target,
    required String replacement,
    String filePath = 'file',
  }) {
    final normalizedOrig = originalContent.replaceAll('\r\n', '\n');
    final normalizedTarget = target.replaceAll('\r\n', '\n');
    final normalizedReplacement = replacement.replaceAll('\r\n', '\n');

    if (normalizedTarget.isEmpty) {
      return SurgicalEditResult(
        success: false,
        updatedContent: originalContent,
        unifiedDiff: '',
        addedLines: 0,
        removedLines: 0,
        error: 'Target text cannot be empty.',
      );
    }

    String updated;
    if (normalizedOrig.contains(normalizedTarget)) {
      updated = normalizedOrig.replaceAll(normalizedTarget, normalizedReplacement);
    } else {
      // Fallback: line-trimmed matching for slight indentation/trailing space drift.
      final fallback = _tryLineTrimmedReplace(
        normalizedOrig,
        normalizedTarget,
        normalizedReplacement,
      );
      if (fallback == null) {
        return SurgicalEditResult(
          success: false,
          updatedContent: originalContent,
          unifiedDiff: '',
          addedLines: 0,
          removedLines: 0,
          error: 'Target block was not found in $filePath.',
        );
      }
      updated = fallback;
    }

    final diffInfo = buildUnifiedDiff(
      before: normalizedOrig,
      after: updated,
      filePath: filePath,
    );

    return SurgicalEditResult(
      success: true,
      updatedContent: updated,
      unifiedDiff: diffInfo.diff,
      addedLines: diffInfo.added,
      removedLines: diffInfo.removed,
    );
  }

  static String? _tryLineTrimmedReplace(
    String source,
    String target,
    String replacement,
  ) {
    final srcLines = source.split('\n');
    final tgtLines = target.split('\n');
    if (tgtLines.isEmpty || tgtLines.length > srcLines.length) return null;

    for (var i = 0; i <= srcLines.length - tgtLines.length; i++) {
      var match = true;
      for (var j = 0; j < tgtLines.length; j++) {
        if (srcLines[i + j].trim() != tgtLines[j].trim()) {
          match = false;
          break;
        }
      }
      if (match) {
        final before = srcLines.sublist(0, i);
        final after = srcLines.sublist(i + tgtLines.length);
        return [...before, ...replacement.split('\n'), ...after].join('\n');
      }
    }
    return null;
  }

  static ({String diff, int added, int removed}) buildUnifiedDiff({
    required String before,
    required String after,
    String filePath = 'file',
  }) {
    final a = before.isEmpty ? <String>[] : before.replaceAll('\r\n', '\n').split('\n');
    final b = after.isEmpty ? <String>[] : after.replaceAll('\r\n', '\n').split('\n');

    // Compute LCS DP table on lines (capped safely for huge files).
    if (a.length * b.length > 400000) {
      return (
        diff: '--- a/$filePath\n+++ b/$filePath\n@@ -1,${a.length} +1,${b.length} @@\n'
            '${a.take(20).map((l) => '-$l').join('\n')}\n'
            '${b.take(20).map((l) => '+$l').join('\n')}',
        added: b.length,
        removed: a.length,
      );
    }

    final n = a.length;
    final m = b.length;
    final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        if (a[i] == b[j]) {
          dp[i][j] = dp[i + 1][j + 1] + 1;
        } else {
          dp[i][j] = math.max(dp[i + 1][j], dp[i][j + 1]);
        }
      }
    }

    final lines = <String>[];
    var i = 0;
    var j = 0;
    var added = 0;
    var removed = 0;

    while (i < n && j < m) {
      if (a[i] == b[j]) {
        lines.add(' ${a[i]}');
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        lines.add('-${a[i]}');
        removed++;
        i++;
      } else {
        lines.add('+${b[j]}');
        added++;
        j++;
      }
    }
    while (i < n) {
      lines.add('-${a[i++]}');
      removed++;
    }
    while (j < m) {
      lines.add('+${b[j++]}');
      added++;
    }

    final header = '--- a/$filePath\n+++ b/$filePath\n@@ -1,$n +1,$m @@';
    return (
      diff: '$header\n${lines.join('\n')}',
      added: added,
      removed: removed,
    );
  }
}
