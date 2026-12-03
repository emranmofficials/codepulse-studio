import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Semantic tokens modeled after AntiGem's design system.
@immutable
class CodePulseColors extends ThemeExtension<CodePulseColors> {
  const CodePulseColors({
    required this.obsidianCanvas,
    required this.obsidianPanel,
    required this.obsidianElevated,
    required this.userBubble,
    required this.thinkingBg,
    required this.codeBg,
    required this.codeText,
    required this.borderSubtle,
    required this.fillSubtle,
    required this.violetAccent,
    required this.emeraldSuccess,
    required this.cyanTelemetry,
    required this.amberWarning,
    required this.diffAddedBg,
    required this.diffAddedFg,
    required this.diffRemovedBg,
    required this.diffRemovedFg,
    required this.syntaxKeyword,
    required this.syntaxString,
    required this.syntaxComment,
    required this.codeFontFamily,
  });

  final Color obsidianCanvas;
  final Color obsidianPanel;
  final Color obsidianElevated;
  final Color userBubble;
  final Color thinkingBg;
  final Color codeBg;
  final Color codeText;
  final Color borderSubtle;
  final Color fillSubtle;
  final Color violetAccent;
  final Color emeraldSuccess;
  final Color cyanTelemetry;
  final Color amberWarning;
  final Color diffAddedBg;
  final Color diffAddedFg;
  final Color diffRemovedBg;
  final Color diffRemovedFg;
  final Color syntaxKeyword;
  final Color syntaxString;
  final Color syntaxComment;
  final String codeFontFamily;

  TextStyle monoStyle(
    BuildContext context, {
    Color? color,
    FontWeight? fontWeight,
    double? height,
  }) {
    final base = Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    return GoogleFonts.jetBrainsMono(
      textStyle: base.copyWith(
        color: color ?? Theme.of(context).colorScheme.onSurface,
        fontWeight: fontWeight,
        height: height,
      ),
    );
  }

  @override
  CodePulseColors copyWith({
    Color? obsidianCanvas,
    Color? obsidianPanel,
    Color? obsidianElevated,
    Color? userBubble,
    Color? thinkingBg,
    Color? codeBg,
    Color? codeText,
    Color? borderSubtle,
    Color? fillSubtle,
    Color? violetAccent,
    Color? emeraldSuccess,
    Color? cyanTelemetry,
    Color? amberWarning,
    Color? diffAddedBg,
    Color? diffAddedFg,
    Color? diffRemovedBg,
    Color? diffRemovedFg,
    Color? syntaxKeyword,
    Color? syntaxString,
    Color? syntaxComment,
    String? codeFontFamily,
  }) {
    return CodePulseColors(
      obsidianCanvas: obsidianCanvas ?? this.obsidianCanvas,
      obsidianPanel: obsidianPanel ?? this.obsidianPanel,
      obsidianElevated: obsidianElevated ?? this.obsidianElevated,
      userBubble: userBubble ?? this.userBubble,
      thinkingBg: thinkingBg ?? this.thinkingBg,
      codeBg: codeBg ?? this.codeBg,
      codeText: codeText ?? this.codeText,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      fillSubtle: fillSubtle ?? this.fillSubtle,
      violetAccent: violetAccent ?? this.violetAccent,
      emeraldSuccess: emeraldSuccess ?? this.emeraldSuccess,
      cyanTelemetry: cyanTelemetry ?? this.cyanTelemetry,
      amberWarning: amberWarning ?? this.amberWarning,
      diffAddedBg: diffAddedBg ?? this.diffAddedBg,
      diffAddedFg: diffAddedFg ?? this.diffAddedFg,
      diffRemovedBg: diffRemovedBg ?? this.diffRemovedBg,
      diffRemovedFg: diffRemovedFg ?? this.diffRemovedFg,
      syntaxKeyword: syntaxKeyword ?? this.syntaxKeyword,
      syntaxString: syntaxString ?? this.syntaxString,
      syntaxComment: syntaxComment ?? this.syntaxComment,
      codeFontFamily: codeFontFamily ?? this.codeFontFamily,
    );
  }

