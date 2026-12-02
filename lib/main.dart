import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'providers/app_providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: CodePulseApp()));
}

class CodePulseApp extends ConsumerStatefulWidget {
  const CodePulseApp({super.key});

  @override
  ConsumerState<CodePulseApp> createState() => _CodePulseAppState();
}

class _CodePulseAppState extends ConsumerState<CodePulseApp> {
  bool _unlocked = true;
  bool _checkedBio = false;

  @override
  Widget build(BuildContext context) {
    final bioRequired =
        ref.watch(appSettingsProvider.select((s) => s.biometricLock));
    final themeMode =
        ref.watch(appSettingsProvider.select((s) => s.themeMode));
    final darkThemeId =
        ref.watch(appSettingsProvider.select((s) => s.darkThemeId));
    final lightThemeId =
        ref.watch(appSettingsProvider.select((s) => s.lightThemeId));

    if (bioRequired && !_checkedBio) {
      _checkedBio = true;
      Future.microtask(_authenticate);
    }

    final lightPreset = AppTheme.byId(lightThemeId, fallbackDark: false);
    final darkPreset = AppTheme.byId(darkThemeId, fallbackDark: true);

    return MaterialApp.router(
      title: 'CodePulse Studio',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.buildTheme(lightPreset),
      darkTheme: AppTheme.buildTheme(darkPreset),
      themeMode: themeMode,
      routerConfig: appRouter,
      builder: (context, child) {
        if (!_unlocked) {
          return Scaffold(
            body: Center(
              child: FilledButton.icon(
                onPressed: _authenticate,
                icon: const Icon(Icons.fingerprint_rounded),
                label: const Text('Unlock CodePulse Studio'),
              ),
            ),
          );
        }
        return child ?? const SizedBox.shrink();
      },
    );
  }

  Future<void> _authenticate() async {
    try {
      final auth = LocalAuthentication();
      final ok = await auth.authenticate(
        localizedReason: 'Unlock CodePulse Studio workspace',
      );
      if (mounted) {
        setState(() => _unlocked = ok);
      }
    } catch (_) {
      if (mounted) setState(() => _unlocked = true);
    }
  }
}
