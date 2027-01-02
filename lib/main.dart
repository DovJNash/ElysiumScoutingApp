import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/supabase_config.dart';
import 'models/user_model.dart';
import 'screens/auth_screen.dart';
import 'screens/ftc_home_screen.dart';
import 'screens/leader_home_screen.dart';
import 'screens/scouter_home_screen.dart';
import 'screens/strategy_home_screen.dart';
import 'services/english_only.dart';
import 'services/auth_service.dart';
import 'services/current_event.dart';
import 'services/data_repository.dart';
import 'services/form_drafts.dart';
import 'services/form_library.dart';
import 'services/last_season.dart';
import 'services/local_db_service.dart';
import 'services/network_gate.dart';
import 'services/notification_service.dart';
import 'services/sync_service.dart';
import 'services/locale_service.dart';
import 'services/app_settings_service.dart';
import 'services/pit_alert_demo.dart';
import 'services/pit_alert_service.dart';
import 'services/pit_scouting_service.dart';
import 'services/program_theme.dart';
import 'theme/elysium_theme.dart';

import 'widgets/above_system_bar.dart';
import 'widgets/english_name_page.dart';
import 'widgets/shared_scouting_page.dart';
import 'widgets/localized_text.dart';
import 'widgets/pit_alert_overlay.dart';
import 'widgets/quick_sign_in_offer.dart';

Future<void> main() => startApp();

/// The test app with pretend data (lib/demo/main.dart) gives a [client] of its
/// own, and signs its pretend person in with [signIn].
Future<void> startApp({
  http.Client? client,
  Future<void> Function()? signIn,
}) async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    // Every server request goes through OfflineAwareClient: without a
    // connection it fails at once, so nothing waits for the internet.
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
      httpClient: OfflineAwareClient(client),
    );
    await LocalDbService.instance.initialize();
  } catch (e) {
    // Never show a blank screen: tell the user what went wrong.
    runApp(_StartupError(error: e));
    return;
  }

  // V1.4.7: each step reads what is saved on this device; one that fails
  // (or is slow) never stops the app from opening.
  Future<void> step(Future<void> Function() run) async {
    try {
      await run().timeout(const Duration(seconds: 8));
    } catch (e) {
      if (kDebugMode) debugPrint('Startup step failed: $e');
    }
  }

  await step(LocaleService.instance.initialize);
  await step(AppSettingsService.instance.initialize);
  await step(AuthService.instance.restoreSession);
  if (signIn != null) await step(signIn);
  await step(AuthService.instance.startGoogleListener);
  // V2.3: the form files, and forms that were started and not sent.
  await step(FormLibrary.instance.initialize);
  await step(FormDrafts.instance.initialize);
  await step(DataRepository.instance.start);
  await step(SyncService.instance.initialize);
  await step(PitScoutingService.instance.initialize);
  await step(CurrentEvent.instance.initialize);

  // V1.5: Strategy members and Leaders get "Send to Pit Scouting" alerts.
  void followAlerts() =>
      PitAlertService.instance.follow(AuthService.instance.currentUser);
  AuthService.instance.addListener(followAlerts);
  followAlerts();
  startPitAlertDemo(); // preview builds only (PIT_ALERT_DEMO)

  EnglishOnly.onRefused = _sayEnglishOnly;
  runApp(const FrcScoutingApp());

  // V3.1.2: after the first screen, so it never waits for them.
  unawaited(step(() => NotificationService.instance.start(
        navigator: _navigatorKey,
        checkWhileClosed: client == null,
      )));
  if (AuthService.instance.currentUser case final user? when !user.isFtc) {
    unawaited(step(() => forgetLastSeason(user.teamNumber)));
  }
}

final _navigatorKey = GlobalKey<NavigatorState>();
final _messengerKey = GlobalKey<ScaffoldMessengerState>();

/// Another letter was typed where only English is taken (V3.2).
void _sayEnglishOnly() => _messengerKey.currentState
  ?..hideCurrentSnackBar()
  ..showSnackBar(const SnackBar(
    duration: Duration(seconds: 2),
    content: Text('English only'),
  ));

class FrcScoutingApp extends StatelessWidget {
  const FrcScoutingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        LocaleService.instance,
        AppSettingsService.instance,
        AuthService.instance,
        ProgramTheme.instance,
      ]),
      builder: (context, _) {
        final locale = LocaleService.instance.locale;
        // FTC accounts (and FTC sign-up) get Elysium × BTJ (V2.0).
        final ftc = ProgramTheme.instance.isFtc;
        return MaterialApp(
          navigatorKey: _navigatorKey,
          scaffoldMessengerKey: _messengerKey,
          title: 'Elysium 1937 Scouting App',
          locale: locale,
          supportedLocales: const [Locale('en'), Locale('he')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          // Rubik is bundled with the app (Hebrew + Latin): no font is
          // downloaded, so text looks the same offline (V1.4.7).
          theme: ftc ? Elysium.ftcTheme() : Elysium.theme(),
          darkTheme: ftc ? Elysium.ftcDarkTheme() : Elysium.darkTheme(),
          themeMode: AppSettingsService.instance.themeMode,
          themeAnimationDuration: Duration.zero,
          builder: (context, child) => Directionality(
            textDirection: locale.languageCode == 'he'
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: AboveSystemBar(
                child: PitAlertOverlay(
                  navigatorKey: _navigatorKey,
                  messengerKey: _messengerKey,
                  child: child ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
          debugShowCheckedModeBanner: false,
          home: ListenableBuilder(
            listenable: Listenable.merge([
              AuthService.instance,
              LocaleService.instance,
            ]),
            builder: (context, _) {
              final user = AuthService.instance.currentUser;
              if (user == null) return AuthScreen();
              final Widget home = user.isFtc
                  ? const FtcHomeScreen()
                  : switch (user.role) {
                      UserRole.strategy => const StrategyHomeScreen(),
                      UserRole.leader => const LeaderHomeScreen(),
                      _ => const ScouterShell(),
                    };
              // A brand-new account is offered Google / fingerprint sign-in.
              // A Hebrew name is asked for an English one (V3.2).
              return QuickSignInOffer(
                key: ValueKey(user.id),
                child: EnglishNamePrompt(
                  child: SharingQuestion(child: home),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _StartupError extends StatelessWidget {
  final Object error;
  const _StartupError({required this.error});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: Elysium.theme(),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ElysiumFullLogo(height: 120),
                  const SizedBox(height: 20),
                  const Text(
                    'The app could not start',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  // Technical details only in development builds.
                  if (kDebugMode)
                    Text(
                      '$error',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Elysium.muted),
                    ),
                  const SizedBox(height: 10),
                  const Text(
                    'Close the app and open it again.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Elysium.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
