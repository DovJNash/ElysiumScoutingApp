import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/screens/auth_screen.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/program_theme.dart';
import 'package:frc_scouting_app/services/update_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/app_version_card.dart';
import 'package:frc_scouting_app/widgets/leader_operations_page.dart';
import 'package:frc_scouting_app/widgets/password_codes_page.dart';
import 'package:frc_scouting_app/widgets/question_view.dart';
import 'package:frc_scouting_app/widgets/top_bar_buttons.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// V3.2: the top bar, the login page, access codes and recovery codes.
Map<String, Object? Function(Map<String, dynamic>)> answers = {};
final List<(String, Map<String, dynamic>)> asked = [];

Future<http.Response> server(http.Request request) async {
  final fn = request.url.pathSegments.last;
  if (!request.url.path.contains('/rpc/')) {
    return http.Response('[]', 200, request: request);
  }
  final sent = request.body.isEmpty ? null : jsonDecode(request.body);
  final body = Map<String, dynamic>.from(sent as Map? ?? const {});
  asked.add((fn, body));
  return http.Response(jsonEncode((answers[fn] ?? (_) => [])(body)), 200,
      headers: {'content-type': 'application/json'}, request: request);
}

Map<String, dynamic> account(String role, {String program = 'frc'}) => {
      'program': program,
      'user_id': 'u1',
      'user_name': 'Noa',
      'user_role': role,
      'team_number': program == 'ftc' ? 9662 : 1937,
      'team_name': 'Demo',
    };

