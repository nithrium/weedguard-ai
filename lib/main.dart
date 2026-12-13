import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/theme/app_theme.dart';
import 'core/routing/app_router.dart';
import 'core/providers/app_providers.dart';
import 'core/l10n/app_localizations.dart';
import 'core/constants/app_constants.dart';
import 'core/services/notification_service.dart';

Future<void> main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Global Flutter UI error handler — prevents silent or abrupt crashes
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      debugPrint('[FlutterError] ${details.exceptionAsString()}');
    };

    // Global platform/async error handler — keeps app alive on unhandled async errors
    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      debugPrint('[PlatformError] $error');
      return true;
    };

    // Friendly fallback widget instead of Red Screen of Death if a widget build fails
    ErrorWidget.builder = (FlutterErrorDetails details) {
      return Material(
        color: const Color(0xFFF6FBF7),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: const [
                Icon(Icons.eco_rounded, color: Color(0xFF2E7D32), size: 36),
                SizedBox(height: 8),
                Text(
                  'Something went wrong displaying this section.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1B4332),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    };

    const supabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: AppConstants.supabaseUrl);
    const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: AppConstants.supabaseAnonKey);

    try {
      await Supabase.initialize(
        url: supabaseUrl,
        anonKey: supabaseAnonKey,
      );
    } catch (e) {
      debugPrint('[Startup] Supabase.initialize error: $e');
    }

    try {
      await NotificationService.initialize();
    } catch (e) {
      debugPrint('[Startup] NotificationService.initialize error: $e');
    }

    runApp(const ProviderScope(child: WeedGuardApp()));
  }, (Object error, StackTrace stack) {
    debugPrint('[UncaughtZoneError] $error');
  });
}

class WeedGuardApp extends ConsumerWidget {
  const WeedGuardApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(themeModeProvider);
    final locale = ref.watch(localeProvider);

    return MaterialApp.router(
      title: 'WeedGuard AI',
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    );
  }
}