  @override
  CodePulseColors lerp(ThemeExtension<CodePulseColors>? other, double t) {
    if (other is! CodePulseColors) return this;
    return CodePulseColors(
      obsidianCanvas: Color.lerp(obsidianCanvas, other.obsidianCanvas, t)!,
      obsidianPanel: Color.lerp(obsidianPanel, other.obsidianPanel, t)!,
      obsidianElevated: Color.lerp(
        obsidianElevated,
        other.obsidianElevated,
        t,
      )!,
      userBubble: Color.lerp(userBubble, other.userBubble, t)!,
      thinkingBg: Color.lerp(thinkingBg, other.thinkingBg, t)!,
      codeBg: Color.lerp(codeBg, other.codeBg, t)!,
      codeText: Color.lerp(codeText, other.codeText, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      fillSubtle: Color.lerp(fillSubtle, other.fillSubtle, t)!,
      violetAccent: Color.lerp(violetAccent, other.violetAccent, t)!,
      emeraldSuccess: Color.lerp(emeraldSuccess, other.emeraldSuccess, t)!,
      cyanTelemetry: Color.lerp(cyanTelemetry, other.cyanTelemetry, t)!,
      amberWarning: Color.lerp(amberWarning, other.amberWarning, t)!,
      diffAddedBg: Color.lerp(diffAddedBg, other.diffAddedBg, t)!,
      diffAddedFg: Color.lerp(diffAddedFg, other.diffAddedFg, t)!,
      diffRemovedBg: Color.lerp(diffRemovedBg, other.diffRemovedBg, t)!,
      diffRemovedFg: Color.lerp(diffRemovedFg, other.diffRemovedFg, t)!,
      syntaxKeyword: Color.lerp(syntaxKeyword, other.syntaxKeyword, t)!,
      syntaxString: Color.lerp(syntaxString, other.syntaxString, t)!,
      syntaxComment: Color.lerp(syntaxComment, other.syntaxComment, t)!,
      codeFontFamily: codeFontFamily,
    );
  }
}

class AntiGemThemePreset {
  const AntiGemThemePreset({
    required this.id,
    required this.name,
    required this.description,
    required this.isDark,
    required this.colorScheme,
    required this.tokens,
    this.isBuiltIn = true,
  });

  final String id;
  final String name;
  final String description;
  final bool isDark;
  final ColorScheme colorScheme;
  final CodePulseColors tokens;
  final bool isBuiltIn;

  static String _hex(Color c) =>
      '#${c.toARGB32().toRadixString(16).padLeft(8, '0').toUpperCase()}';

  static Color _parseHex(Object? raw, Color fallback) {
    if (raw is int) return Color(raw);
    if (raw is String) {
      var s = raw.trim().replaceFirst('#', '');
      if (s.length == 6) s = 'FF$s';
      final val = int.tryParse(s, radix: 16);
      if (val != null) return Color(val);
    }
    return fallback;
  }

  Map<String, Object?> toJson() => {
    'format': 'codepulse_theme_v1',
    'id': id,
    'name': name,
    'about': description,
    'dark': isDark,
    'colors': {
      'primary': _hex(colorScheme.primary),
      'secondary': _hex(colorScheme.secondary),
      'surface': _hex(colorScheme.surface),
      'onSurface': _hex(colorScheme.onSurface),
      'panel': _hex(tokens.obsidianPanel),
      'elevated': _hex(tokens.obsidianElevated),
      'codeBg': _hex(tokens.codeBg),
      'codeText': _hex(tokens.codeText),
      'syntaxKeyword': _hex(tokens.syntaxKeyword),
      'syntaxString': _hex(tokens.syntaxString),
      'syntaxComment': _hex(tokens.syntaxComment),
    },
  };