void main() {
  final auth = AuthService.instance;

  setUpAll(() async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    BlobStore.debugInstance = MemoryBlobStore();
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
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await auth.logout();
    auth.googleMessage.value = null;
    auth.takeFailedGoogleSignUp();
    asked.clear();
    answers = {};
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  /// The app's own way to pick theme and direction (lib/main.dart).
  Widget app(Widget home, {bool dark = false}) => ListenableBuilder(
        listenable: Listenable.merge(
            [LocaleService.instance, auth, ProgramTheme.instance]),
        builder: (context, _) {
          final ftc = ProgramTheme.instance.isFtc;
          return MaterialApp(
            themeAnimationDuration: Duration.zero,
            theme: dark
                ? (ftc ? Elysium.ftcDarkTheme() : Elysium.darkTheme())
                : (ftc ? Elysium.ftcTheme() : Elysium.theme()),
            builder: (context, child) => Directionality(
              textDirection: LocaleService.instance.isHebrew
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: child!,
            ),
            home: home,
          );
        },
      );

  Future<void> signIn(WidgetTester tester, String role,
      {String program = 'frc'}) async {
    answers['app_login_any'] = (_) => [account(role, program: program)];
    await tester.runAsync(() => auth.login(name: 'Noa', password: 'pretend'));
  }

  Future<void> size(WidgetTester tester, double w, double h) async {
    await tester.binding.setSurfaceSize(Size(w, h));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  group('the top bar', () {
    testWidgets('the button names the other language', (tester) async {
      await tester.pumpWidget(app(Scaffold(
          appBar: TopBar(title: const Text('x'), actions: const [
        LocaleSwitchButton(),
      ]))));
      await tester.pumpAndSettle();
      expect(find.text('עבר'), findsOneWidget);
      await tester.tap(find.byType(LocaleSwitchButton));
      await tester.pumpAndSettle();
      expect(LocaleService.instance.isHebrew, isTrue);
      expect(find.text('ENG'), findsOneWidget);
      expect(find.text('עבר'), findsNothing);
    });

    testWidgets('has the same order in both languages; the page has not',
        (tester) async {
      await size(tester, 400, 700);
      Future<List<double>> places(String language) async {
        await LocaleService.instance.setLocale(Locale(language));
        await tester.pumpWidget(app(Scaffold(
          appBar: TopBar(
            leading: const Icon(Icons.home_rounded),
            title: const Text('title'),
            actions: const [TopBarButtons(), Icon(Icons.person_rounded)],
          ),
          body: const Row(children: [Text('first'), Text('second')]),
        )));
        await tester.pumpAndSettle();
        return [
          for (final what in [
            find.byIcon(Icons.home_rounded),
            find.text('title'),
            find.byIcon(Icons.language_rounded),
            find.byIcon(Icons.person_rounded),
            find.text('first'),
            find.text('second'),
          ])
            tester.getCenter(what).dx,
        ];
      }

      for (final language in ['en', 'he']) {
        final [home, title, globe, person, first, second] =
            await places(language);
        expect(home < title && title < globe && globe < person, isTrue,
            reason: language);
        expect(first < second, language == 'en');
      }
    });

    test('every page uses it', () {
      final plain = RegExp(r'(?<![A-Za-z])AppBar\(');
      final left = [
        for (final file in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')))
          if (!file.path.endsWith('elysium_theme.dart') &&
              plain.hasMatch(file.readAsStringSync()))
            file.path,
      ];
      expect(left, isEmpty, reason: 'use TopBar instead of AppBar');
    });
  });

  // ------------------------------------------------------------- the login

  Future<void> openLogin(WidgetTester tester, {bool dark = false}) async {
    await size(tester, 420, 1100);
    await tester.pumpWidget(app(const AuthScreen(), dark: dark));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Color header(WidgetTester tester) {
    final box = tester.widget<Container>(find
        .ancestor(of: find.byTooltip('Back'), matching: find.byType(Container))
        .first);
    return box.color ?? (box.decoration! as BoxDecoration).color!;
  }

  Color primary(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(AuthScreen))).colorScheme.primary;

  for (final dark in [false, true]) {
    testWidgets('looks the same after choosing FRC or FTC (dark: $dark)',
        (tester) async {
      await openLogin(tester, dark: dark);
      final blue = primary(tester);
      for (final program in ['FRC', 'FTC']) {
        await tap(tester, 'Create account');
        await tap(tester, program);
        expect(header(tester), Elysium.primary, reason: program);
        expect(primary(tester), blue, reason: program);
        expect(find.byType(FtcLogo), findsNothing);
        await tap(tester, 'Enter team manually');
        await tester.enterText(find.byType(TextField).at(0), '9662');
        await tester.enterText(find.byType(TextField).at(1), 'Demo');
        await tap(tester, 'Continue with this team');
        await tap(tester, 'Leader');
        expect(header(tester), Elysium.primary, reason: program);
        expect(primary(tester), blue, reason: program);
        // Back to the start, and to the login.
        for (var i = 0; i < 4; i++) {
          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
        }
        await tap(tester, 'Log In');
        expect(header(tester), Elysium.primary, reason: program);
        expect(primary(tester), blue, reason: program);
        expect(find.byType(FtcLogo), findsNothing);
        await tester.tap(find.byTooltip('Back'));
        await tester.pumpAndSettle();
      }
    });
  }

  testWidgets('signed in to FTC, the app has the FTC theme as before',
      (tester) async {
    const page = Scaffold(body: Text('page'));
    ColorScheme colors() =>
        Theme.of(tester.element(find.text('page'))).colorScheme;
    await tester.pumpWidget(app(page));
    expect(colors().primary, Elysium.primary);

    await signIn(tester, 'Leader', program: 'ftc');
    await tester.pumpAndSettle();
    expect(colors().primary, Elysium.ftcOrange);
    expect(
        Theme.of(tester.element(find.text('page'))).appBarTheme.backgroundColor,
        Elysium.ftcDarkBg);

    // The app starts again.
    await tester.runAsync(auth.restoreSession);
    await tester.pumpAndSettle();
    expect(auth.currentUser?.isFtc, isTrue);
    expect(colors().primary, Elysium.ftcOrange);

    // Out: the login page has no program. In again: FTC.
    await tester.runAsync(auth.logout);
    await tester.pumpAndSettle();
    expect(colors().primary, Elysium.primary);
    await signIn(tester, 'Leader', program: 'ftc');
    await tester.pumpAndSettle();
    expect(colors().primary, Elysium.ftcOrange);
    await tester.pumpWidget(app(page, dark: true));
    await tester.pumpAndSettle();
    expect(colors().primary, Elysium.ftcDarkPrimary);
  });

  group('Sign up with Google', () {
    for (final (program, team) in [('FRC', '1690'), ('FTC', '9662')]) {
      testWidgets('$program: on the first step, and Google opens at the end',
          (tester) async {
        Future<String?> pending() async =>
            (await SharedPreferences.getInstance())
                .getString('elysium_google_pending');
        await openLogin(tester);
        await tap(tester, 'Create account');
        await tap(tester, 'Sign up with Google');
        // Nothing opens yet: the program, team and role come first.
        expect(await pending(), isNull);
        await tap(tester, program);
        await tap(tester, 'Enter team manually');
        await tester.enterText(find.byType(TextField).at(0), team);
        await tester.enterText(find.byType(TextField).at(1), 'Demo');
        await tap(tester, 'Continue with this team');
        await tap(tester, 'Strategy');

        // Only the code and the name.
        expect(find.byType(TextField), findsNWidgets(2));
        expect(find.text('Password'), findsNothing);
        expect(find.text('Complete Sign Up'), findsNothing);
        await tap(tester, 'Sign up with Google');
        expect(find.text('Name cannot be empty.'), findsOneWidget);
        await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Noa');
        await tap(tester, 'Sign up with Google');
        expect(find.textContaining('Enter the access code'), findsOneWidget);
        expect(await pending(), isNull);
        await tester.enterText(
            find.widgetWithText(TextField, 'Strategy access code'), 'קוד');
        await tap(tester, 'Sign up with Google');
        final form = jsonDecode((await pending())!) as Map;
        expect(form, containsPair('action', 'signup'));
        expect(form, containsPair('program', program.toLowerCase()));
        expect(form, containsPair('role', 'Strategy'));
        expect(form, containsPair('teamNumber', int.parse(team)));
        expect(form, containsPair('name', 'Noa'));
        expect(form, containsPair('code', 'קוד'));
      });
    }

    testWidgets('one can go back to a password', (tester) async {
      await openLogin(tester);
      await tap(tester, 'Create account');
      await tap(tester, 'Sign up with Google');
      await tap(tester, 'Use a password instead');
      expect(find.text('Sign up with Google'), findsOneWidget);
      await tap(tester, 'FTC');
      await tap(tester, 'Enter team manually');
      await tester.enterText(find.byType(TextField).at(0), '9662');
      await tester.enterText(find.byType(TextField).at(1), 'Demo');
      await tap(tester, 'Continue with this team');
      await tap(tester, 'Scouter');
      expect(find.byType(TextField), findsNWidgets(3));
      expect(find.text('Complete Sign Up'), findsOneWidget);
      expect(find.textContaining('Google'), findsNothing);
    });

    testWidgets('not on Windows', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await openLogin(tester);
        await tap(tester, 'Create account');
        expect(find.textContaining('Google'), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('codes', () {
    for (final (program, fn) in [
      ('frc', 'leader_update_team_role_codes'),
      ('ftc', 'ftc_leader_update_team_role_codes'),
    ]) {
      testWidgets('access codes need no password ($program)', (tester) async {
        await size(tester, 900, 1400);
        await signIn(tester, 'Leader', program: program);
        await tester.pumpWidget(app(const LeaderOperationsPage()));
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.text('Current password'), findsNothing);
        await tester.enterText(
            find.widgetWithText(TextField, 'New Scouter code'), 'קוד-1');
        await tester.tap(find.text('Update access codes'));
        await tester.pump(const Duration(milliseconds: 200));
        final sent = asked.lastWhere((a) => a.$1 == fn).$2;
        expect(sent, containsPair('p_requester_id', 'u1'));
        expect(sent, containsPair('p_password', 'pretend'));
        expect(sent, containsPair('p_scouter_code', 'קוד-1'));
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 30));
      });
    }

    testWidgets('an FTC Leader creates a recovery code for the own team',
        (tester) async {
      await signIn(tester, 'Leader', program: 'ftc');
      answers['ftc_leader_team_members'] = (_) => [
            {'user_id': 'u2', 'user_name': 'Tal', 'user_role': 'Scouter'},
          ];
      answers['ftc_leader_password_code'] = (_) => '12345678';
      await tester.pumpWidget(app(const PasswordCodesPage()));
      await tester.pumpAndSettle();
      await tap(tester, 'Tal');
      await tap(tester, 'Create a code');
      expect(find.text('1234 5678'), findsOneWidget);
    });

    test('the texts say Password Recovery Code, and create', () {
      final old = RegExp(
          r"password code\b|(make|makes|made|makes the) (a|the) (password )?code",
          caseSensitive: false);
      for (final path in [
        'lib/services/locale_service.dart',
        'lib/services/password_code_service.dart',
        'lib/widgets/admin_tools_page.dart',
        'lib/widgets/forgot_password_page.dart',
        'lib/widgets/password_codes_page.dart',
        'lib/widgets/leader_operations_page.dart',
      ]) {
        expect(old.allMatches(File(path).readAsStringSync()).map((m) => m[0]),
            isEmpty,
            reason: path);
      }
    });

    test('the new texts have Hebrew', () async {
      await LocaleService.instance.setLocale(const Locale('he'));
      for (final text in [
        'Password Recovery Code',
        'Password Recovery Code for',
        'Create a Password Recovery Code',
        'Create a code',
        'Use a password instead',
        'Choose your program, team and role. Google opens at the end.',
        'Only an admin can create a code for a Leader.',
        'Tap a name to create a Password Recovery Code.',
        'Tap a name to create a Password Recovery Code. An admin creates the code for a Leader.',
        'Ask your Leader for a Password Recovery Code. A Leader gets one from an admin. It works once, for one hour.',
      ]) {
        expect(LocaleService.instance.text(text), isNot(text), reason: text);
      }
    });
  });

  testWidgets('up to date is a plain check mark', (tester) async {
    final updates = UpdateService.instance;
    final before = updates.state;
    updates.state = UpdateState.upToDate;
    addTearDown(() => updates.state = before);
    await tester.pumpWidget(app(const Scaffold(body: AppVersionCard())));
    await tester.pump();
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
  });

  group('under the mouse', () {
    // What Flutter used before: 4% black in light mode, 4% white in dark.
    for (final (name, theme, old) in [
      ('FRC', Elysium.theme(), Colors.black.fade(0.04)),
      ('FRC dark', Elysium.darkTheme(), Colors.white.fade(0.04)),
      ('FTC', Elysium.ftcTheme(), Colors.black.fade(0.04)),
      ('FTC dark', Elysium.ftcDarkTheme(), Colors.white.fade(0.04)),
    ]) {
      test('$name: lighter than it was, in its own color', () {
        final colors = theme.colorScheme;
        expect(theme.hoverColor.withAlpha(255), colors.primary.withAlpha(255));
        for (final under in [colors.surface, colors.surfaceContainerHighest]) {
          double light(Color over) =>
              Color.alphaBlend(over, under).computeLuminance();
          expect(light(theme.hoverColor), greaterThan(light(old)));
        }
      });
    }

    testWidgets('fields and answers use it', (tester) async {
      await tester.pumpWidget(app(Scaffold(
        body: Column(children: [
          AnswerBlock(label: 'Yes', on: false, onTap: () {}),
          const TextField(),
        ]),
      )));
      final colors = Elysium.theme();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.text('Yes')));
      await tester.pumpAndSettle();
      expect(
        Material.of(tester.element(find.text('Yes'))),
        paints..rrect(color: colors.hoverColor),
      );
      await mouse.moveTo(tester.getCenter(find.byType(TextField)));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
            of: find.byType(InputDecorator),
            matching: find.byType(CustomPaint)),
        paints
          ..rrect(
              color: Color.alphaBlend(
                  colors.hoverColor, colors.colorScheme.surface)),
      );
    });
  });
}
