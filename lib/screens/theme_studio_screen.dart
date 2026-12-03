import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_theme.dart';
import '../providers/app_providers.dart';

class ThemeStudioScreen extends ConsumerStatefulWidget {
  const ThemeStudioScreen({super.key});

  @override
  ConsumerState<ThemeStudioScreen> createState() => _ThemeStudioScreenState();
}

class _ThemeStudioScreenState extends ConsumerState<ThemeStudioScreen> {
  Future<void> _openCreator({AntiGemThemePreset? cloneFrom}) async {
    final base = cloneFrom ?? AppTheme.presets.first;
    final nameCtrl = TextEditingController(
      text: cloneFrom == null ? 'My Custom Theme' : '${base.name} Remix',
    );
    var isDark = base.isDark;
    var primary = base.colorScheme.primary;
    var secondary = base.colorScheme.secondary;
    var surface = base.colorScheme.surface;
    var codeBg = base.tokens.codeBg;
    var keyword = base.tokens.syntaxKeyword;
    var stringColor = base.tokens.syntaxString;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final surfaceChoices = isDark
              ? AppTheme.surfaceDarkSwatches
              : AppTheme.surfaceLightSwatches;
          final onSurface = isDark
              ? Colors.white.withValues(alpha: 0.92)
              : Colors.black87;
          final panel = isDark
              ? Color.lerp(surface, Colors.white, 0.05)!
              : Color.lerp(surface, Colors.black, 0.04)!;
          final elevated = isDark
              ? Color.lerp(surface, Colors.white, 0.09)!
              : Colors.white;

          final previewPreset = AppTheme.createCustomPreset(
            id: 'preview_tmp',
            name: nameCtrl.text,
            description: 'Custom user theme',
            isDark: isDark,
            primary: primary,
            secondary: secondary,
            surface: surface,
            onSurface: onSurface,
            panel: panel,
            elevated: elevated,
            codeBg: codeBg,
            codeText: Colors.white.withValues(alpha: 0.92),
            syntaxKeyword: keyword,
            syntaxString: stringColor,
            syntaxComment: base.tokens.syntaxComment,
          );

          return Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              MediaQuery.viewInsetsOf(ctx).bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Create Custom Theme',
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Theme Name'),
                    onChanged: (_) => setSheetState(() {}),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Dark')),
                      ButtonSegment(value: false, label: Text('Light')),
                    ],
                    selected: {isDark},
                    onSelectionChanged: (s) {
                      setSheetState(() {
                        isDark = s.first;
                        surface = isDark
                            ? AppTheme.surfaceDarkSwatches.first
                            : AppTheme.surfaceLightSwatches.first;
                        codeBg = isDark
                            ? surface
                            : AppTheme.surfaceDarkSwatches.first;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Primary Accent',
                    style: Theme.of(ctx).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in AppTheme.accentSwatches)
                        GestureDetector(
                          onTap: () => setSheetState(() {
                            primary = c;
                            secondary = c;
                          }),
                          child: CircleAvatar(
                            radius: 16,
                            backgroundColor: c,
                            child: primary.toARGB32() == c.toARGB32()
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 16,
                                    color: previewPreset.colorScheme.onPrimary,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Canvas Surface',
                    style: Theme.of(ctx).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in surfaceChoices)
                        GestureDetector(
                          onTap: () => setSheetState(() {
                            surface = c;
                            if (isDark) codeBg = c;
                          }),
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: surface.toARGB32() == c.toARGB32()
                                    ? primary
                                    : Theme.of(ctx).colorScheme.outlineVariant,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Syntax Keyword',
                    style: Theme.of(ctx).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in AppTheme.accentSwatches)
                        GestureDetector(
                          onTap: () => setSheetState(() => keyword = c),
                          child: CircleAvatar(
                            radius: 14,
                            backgroundColor: c,
                            child: keyword.toARGB32() == c.toARGB32()
                                ? const Icon(Icons.check, size: 14)
                                : null,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Live Contrast-Checked Preview Card
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: previewPreset.colorScheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: previewPreset.colorScheme.outlineVariant,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 8,
                              backgroundColor:
                                  previewPreset.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              nameCtrl.text.trim().isEmpty
                                  ? 'Custom Theme'
                                  : nameCtrl.text.trim(),
                              style: Theme.of(ctx).textTheme.titleSmall
                                  ?.copyWith(color: onSurface),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: previewPreset.tokens.codeBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: RichText(
                            text: TextSpan(
                              style: previewPreset.tokens.monoStyle(
                                ctx,
                                color: previewPreset.tokens.codeText,
                              ),
                              children: [
                                TextSpan(
                                  text: 'const ',
                                  style: TextStyle(
                                    color: previewPreset.tokens.syntaxKeyword,
                                  ),
                                ),
                                const TextSpan(text: 'theme = '),
                                TextSpan(
                                  text: '"WCAG contrast checked"',
                                  style: TextStyle(
                                    color: previewPreset.tokens.syntaxString,
                                  ),
                                ),
                                const TextSpan(text: ';'),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final cleanName = nameCtrl.text.trim().isEmpty
                              ? 'Custom Theme'
                              : nameCtrl.text.trim();
                          final slug = cleanName.toLowerCase().replaceAll(
                            RegExp(r'[^a-z0-9]+'),
                            '_',
                          );
                          final id =
                              'custom_${slug}_${DateTime.now().millisecondsSinceEpoch % 10000}';
                          final created = AppTheme.createCustomPreset(
                            id: id,
                            name: cleanName,
                            description: 'Custom created in Theme Studio',
                            isDark: isDark,
                            primary: primary,
                            secondary: secondary,
                            surface: surface,
                            onSurface: onSurface,
                            panel: panel,
                            elevated: elevated,
                            codeBg: codeBg,
                            codeText: Colors.white.withValues(alpha: 0.92),
                            syntaxKeyword: keyword,
                            syntaxString: stringColor,
                            syntaxComment: base.tokens.syntaxComment,
                          );
                          await ref
                              .read(appSettingsProvider.notifier)
                              .saveCustomTheme(created);
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        child: const Text('Save & Apply'),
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
    nameCtrl.dispose();
  }

  Future<void> _importThemeJsonDialog() async {
    final jsonCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Theme JSON'),
        content: TextField(
          controller: jsonCtrl,
          minLines: 5,
          maxLines: 10,
          decoration: const InputDecoration(
            hintText: 'Paste exported CodePulse or AntiGem theme JSON…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                final decoded = Map<String, Object?>.from(
                  jsonDecode(jsonCtrl.text) as Map,
                );
                final theme = AntiGemThemePreset.fromJson(decoded);
                await ref
                    .read(appSettingsProvider.notifier)
                    .saveCustomTheme(theme);
                if (ctx.mounted) Navigator.of(ctx).pop();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Imported theme "${theme.name}"')),
                  );
                }
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text('Invalid theme JSON: $e')),
                  );
                }
              }
            },
            child: const Text('Import'),
          ),
        ],
      ),
    );
    jsonCtrl.dispose();
  }

  void _exportTheme(AntiGemThemePreset preset) {
    final raw = const JsonEncoder.withIndent('  ').convert(preset.toJson());
    Clipboard.setData(ClipboardData(text: raw));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied "${preset.name}" JSON to clipboard')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final customThemes = ref.watch(
      appSettingsProvider.select((s) => s.customThemes),
    );
    final darkId = ref.watch(appSettingsProvider.select((s) => s.darkThemeId));
    final lightId = ref.watch(
      appSettingsProvider.select((s) => s.lightThemeId),
    );
    final all = AppTheme.allThemes(customThemes);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Theme Studio'),
        actions: [
          IconButton(
            tooltip: 'Import Theme JSON',
            onPressed: _importThemeJsonDialog,
            icon: const Icon(Icons.file_download_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreator(),
        icon: const Icon(Icons.color_lens_outlined),
        label: const Text('New Theme'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
        itemCount: all.length,
        itemBuilder: (context, index) {
          final theme = all[index];
          final active = theme.isDark
              ? darkId == theme.id
              : lightId == theme.id;
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.surface,
                child: Icon(
                  theme.isDark ? Icons.dark_mode : Icons.light_mode,
                  color: theme.colorScheme.primary,
                  size: 18,
                ),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(theme.name, style: textTheme.titleSmall),
                  ),
                  if (active)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('Active'),
                    ),
                ],
              ),
              subtitle: Text(
                '${theme.isBuiltIn ? 'Built-in' : 'Custom'} · ${theme.description}',
              ),
              onTap: () async {
                final notifier = ref.read(appSettingsProvider.notifier);
                await notifier.setThemePreset(theme.id, isDark: theme.isDark);
                await notifier.setThemeMode(
                  theme.isDark ? ThemeMode.dark : ThemeMode.light,
                );
              },
              trailing: PopupMenuButton<String>(
                onSelected: (action) async {
                  if (action == 'clone') {
                    await _openCreator(cloneFrom: theme);
                  } else if (action == 'export') {
                    _exportTheme(theme);
                  } else if (action == 'delete') {
                    await ref
                        .read(appSettingsProvider.notifier)
                        .deleteCustomTheme(theme.id);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'clone',
                    child: Text('Clone & Customize'),
                  ),
                  const PopupMenuItem(
                    value: 'export',
                    child: Text('Export JSON'),
                  ),
                  if (!theme.isBuiltIn)
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        'Delete',
                        style: TextStyle(color: scheme.error),
                      ),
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