  static AntiGemThemePreset fromJson(Map<String, Object?> map) {
    final isDark = (map['dark'] as bool?) ?? true;
    final colors = map['colors'] is Map
        ? Map<String, Object?>.from(map['colors'] as Map)
        : map;
    final base = AppTheme.byId(
      isDark ? 'graphite' : 'porcelain',
      fallbackDark: isDark,
    );
    final primary = _parseHex(colors['primary'], base.colorScheme.primary);
    final secondary = _parseHex(
      colors['secondary'],
      base.colorScheme.secondary,
    );
    final surface = _parseHex(
      colors['surface'] ?? colors['background'],
      base.colorScheme.surface,
    );
    final onSurface = _parseHex(
      colors['onSurface'] ?? colors['text'],
      isDark ? const Color(0xFFF3F4F6) : const Color(0xFF1C1917),
    );
    final panel = _parseHex(
      colors['panel'] ?? colors['editorPanel'],
      base.tokens.obsidianPanel,
    );
    final elevated = _parseHex(
      colors['elevated'] ?? colors['surfaceContainer'],
      base.tokens.obsidianElevated,
    );
    final codeBg = _parseHex(
      colors['codeBg'] ?? colors['editorBg'],
      base.tokens.codeBg,
    );
    final codeText = _parseHex(
      colors['codeText'] ?? colors['editorText'],
      base.tokens.codeText,
    );
    final keyword = _parseHex(
      colors['syntaxKeyword'],
      base.tokens.syntaxKeyword,
    );
    final strColor = _parseHex(
      colors['syntaxString'],
      base.tokens.syntaxString,
    );
    final comment = _parseHex(
      colors['syntaxComment'],
      base.tokens.syntaxComment,
    );

    return AppTheme.createCustomPreset(
      id:
          (map['id'] as String?) ??
          'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: (map['name'] as String?) ?? 'Custom Theme',
      description:
          (map['about'] as String?) ??
          (map['description'] as String?) ??
          'Imported custom theme',
      isDark: isDark,
      primary: primary,
      secondary: secondary,
      surface: surface,
      onSurface: onSurface,
      panel: panel,
      elevated: elevated,
      codeBg: codeBg,
      codeText: codeText,
      syntaxKeyword: keyword,
      syntaxString: strColor,
      syntaxComment: comment,
    );
  }
}

/// AntiGem-inspired theme presets: Graphite, Discord, Amber Night, Obsidian, Porcelain.
class AppTheme {
  AppTheme._();

  static const List<Color> accentSwatches = [
    Color(0xFFF0A04B),
    Color(0xFFD97757),
    Color(0xFF5865F2),
    Color(0xFF22C55E),
    Color(0xFF06B6D4),
    Color(0xFFA855F7),
    Color(0xFFF43F5E),
    Color(0xFF3B82F6),
    Color(0xFFD97706),
  ];

  static const List<Color> surfaceDarkSwatches = [
    Color(0xFF141414),
    Color(0xFF141413),
    Color(0xFF0B0E14),
    Color(0xFF1E1F22),
    Color(0xFF0F172A),
    Color(0xFF1A1612),
    Color(0xFF000000),
  ];

  static const List<Color> surfaceLightSwatches = [
    Color(0xFFF9F9FB),
    Color(0xFFFAF9F5),
    Color(0xFFFFFFFF),
    Color(0xFFF5F3EE),
    Color(0xFFF1F5F9),
  ];

  static final List<AntiGemThemePreset> presets = [
    _graphite,
    _antigemTerracotta,
    _antigemWarmCream,
    _discord,
    _amberNight,
    _obsidian,
    _porcelain,
  ];

  static List<AntiGemThemePreset> allThemes([
    List<AntiGemThemePreset> customPresets = const [],
  ]) => [...presets, ...customPresets];

  static AntiGemThemePreset byId(
    String id, {
    bool fallbackDark = true,
    List<AntiGemThemePreset> customPresets = const [],
  }) {
    final normalized = switch (id) {
      'antigem_terracotta' => 'terracotta_night',
      'antigem_cream' => 'warm_cream',
      'antigem_dark' => 'amber_night',
      _ => id,
    };
    for (final p in [...presets, ...customPresets]) {
      if (p.id == normalized || p.id == id) return p;
    }
    return fallbackDark ? _graphite : _porcelain;
  }

  /// Port of AntiGem `CodeEditorView.readable()` WCAG luminance contrast adjuster.
  static double _relativeLuminance(Color c) {
    double lin(double ch) => ch <= 0.03928
        ? ch / 12.92
        : math.pow((ch + 0.055) / 1.055, 2.4).toDouble();
    return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
  }

  static double contrastRatio(Color fg, Color bg) {
    final l1 = _relativeLuminance(fg);
    final l2 = _relativeLuminance(bg);
    final bright = math.max(l1, l2);
    final dark = math.min(l1, l2);
    return (bright + 0.05) / (dark + 0.05);
  }

  static Color readableColor(
    Color color,
    Color background, {
    double minContrast = 3.0,
  }) {
    if (contrastRatio(color, background) >= minContrast) return color;
    final hsl = HSLColor.fromColor(color);
    final bgDark = _relativeLuminance(background) < 0.5;
    final step = bgDark ? 0.04 : -0.04;
    var current = hsl;
    for (var i = 0; i < 25; i++) {
      final nextLight = (current.lightness + step).clamp(0.05, 0.96);
      current = current.withLightness(nextLight);
      final candidate = current.toColor();
      if (contrastRatio(candidate, background) >= minContrast) {
        return candidate;
      }
    }
    return current.toColor();
  }

