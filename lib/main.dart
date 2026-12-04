import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'providers/app_providers.dart';
import 'services/linux_env_service.dart';
import 'widgets/app_update_dialog.dart';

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
  bool _checkedUpdate = false;
  bool _launchedBootstrapGate = false;
  bool _launchedOnboarding = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(seconds: 2), _checkForUpdatesOnLaunch);
  }

  Future<void> _checkForUpdatesOnLaunch() async {
    if (_checkedUpdate || !mounted) return;
    _checkedUpdate = true;

    final settings = ref.read(appSettingsProvider);
    if (!settings.autoCheckUpdates) return;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final intervalMs = settings.updateCheckIntervalHours * 3600 * 1000;
    if (settings.lastUpdateCheckMs > 0 &&
        (nowMs - settings.lastUpdateCheckMs) < intervalMs) {
      return;
    }

    try {
      final info = await ref
          .read(appUpdateServiceProvider)
          .checkForUpdates(betaEnabled: settings.betaUpdates);
      await ref.read(appSettingsProvider.notifier).markUpdateCheckedNow();
      final navCtx = rootNavigatorKey.currentContext;
      if (info != null && navCtx != null && navCtx.mounted) {
        await AppUpdateDialog.show(navCtx, info);
      }
    } catch (_) {
      // Silent background check failure on launch.
    }
  }

  @override
  Widget build(BuildContext context) {
    final bioRequired = ref.watch(
      appSettingsProvider.select((s) => s.biometricLock),
    );
    final themeMode = ref.watch(appSettingsProvider.select((s) => s.themeMode));
    final darkThemeId = ref.watch(
      appSettingsProvider.select((s) => s.darkThemeId),
    );
    final lightThemeId = ref.watch(
      appSettingsProvider.select((s) => s.lightThemeId),
    );
    final customThemes = ref.watch(
      appSettingsProvider.select((s) => s.customThemes),
    );
    final settingsLoaded = ref.watch(
      appSettingsProvider.select((s) => s.settingsLoaded),
    );
    final onboardingCompleted = ref.watch(
      appSettingsProvider.select((s) => s.onboardingCompleted),
    );
    final bootstrapGateDeferred = ref.watch(
      appSettingsProvider.select((s) => s.bootstrapGateDeferred),
    );
    final envGate = ref.watch(
      linuxEnvProvider.select(
        (e) => (
          loaded: e.initialLoaded,
          installed: e.status.installed,
          active: e.status.phase.isActive,
        ),
      ),
    );

    final showGate = StartupGatePolicy.shouldShowBootstrapGate(
      settingsLoaded: settingsLoaded,
      envLoaded: envGate.loaded,
      envInstalled: envGate.installed,
      envInstallActive: envGate.active,
      bootstrapGateDeferred: bootstrapGateDeferred,
    );

    if (showGate && !_launchedBootstrapGate) {
      _launchedBootstrapGate = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          appRouter.go(AppRoutes.bootstrapGate);
        }
      });
    } else if (settingsLoaded &&
        envGate.loaded &&
        !showGate &&
        !onboardingCompleted &&
        !_launchedOnboarding) {
      _launchedOnboarding = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          appRouter.go(AppRoutes.onboarding);
        }
      });
    }

    if (bioRequired && !_checkedBio) {
      _checkedBio = true;
      Future.microtask(_authenticate);
    }

    final lightPreset = AppTheme.byId(
      lightThemeId,
      fallbackDark: false,
      customPresets: customThemes,
    );
    final darkPreset = AppTheme.byId(
      darkThemeId,
      fallbackDark: true,
      customPresets: customThemes,
    );

    return MaterialApp.router(
      title: 'CodePulse',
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
                label: const Text('Unlock CodePulse'),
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
        localizedReason: 'Unlock CodePulse workspace',
      );
      if (mounted) {
        setState(() => _unlocked = ok);
      }
    } catch (_) {
      if (mounted) setState(() => _unlocked = true);
    }
  }
}
