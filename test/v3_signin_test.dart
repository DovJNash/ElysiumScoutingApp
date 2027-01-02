import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/auth_screen.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/logo_plate.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const pendingKey = 'elysium_google_pending';
const googleUser = '00000000-0000-4000-8000-000000000001';

/// What the pretend server answers, and what it was asked.
Map<String, http.Response Function(Map<String, dynamic>)> answers = {};
List<(String, Map<String, dynamic>)> asked = [];

http.Response ok(Object? body) => http.Response(jsonEncode(body), 200,
    headers: {'content-type': 'application/json'});
http.Response refuse(String message, {String code = 'P0001'}) =>
    http.Response(jsonEncode({'code': code, 'message': message}), 400,
        headers: {'content-type': 'application/json'});

Future<http.Response> server(http.Request request) async {
  final fn = request.url.pathSegments.last;
  if (fn == 'token') return ok(googleSession());
  if (!request.url.path.contains('/rpc/')) return ok({});
  // "null" when the function has no arguments.
  final sent = request.body.isEmpty ? null : jsonDecode(request.body);
  final body = Map<String, dynamic>.from(sent as Map? ?? const {});
  asked.add((fn, body));
  final r = (answers[fn] ?? (_) => ok([]))(body);
  return http.Response(r.body, r.statusCode,
      headers: r.headers, request: request);
}

Map<String, dynamic> row(String role, int team) => {
      'user_id': 'new-1',
      'user_name': 'Noa',
      'user_role': role,
      'team_number': team,
      'team_name': 'Team',
      'session_token': 'pretend-token',
    };

const frcForm = GoogleSignUp(
  program: Program.frc,
  role: UserRole.strategy,
  name: ' Noa ',
  teamNumber: 1937,
  teamName: 'Elysium',
);
const ftcForm = GoogleSignUp(
  program: Program.ftc,
  role: UserRole.leader,
  name: 'Noa',
  teamNumber: 9662,
  teamName: 'Apollo',
);