  static AntiGemThemePreset createCustomPreset({
    required String id,
    required String name,
    required String description,
    required bool isDark,
    required Color primary,
    required Color secondary,
    required Color surface,
    required Color onSurface,
    required Color panel,
    required Color elevated,
    required Color codeBg,
    required Color codeText,
    required Color syntaxKeyword,
    required Color syntaxString,
    required Color syntaxComment,
  }) {
    final base = isDark ? _graphite : _porcelain;
    final primaryContainer = Color.lerp(surface, primary, 0.24)!;
    final onPrimary = contrastRatio(Colors.black, primary) >= 4.5
        ? const Color(0xFF111111)
        : Colors.white;
    final onSecondary = contrastRatio(Colors.black, secondary) >= 4.5
        ? const Color(0xFF111111)
        : Colors.white;
    final outlineVariant = onSurface.withValues(alpha: 0.14);

    return AntiGemThemePreset(
      id: id,
      name: name,
      description: description,
      isDark: isDark,
      isBuiltIn: false,
      colorScheme: base.colorScheme.copyWith(
        brightness: isDark ? Brightness.dark : Brightness.light,
        primary: primary,
        onPrimary: onPrimary,
        primaryContainer: primaryContainer,
        onPrimaryContainer: readableColor(
          primary,
          primaryContainer,
          minContrast: 4.5,
        ),
        secondary: secondary,
        onSecondary: onSecondary,
        surface: surface,
        onSurface: onSurface,
        surfaceContainerLowest: isDark
            ? Color.lerp(surface, Colors.black, 0.25)!
            : Colors.white,
        surfaceContainerLow: panel,
        surfaceContainer: elevated,
        surfaceContainerHigh: Color.lerp(elevated, onSurface, 0.05)!,
        surfaceContainerHighest: Color.lerp(elevated, onSurface, 0.10)!,
        onSurfaceVariant: onSurface.withValues(alpha: 0.70),
        outlineVariant: outlineVariant,
      ),
      tokens: base.tokens.copyWith(
        obsidianCanvas: surface,
        obsidianPanel: panel,
        obsidianElevated: elevated,
        userBubble: Color.lerp(surface, primary, 0.16)!,
        thinkingBg: panel,
        codeBg: codeBg,
        codeText: readableColor(codeText, codeBg, minContrast: 4.5),
        borderSubtle: outlineVariant,
        fillSubtle: Color.lerp(panel, onSurface, 0.04)!,
        syntaxKeyword: readableColor(syntaxKeyword, codeBg, minContrast: 3.0),
        syntaxString: readableColor(syntaxString, codeBg, minContrast: 3.0),
        syntaxComment: readableColor(syntaxComment, codeBg, minContrast: 2.6),
      ),
    );
  }

  static List<AntiGemThemePreset> decodeCustomThemesList(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return const [];
    try {
      final list = jsonDecode(rawJson) as List<dynamic>;
      return list
          .whereType<Map>()
          .map((m) => AntiGemThemePreset.fromJson(Map<String, Object?>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static String encodeCustomThemesList(List<AntiGemThemePreset> list) {
    return jsonEncode(list.map((t) => t.toJson()).toList());
  }

  static ThemeData buildTheme(AntiGemThemePreset preset) {
    final scheme = preset.colorScheme;
    final tokens = preset.tokens;
    final baseTextTheme = GoogleFonts.interTextTheme(
      preset.isDark ? ThemeData.dark().textTheme : ThemeData.light().textTheme,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: preset.isDark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: baseTextTheme.apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: tokens.obsidianElevated,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: tokens.borderSubtle),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.fillSubtle,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: tokens.borderSubtle),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: tokens.borderSubtle),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
      ),
      extensions: [tokens],
    );
  }

