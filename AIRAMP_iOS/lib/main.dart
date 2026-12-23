import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'firebase_options.dart';
import 'src/core/database/supabase_service.dart';
import 'src/routing/app_router.dart';
import 'src/core/theme/app_theme.dart';
import 'src/core/theme/theme_provider.dart';
import 'src/core/database/firestore_service.dart';
import 'src/core/services/app_update_service.dart';
import 'src/core/services/session_draft_service.dart';
import 'src/core/services/aira_voice_service.dart';
import 'src/features/auth/application/auth_provider.dart';
import 'src/features/notifications/application/device_notification_service.dart';
import 'src/core/components/aira/global_aira_floating_overlay.dart';
import 'src/core/components/aira/aira_splash_loading_view.dart';
import 'src/core/utils/web_plugin_helper.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ensureWebPluginsInitialized();

  // Initialize Supabase Infrastructure (PostgreSQL & Realtime - Unlimited Quota)
  try {
    await Supabase.initialize(
      url: SupabaseService.supabaseUrl,
      publishableKey: SupabaseService.supabasePublishableKey,
    );
    debugPrint('[Supabase] Initialized successfully: ${SupabaseService.supabaseUrl}');
  } catch (e) {
    debugPrint('[Supabase] Initialization note: $e');
  }

  // Initialize Firebase Cloud Infrastructure
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    debugPrint('[Firebase] Initialized successfully for platform');

    // Ensure authenticated session for Cloud Firestore security rules
    try {
      if (FirebaseAuth.instance.currentUser == null) {
        await FirebaseAuth.instance.signInAnonymously();
        debugPrint('[FirebaseAuth] Anonymous cloud session active: ${FirebaseAuth.instance.currentUser?.uid}');
      }
    } catch (authErr) {
      debugPrint('[FirebaseAuth] Anonymous cloud session note: $authErr');
    }
  } catch (e) {
    debugPrint('[Firebase] Initialization note: $e');
  }

  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('FLUTTER_ERROR_START');
    debugPrint('EXCEPTION: ${details.exceptionAsString()}');
    debugPrint('LIBRARY: ${details.library}');
    debugPrint('CONTEXT: ${details.context}');
    debugPrint('STACK: ${details.stack}');
    debugPrint('FLUTTER_ERROR_END');
  };
  runApp(
    const ProviderScope(
      child: AirampApp(),
    ),
  );
}

class AirampApp extends ConsumerStatefulWidget {
  const AirampApp({super.key});

  @override
  ConsumerState<AirampApp> createState() => _AirampAppState();
}

class _AirampAppState extends ConsumerState<AirampApp> {
  bool _bootstrapped = false;

  @override
  void initState() {
    super.initState();
    // Restore session and theme preference from SQLite on app start
    Future.microtask(() => _bootstrap());
  }

  Future<void> _bootstrap() async {
    try {
      await Future.wait([
        ref.read(authProvider.notifier).bootstrap(),
        ref.read(themeProvider.notifier).loadSavedTheme(),
        SessionDraftService.instance.init(),
        // Splash animation, pop sound, and grace delay are strictly for native mobile app launch
        if (!kIsWeb)
          Future.delayed(const Duration(milliseconds: 2000)),
      ]);
      AiraVoiceService.instance.init();
      DeviceNotificationService.instance.init();
    } catch (e) {
      debugPrint('Error during app bootstrap: $e');
    }
    if (mounted) {
      setState(() => _bootstrapped = true);
      // Pre-warm primary branding assets to eliminate image decode stutters
      try {
        precacheImage(const AssetImage('assets/images/aira_mascot_logo.png'), context);
        precacheImage(const AssetImage('assets/images/aira_logo.png'), context);
        precacheImage(const AssetImage('assets/images/aira_logo_white.png'), context);
        precacheImage(const AssetImage('assets/images/aira_logo_dark.png'), context);
        precacheImage(const AssetImage('assets/images/aira_avatar_idle.png'), context);
        precacheImage(const AssetImage('assets/images/aira_avatar_speaking.png'), context);
      } catch (_) {}
    }
    // Lightweight connectivity probe without downloading all cloud collections
    try {
      FirestoreService().probeConnectivity();
    } catch (_) {}

    // Non-blocking update check against Firebase Hosting (using rootNavigatorKey
    // so showDialog always has a Navigator ancestor!)
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) {
        AppUpdateService().checkForUpdate().then((info) {
          final navCtx = rootNavigatorKey.currentContext;
          if (info.hasUpdate && navCtx != null && navCtx.mounted) {
            AppUpdateService().showUpdateDialog(navCtx, info);
          }
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final themeState = ref.watch(themeProvider);
    AppTheme.setDark(themeState.isDark);

    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'AIRAMP',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeState.isDark ? ThemeMode.dark : ThemeMode.light,
      themeAnimationDuration: Duration.zero,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        if (!_bootstrapped) {
          return kIsWeb
              ? Scaffold(
                  backgroundColor: themeState.isDark ? AppTheme.darkBackground : AppTheme.lightBackground,
                  body: Center(
                    child: CircularProgressIndicator(
                      color: themeState.isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary,
                    ),
                  ),
                )
              : AiraSplashLoadingView(isDark: themeState.isDark);
        }

        final clampedChild = child != null
            ? MediaQuery.withClampedTextScaling(
                minScaleFactor: 0.85,
                maxScaleFactor: 1.15,
                child: child,
              )
            : const SizedBox.shrink();

        return Stack(
          children: [
            clampedChild,
            const GlobalAiraFloatingOverlay(),
          ],
        );
      },
    );
  }
}