/// The sign-in of a pretend Google account.
Map<String, dynamic> googleSession() {
  String part(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final until =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000;
  return {
    'access_token': '${part({'alg': 'HS256'})}'
        '.${part({'sub': googleUser, 'exp': until})}.${part({})}',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': until,
    'refresh_token': 'pretend-refresh',
    'user': {
      'id': googleUser,
      'aud': 'authenticated',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-12-01T00:00:00Z',
    },
  };
}

/// Google comes back to the app with a sign-in: the same event as after the
/// real redirect.
Future<void> backFromGoogle() async {
  await Supabase.instance.client.auth
      .signInWithPassword(email: 'pretend@example.com', password: 'pretend');
  // The listener works on its own; wait until it is done.
  final done = DateTime.now().add(const Duration(seconds: 5));
  while (AuthService.instance.googleMessage.value == null &&
      !AuthService.instance.isAuthenticated &&
      DateTime.now().isBefore(done)) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  await Future<void>.delayed(const Duration(milliseconds: 30));
}

Future<String?> pending() async =>
    (await SharedPreferences.getInstance()).getString(pendingKey);

void main() {
  final auth = AuthService.instance;

  setUpAll(() async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    // Opening Google: always works, and nothing opens.
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (_) async => true,
    );
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://127.0.0.1:1',
      publishableKey: 'pretend',
      httpClient: MockClient(server),
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
    await auth.startGoogleListener();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    answers = {};
    await auth.logout();
    auth.googleMessage.value = null;
    auth.takeFailedGoogleSignUp();
    asked = [];
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  group('sign-up with Google', () {
    test('sends what was filled in, and signs in with the answer', () async {
      answers['app_google_signup'] = (_) => ok([row('Strategy', 1937)]);
      await auth.signUpWithGoogle(frcForm, ' test-code ');
      final saved = jsonDecode((await pending())!) as Map;
      expect(saved['action'], 'signup');
      expect(saved['name'], ' Noa ');

      await backFromGoogle();
      expect(asked.single.$1, 'app_google_signup');
      // No id of a Google account: the server takes it from the sign-in.
      expect(asked.single.$2, {
        'p_name': 'Noa',
        'p_role': 'Strategy',
        'p_team_number': 1937,
        'p_team_name': 'Elysium',
        'p_code': 'test-code',
      });
      expect(auth.currentUser?.role, 'Strategy');
      expect(auth.currentUser?.isFtc, isFalse);
      expect(auth.isGoogleAccount, isTrue);
      expect(await auth.currentPassword(), 'pretend-token');
      expect(await pending(), isNull);
      expect(auth.takeFailedGoogleSignUp(), isNull);
    });

    test('FTC has its own function and stays FTC', () async {
      answers['ftc_google_signup'] = (_) => ok([row('Leader', 9662)]);
      await auth.signUpWithGoogle(ftcForm, 'test-code');
      await backFromGoogle();
      expect(asked.single.$1, 'ftc_google_signup');
      expect(auth.currentUser?.isFtc, isTrue);
      expect(auth.currentUser?.role, 'Leader');
    });

    test('needs a name and a code before it opens Google', () async {
      const noName = GoogleSignUp(
        program: Program.frc,
        role: UserRole.scouter,
        name: ' ',
        teamNumber: 1937,
        teamName: 'Elysium',
      );
      await expectLater(
        auth.signUpWithGoogle(noName, 'test-code'),
        throwsA(predicate((e) => '$e'.contains('Name cannot be empty.'))),
      );
      await expectLater(
        auth.signUpWithGoogle(frcForm, ' '),
        throwsA(predicate((e) => '$e'.contains('Enter the access code'))),
      );
      expect(await pending(), isNull);
    });

    for (final (said, shown) in [
      (
        'Invalid team-specific role access code',
        'The access code is not the right one for this team and role.',
      ),
      (
        'This name is already taken. Choose another name, or log in.',
        'This name is already taken. Choose another name, or log in.',
      ),
      (
        'This Google account is already linked to an account. '
            'Log in with Google instead',
        'This Google account is already linked to an account. '
            'Log in with Google instead',
      ),
    ]) {
      test('refused: $said', () async {
        answers['app_google_signup'] = (_) => refuse(said);
        await auth.signUpWithGoogle(frcForm, 'test-code');
        await backFromGoogle();
        expect(auth.googleMessage.value, shown);
        expect(auth.isAuthenticated, isFalse);
        expect(Supabase.instance.client.auth.currentSession, isNull);
        expect(await pending(), isNull);
        // The code is nowhere on the device any more.
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getKeys().any((k) => '${prefs.get(k)}'.contains('test-code')),
          isFalse,
        );
        final form = auth.takeFailedGoogleSignUp()!;
        expect((form.name, form.role, form.teamNumber),
            (' Noa ', 'Strategy', 1937));
        await LocaleService.instance.setLocale(const Locale('he'));
        expect(LocaleService.instance.text(shown), isNot(shown));
      });
    }

    test('a sign-up that was left at Google is dropped', () async {
      String saved(Duration ago) => jsonEncode({
            ...frcForm.toMap(),
            'action': 'signup',
            'code': 'test-code',
            'at': DateTime.now().subtract(ago).toIso8601String(),
          });
      SharedPreferences.setMockInitialValues(
          {pendingKey: saved(const Duration(minutes: 2))});
      await auth.startGoogleListener();
      expect(await pending(), isNotNull);
      SharedPreferences.setMockInitialValues(
          {pendingKey: saved(const Duration(hours: 1))});
      await auth.startGoogleListener();
      expect(await pending(), isNull);

      // Too late, also when the app was open all the time.
      SharedPreferences.setMockInitialValues(
          {pendingKey: saved(const Duration(hours: 1))});
      await backFromGoogle();
      expect(asked, isEmpty);
      expect(auth.googleMessage.value, contains('was not finished'));
    });

    test('logging in another way forgets it', () async {
      answers['app_login_any'] = (_) => ok([
            {...row('Scouter', 1937), 'program': 'frc'},
          ]);
      await auth.signUpWithGoogle(frcForm, 'test-code');
      await auth.login(name: 'Noa', password: 'local-test');
      expect(await pending(), isNull);
    });
  });

  test('logging in with Google without an account says what to do', () async {
    await auth.loginWithGoogle();
    await backFromGoogle();
    expect([for (final (fn, _) in asked) fn],
        ['app_google_login', 'ftc_google_login']);
    final message = auth.googleMessage.value!;
    expect(message, contains('Create an account first'));
    expect(message, contains('with Google too'));
    await LocaleService.instance.setLocale(const Locale('he'));
    expect(LocaleService.instance.text(message), isNot(message));
  });

  // ------------------------------------------------------------- the screens

  Future<void> open(WidgetTester tester, {ThemeData? theme}) async {
    await tester.binding.setSurfaceSize(const Size(420, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester
        .pumpWidget(MaterialApp(theme: theme, home: const AuthScreen()));
    await tester.pumpAndSettle();
  }

  Future<void> toRoles(WidgetTester tester, String program, String team,
      {bool google = false}) async {
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    if (google) {
      await tester.tap(find.text('Sign up with Google'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Elysium × BTJ'), findsNothing);
    await tester.tap(find.text(program));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enter team manually'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), team);
    await tester.enterText(find.byType(TextField).at(1), 'Demo');
    await tester.tap(find.text('Continue with this team'));
    await tester.pumpAndSettle();
    expect(find.text('What is your role?'), findsOneWidget);
    expect(find.text('Elysium × BTJ'), findsNothing);
    expect(find.text('What is shared'), findsNothing);
  }

  for (final (program, team) in [('FRC', '1690'), ('FTC', '9662')]) {
    testWidgets('$program: every role, and Google opens on the last step',
        (tester) async {
      await open(tester);
      await toRoles(tester, program, team, google: true);
      for (final role in ['Scouter', 'Strategy', 'Leader']) {
        expect(find.text(role), findsOneWidget);
      }
      await tester.tap(find.text('Strategy'));
      await tester.pumpAndSettle();
      expect(find.text('Complete Sign Up'), findsNothing);
      await tester.tap(find.text('Sign up with Google'));
      await tester.pumpAndSettle();
      expect(find.text('Name cannot be empty.'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Noa');
      await tester.tap(find.text('Sign up with Google'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter the access code'), findsOneWidget);
      expect(find.text('What is shared'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Windows has no Google button', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await open(tester);
      await toRoles(tester, 'FTC', '9662');
      await tester.tap(find.text('Strategy'));
      await tester.pumpAndSettle();
      expect(find.text('Complete Sign Up'), findsOneWidget);
      expect(find.textContaining('Google'), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('a refused sign-up opens its form again, without the code',
      (tester) async {
    await tester.runAsync(() async {
      answers['ftc_google_signup'] =
          (_) => refuse('Invalid team-specific role access code');
      await auth.signUpWithGoogle(ftcForm, 'test-code');
      await backFromGoogle();
    });
    await open(tester);
    expect(find.text('Create Leader Account'), findsOneWidget);
    expect(find.text('9662 · Apollo'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Noa'), findsOneWidget);
    expect(find.textContaining('test-code'), findsNothing);
    expect(
        find.text(
            'The access code is not the right one for this team and role.'),
        findsOneWidget);
    // Gone after going on to another step.
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(auth.googleMessage.value, isNull);
  });

  testWidgets('Hebrew on a narrow phone in dark mode', (tester) async {
    await tester.runAsync(() async {
      answers['ftc_google_signup'] =
          (_) => refuse('Invalid team-specific role access code');
      await auth.signUpWithGoogle(ftcForm, 'test-code');
      await backFromGoogle();
      await LocaleService.instance.setLocale(const Locale('he'));
    });
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: AuthScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('הרשמה עם Google'), findsOneWidget);
    expect(
        find.text('קוד הגישה לא מתאים לקבוצה ולתפקיד שנבחרו.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the message is on the first screen too', (tester) async {
    await tester.runAsync(() async {
      await auth.loginWithGoogle();
      await backFromGoogle();
    });
    await open(tester);
    expect(find.text('Create account'), findsOneWidget);
    expect(find.textContaining('Create an account first'), findsOneWidget);
  });

  testWidgets('a team logo is on white, also in dark mode', (tester) async {
    await open(tester, theme: ThemeData.dark());
    await toRoles(tester, 'FRC', '1937');
    final plate = find.byType(LogoPlate);
    expect(plate, findsOneWidget);
    final box = tester.widget<DecoratedBox>(
      find.descendant(of: plate, matching: find.byType(DecoratedBox)).first,
    );
    final look = box.decoration as BoxDecoration;
    expect(look.color, Colors.white);
    expect(look.borderRadius, BorderRadius.circular(Elysium.radius));
  });
}