  static final _graphite = AntiGemThemePreset(
    id: 'graphite',
    name: 'Graphite',
    description: 'Warm charcoal with a glowing amber accent',
    isDark: true,
    colorScheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFFF0A04B),
      onPrimary: Color(0xFF111111),
      primaryContainer: Color(0xFF4C3825),
      onPrimaryContainer: Color(0xFFF7C290),
      secondary: Color(0xFFD9822B),
      onSecondary: Color(0xFF111111),
      secondaryContainer: Color(0xFF47311F),
      onSecondaryContainer: Color(0xFFE9AF7E),
      tertiary: Color(0xFFB794F4),
      onTertiary: Color(0xFF111111),
      tertiaryContainer: Color(0xFF3D354D),
      onTertiaryContainer: Color(0xFFCFBAFA),
      error: Color(0xFFEF6B6B),
      onError: Color(0xFF111111),
      errorContainer: Color(0xFF492A29),
      onErrorContainer: Color(0xFFF99A96),
      surface: Color(0xFF121212),
      onSurface: Color(0xFFEDEBE8),
      surfaceContainerLowest: Color(0xFF070707),
      surfaceContainerLow: Color(0xFF161617),
      surfaceContainer: Color(0xFF1B1B1C),
      surfaceContainerHigh: Color(0xFF252526),
      surfaceContainerHighest: Color(0xFF2C2C2D),
      onSurfaceVariant: Color(0xFFA29E98),
      outline: Color(0xFF7A7773),
      outlineVariant: Color(0xFF333232),
    ),
    tokens: const CodePulseColors(
      obsidianCanvas: Color(0xFF121212),
      obsidianPanel: Color(0xFF161617),
      obsidianElevated: Color(0xFF1B1B1C),
      userBubble: Color(0xFF262628),
      thinkingBg: Color(0xFF1D1D1E),
      codeBg: Color(0xFF161616),
      codeText: Color(0xFFE6E6E6),
      borderSubtle: Color(0xFF343334),
      fillSubtle: Color(0xFF272728),
      violetAccent: Color(0xFFB794F4),
      emeraldSuccess: Color(0xFF5BD18A),
      cyanTelemetry: Color(0xFF6CB4F2),
      amberWarning: Color(0xFFF4C152),
      diffAddedBg: Color(0xFF273A2D),
      diffAddedFg: Color(0xFFA8DDB8),
      diffRemovedBg: Color(0xFF402827),
      diffRemovedFg: Color(0xFFF0ABA8),
      syntaxKeyword: Color(0xFFC678DD),
      syntaxString: Color(0xFF98C379),
      syntaxComment: Color(0xFF6B717D),
      codeFontFamily: 'JetBrainsMono',
    ),
  );

  static final _antigemTerracotta = AntiGemThemePreset(
    id: 'terracotta_night',
    name: 'Terracotta Night',
    description: 'Warm Obsidian (#141413) with Terracotta (#D97757)',
    isDark: true,
    colorScheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFFD97757),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFF4B281E),
      onPrimaryContainer: Color(0xFFFFD8CC),
      secondary: Color(0xFFC96442),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFF3D241C),
      onSecondaryContainer: Color(0xFFF7B9A4),
      tertiary: Color(0xFF6B9CF2),
      onTertiary: Color(0xFF111111),
      tertiaryContainer: Color(0xFF23304A),
      onTertiaryContainer: Color(0xFFBDD4FA),
      error: Color(0xFFEF6B6B),
      onError: Color(0xFF111111),
      errorContainer: Color(0xFF492A29),
      onErrorContainer: Color(0xFFF99A96),
      surface: Color(0xFF141413),
      onSurface: Color(0xFFF5F4EF),
      surfaceContainerLowest: Color(0xFF0B0B0A),
      surfaceContainerLow: Color(0xFF1B1B19),
      surfaceContainer: Color(0xFF21211E),
      surfaceContainerHigh: Color(0xFF292925),
      surfaceContainerHighest: Color(0xFF32312D),
      onSurfaceVariant: Color(0xFFA8A69E),
      outline: Color(0xFF7D7B74),
      outlineVariant: Color(0xFF34332F),
    ),
    tokens: const CodePulseColors(
      obsidianCanvas: Color(0xFF141413),
      obsidianPanel: Color(0xFF1B1B19),
      obsidianElevated: Color(0xFF21211E),
      userBubble: Color(0xFF2C2A26),
      thinkingBg: Color(0xFF1E1D1A),
      codeBg: Color(0xFF1A1917),
      codeText: Color(0xFFF5F4EF),
      borderSubtle: Color(0xFF34332F),
      fillSubtle: Color(0xFF272623),
      violetAccent: Color(0xFFB794F4),
      emeraldSuccess: Color(0xFF4ADE80),
      cyanTelemetry: Color(0xFF6B9CF2),
      amberWarning: Color(0xFFD97757),
      diffAddedBg: Color(0xFF21392E),
      diffAddedFg: Color(0xFFA5E4B4),
      diffRemovedBg: Color(0xFF3D272B),
      diffRemovedFg: Color(0xFFF5AFAB),
      syntaxKeyword: Color(0xFFE58C72),
      syntaxString: Color(0xFF98C379),
      syntaxComment: Color(0xFF7A7870),
      codeFontFamily: 'JetBrainsMono',
    ),
  );

  static final _antigemWarmCream = AntiGemThemePreset(
    id: 'warm_cream',
    name: 'Warm Cream',
    description: 'Warm parchment (#FAF9F5) with Terracotta accent',
    isDark: false,
    colorScheme: const ColorScheme(
      brightness: Brightness.light,
      primary: Color(0xFFD97757),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFFDE6DE),
      onPrimaryContainer: Color(0xFF5A2413),
      secondary: Color(0xFFC15F3C),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFF7D9CE),
      onSecondaryContainer: Color(0xFF4D1D0D),
      tertiary: Color(0xFF4F6D9A),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFDDE7F7),
      onTertiaryContainer: Color(0xFF1A2B45),
      error: Color(0xFFDC2626),
      onError: Colors.white,
      errorContainer: Color(0xFFFEE2E2),
      onErrorContainer: Color(0xFF7F1D1D),
      surface: Color(0xFFFAF9F5),
      onSurface: Color(0xFF1C1B18),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFF4F2EC),
      surfaceContainer: Color(0xFFEEEBE3),
      surfaceContainerHigh: Color(0xFFE7E3D9),
      surfaceContainerHighest: Color(0xFFDFDAD0),
      onSurfaceVariant: Color(0xFF625F57),
      outline: Color(0xFF8C887E),
      outlineVariant: Color(0xFFE2DDD3),
    ),
    tokens: const CodePulseColors(
      obsidianCanvas: Color(0xFFFAF9F5),
      obsidianPanel: Color(0xFFF3F1EA),
      obsidianElevated: Colors.white,
      userBubble: Color(0xFFEAE6DC),
      thinkingBg: Color(0xFFF2EFE7),
      codeBg: Color(0xFF1E1E1C),
      codeText: Color(0xFFF5F5F4),
      borderSubtle: Color(0xFFE2DDD3),
      fillSubtle: Color(0xFFF0EDE4),
      violetAccent: Color(0xFF8B5CF6),
      emeraldSuccess: Color(0xFF16A34A),
      cyanTelemetry: Color(0xFF2563EB),
      amberWarning: Color(0xFFD97757),
      diffAddedBg: Color(0xFFDCFCE7),
      diffAddedFg: Color(0xFF166534),
      diffRemovedBg: Color(0xFFFEE2E2),
      diffRemovedFg: Color(0xFF991B1B),
      syntaxKeyword: Color(0xFFC678DD),
      syntaxString: Color(0xFF98C379),
      syntaxComment: Color(0xFF7F848E),
      codeFontFamily: 'JetBrainsMono',
    ),
  );

  static final _discord = AntiGemThemePreset(
    id: 'discord',
    name: 'Discord Dark',
    description: 'Deep slate greys with blurple accent & teal highlights',
    isDark: true,
    colorScheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFF5865F2),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFF2D305E),
      onPrimaryContainer: Color(0xFFE0E3FF),
      secondary: Color(0xFF4752C4),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFF262C4B),
      onSecondaryContainer: Color(0xFF8090DC),
      tertiary: Color(0xFF1ABC9C),
      onTertiary: Color(0xFF111111),
      tertiaryContainer: Color(0xFF274640),
      onTertiaryContainer: Color(0xFF85D4BE),
      error: Color(0xFFDA373C),
      onError: Colors.white,
      errorContainer: Color(0xFF522A2A),
      onErrorContainer: Color(0xFFFE837C),
      surface: Color(0xFF121214),
      onSurface: Colors.white,
      surfaceContainerLowest: Color(0xFF0E0E10),
      surfaceContainerLow: Color(0xFF1A1A1E),
      surfaceContainer: Color(0xFF222327),
      surfaceContainerHigh: Color(0xFF28292E),
      surfaceContainerHighest: Color(0xFF2E2F35),
      onSurfaceVariant: Color(0xFFB5B6BC),
      outline: Color(0xFF4E5058),
      outlineVariant: Color(0xFF2A2B30),
    ),
    tokens: const CodePulseColors(
      obsidianCanvas: Color(0xFF121214),
      obsidianPanel: Color(0xFF1A1A1E),
      obsidianElevated: Color(0xFF222327),
      userBubble: Color(0xFF2E2F35),
      thinkingBg: Color(0xFF18181B),
      codeBg: Color(0xFF0F0F11),
      codeText: Color(0xFFF3F3F4),
      borderSubtle: Color(0xFF2E2F35),
      fillSubtle: Color(0xFF2A2B30),
      violetAccent: Color(0xFF94A8FF),
      emeraldSuccess: Color(0xFF23A55A),
      cyanTelemetry: Color(0xFF00A8FC),
      amberWarning: Color(0xFFF0B232),
      diffAddedBg: Color(0xFF1A2C20),
      diffAddedFg: Color(0xFF98CDA6),
      diffRemovedBg: Color(0xFF3B1D1D),
      diffRemovedFg: Color(0xFFFCA29C),
      syntaxKeyword: Color(0xFF94A8FF),
      syntaxString: Color(0xFF57F287),
      syntaxComment: Color(0xFF80848E),
      codeFontFamily: 'JetBrainsMono',
    ),
  );

  static final _amberNight = AntiGemThemePreset(
    id: 'amber_night',
    name: 'Amber Night',
    description: 'Warm dark charcoal palette with glowing amber accent',
    isDark: true,
    colorScheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFFD97706),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFF4F378B),
      onPrimaryContainer: Color(0xFFEADDFF),
      secondary: Color(0xFFB45309),
      onSecondary: Color(0xFF332D41),
      secondaryContainer: Color(0xFF4A4458),
      onSecondaryContainer: Color(0xFFE8DEF8),
      tertiary: Color(0xFFEFB8C8),
      onTertiary: Color(0xFF492532),
      tertiaryContainer: Color(0xFF633B48),
      onTertiaryContainer: Color(0xFFFFD8E4),
      error: Color(0xFFF2B8B5),
      onError: Color(0xFF601410),
      errorContainer: Color(0xFF8C1D18),
      onErrorContainer: Color(0xFFF9DEDC),
      surface: Color(0xFF181816),
      onSurface: Color(0xFFF5F5F4),
      surfaceContainerLowest: Color(0xFF0F0D13),
      surfaceContainerLow: Color(0xFF1D1B20),
      surfaceContainer: Color(0xFF211F26),
      surfaceContainerHigh: Color(0xFF2B2930),
      surfaceContainerHighest: Color(0xFF36343B),
      onSurfaceVariant: Color(0xFFCAC4D0),
      outline: Color(0xFF938F99),
      outlineVariant: Color(0xFF49454F),
    ),
    tokens: const CodePulseColors(
      obsidianCanvas: Color(0xFF181816),
      obsidianPanel: Color(0xFF1D1B20),
      obsidianElevated: Color(0xFF232320),
      userBubble: Color(0xFF32312D),
      thinkingBg: Color(0xFF282724),
      codeBg: Color(0xFF1E1E1C),
      codeText: Color(0xFFF5F5F4),
      borderSubtle: Color(0xFF34332F),
      fillSubtle: Color(0xFF2C2C2A),
      violetAccent: Color(0xFF8B5CF6),
      emeraldSuccess: Color(0xFF16A34A),
      cyanTelemetry: Color(0xFF3B82F6),
      amberWarning: Color(0xFFD97706),
      diffAddedBg: Color(0xFF1B4728),
      diffAddedFg: Color(0xFFB9F6CA),
      diffRemovedBg: Color(0xFF4B1E1E),
      diffRemovedFg: Color(0xFFFFCDD2),
      syntaxKeyword: Color(0xFFC678DD),
      syntaxString: Color(0xFF98C379),
      syntaxComment: Color(0xFF7F848E),
      codeFontFamily: 'JetBrainsMono',
    ),
  );

  static final _obsidian = AntiGemThemePreset(
    id: 'obsidian',
    name: 'Obsidian',
    description: 'Deep OLED black with soft periwinkle glow',
    isDark: true,
    colorScheme: const ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFF8B9CFF),
      onPrimary: Color(0xFF111111),
      primaryContainer: Color(0xFF2E344F),
      onPrimaryContainer: Color(0xFFB2C0FF),
      secondary: Color(0xFF6E7FF3),
      onSecondary: Color(0xFF111111),
      secondaryContainer: Color(0xFF272D4D),
      onSecondaryContainer: Color(0xFF9DADFA),
      tertiary: Color(0xFFC4A1FF),
      onTertiary: Color(0xFF111111),
      tertiaryContainer: Color(0xFF3C354F),
      onTertiaryContainer: Color(0xFFD8C2FF),
      error: Color(0xFFF87171),
      onError: Color(0xFF111111),
      errorContainer: Color(0xFF46282B),
      onErrorContainer: Color(0xFFFF9E9B),
      surface: Color(0xFF0D0E12),
      onSurface: Color(0xFFECEDF0),
      surfaceContainerLowest: Color(0xFF050507),
      surfaceContainerLow: Color(0xFF111317),
      surfaceContainer: Color(0xFF16181D),
      surfaceContainerHigh: Color(0xFF202227),
      surfaceContainerHighest: Color(0xFF27292F),
      onSurfaceVariant: Color(0xFF9297A3),
      outline: Color(0xFF6D717B),
      outlineVariant: Color(0xFF2E2F33),
    ),
    tokens: const CodePulseColors(
      obsidianCanvas: Color(0xFF0D0E12),
      obsidianPanel: Color(0xFF111317),
      obsidianElevated: Color(0xFF16181D),
      userBubble: Color(0xFF1F2229),
      thinkingBg: Color(0xFF17191E),
      codeBg: Color(0xFF111318),
      codeText: Color(0xFFE6E6E6),
      borderSubtle: Color(0xFF2F3136),
      fillSubtle: Color(0xFF222429),
      violetAccent: Color(0xFFC4A1FF),
      emeraldSuccess: Color(0xFF4ADE80),
      cyanTelemetry: Color(0xFF60A5FA),
      amberWarning: Color(0xFFF5B454),
      diffAddedBg: Color(0xFF21392E),
      diffAddedFg: Color(0xFFA5E4B4),
      diffRemovedBg: Color(0xFF3D272B),
      diffRemovedFg: Color(0xFFF5AFAB),
      syntaxKeyword: Color(0xFFC4A1FF),
      syntaxString: Color(0xFF9FE2B0),
      syntaxComment: Color(0xFF5E6573),
      codeFontFamily: 'JetBrainsMono',
    ),
  );

  static final _porcelain = AntiGemThemePreset(
    id: 'porcelain',
    name: 'Porcelain',
    description: 'Clean porcelain light theme with amber accent',
    isDark: false,
    colorScheme: const ColorScheme(
      brightness: Brightness.light,
      primary: Color(0xFFD97706),
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFFEF3C7),
      onPrimaryContainer: Color(0xFF451A03),
      secondary: Color(0xFFB45309),
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFFDE68A),
      onSecondaryContainer: Color(0xFF451A03),
      tertiary: Color(0xFF7D5260),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFFFD8E4),
      onTertiaryContainer: Color(0xFF31111D),
      error: Color(0xFFDC2626),
      onError: Colors.white,
      errorContainer: Color(0xFFFEE2E2),
      onErrorContainer: Color(0xFF7F1D1D),
      surface: Color(0xFFF9F9FB),
      onSurface: Color(0xFF1C1917),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFF5F5F7),
      surfaceContainer: Color(0xFFFFFFFF),
      surfaceContainerHigh: Color(0xFFECEEF2),
      surfaceContainerHighest: Color(0xFFE2E5EB),
      onSurfaceVariant: Color(0xFF57534E),
      outline: Color(0xFF79747E),
      outlineVariant: Color(0xFFE5E7EB),
    ),
    tokens: const CodePulseColors(
      obsidianCanvas: Color(0xFFF9F9FB),
      obsidianPanel: Color(0xFFF3F4F6),
      obsidianElevated: Colors.white,
      userBubble: Color(0xFFE8EAED),
      thinkingBg: Color(0xFFF1F3F5),
      codeBg: Color(0xFF1E1E1C),
      codeText: Color(0xFFF5F5F4),
      borderSubtle: Color(0xFFE5E7EB),
      fillSubtle: Color(0xFFF3F4F6),
      violetAccent: Color(0xFF8B5CF6),
      emeraldSuccess: Color(0xFF16A34A),
      cyanTelemetry: Color(0xFF2563EB),
      amberWarning: Color(0xFFD97706),
      diffAddedBg: Color(0xFFDCFCE7),
      diffAddedFg: Color(0xFF166534),
      diffRemovedBg: Color(0xFFFEE2E2),
      diffRemovedFg: Color(0xFF991B1B),
      syntaxKeyword: Color(0xFFC678DD),
      syntaxString: Color(0xFF98C379),
      syntaxComment: Color(0xFF7F848E),
      codeFontFamily: 'JetBrainsMono',
    ),
  );
}

extension CodePulseThemeX on BuildContext {
  CodePulseColors get pulseColors =>
      Theme.of(this).extension<CodePulseColors>()!;
}
