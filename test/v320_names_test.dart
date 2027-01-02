import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/english_only.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/app_back.dart';
import 'package:frc_scouting_app/widgets/english_name_page.dart';
import 'package:frc_scouting_app/widgets/password_codes_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// V3.2: names in English letters. Hebrew names keep working until an admin
/// turns English names on.
Map<String, http.Response Function(Map<String, dynamic>)> answers = {};
final List<(String, Map<String, dynamic>)> asked = [];

http.Response ok(Object? body) => http.Response(jsonEncode(body), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});
http.Response refuse(String message, {String code = 'P0001'}) =>
    http.Response(jsonEncode({'code': code, 'message': message}), 400,
        headers: {'content-type': 'application/json; charset=utf-8'});

/// Like a server from before V3.2: it does not know the function.
http.Response unknown(String fn) =>
    http.Response(jsonEncode({'code': 'PGRST202', 'message': 'no $fn'}), 404,
        headers: {'content-type': 'application/json; charset=utf-8'});

Future<http.Response> server(http.Request request) async {
  final fn = request.url.pathSegments.last;
  if (!request.url.path.contains('/rpc/')) return ok({});
  final sent = request.body.isEmpty ? null : jsonDecode(request.body);
  final body = Map<String, dynamic>.from(sent as Map? ?? const {});
  asked.add((fn, body));
  final r = (answers[fn] ?? (_) => unknown(fn))(body);
  return http.Response.bytes(r.bodyBytes, r.statusCode,
      headers: r.headers, request: request);
}

Map<String, dynamic> account(String name,
        {String id = 'u1', String program = 'frc', String role = 'Leader'}) =>
    {
      'program': program,
      'user_id': id,
      'user_name': name,
      'user_role': role,
      'team_number': 1937,
      'team_name': 'Elysium',
    };

/// The accounts on the pretend server: name -> account and password.
Map<String, (Map<String, dynamic>, String)> people = {};

void serve() {
  answers['app_login_any'] = (a) {
    final found = people['${a['p_name']}'.toLowerCase()];
    return ok([if (found != null && found.$2 == a['p_password']) found.$1]);
  };
  for (final fn in ['account_name', 'ftc_account_name']) {
    answers[fn] = (a) {
      for (final (row, password) in people.values) {
        if (row['user_id'] == a['p_user_id'] && password == a['p_password']) {
          return ok(row['user_name']);
        }
      }
      return refuse('Invalid account credentials', code: '28000');
    };
  }
  for (final fn in ['profile_update', 'ftc_profile_update']) {
    answers[fn] = (a) {
      final old = people.entries
          .firstWhere((e) => e.value.$1['user_id'] == a['p_user_id']);
      final row = {...old.value.$1, 'user_name': a['p_new_name']};
      people.remove(old.key);
      people['${a['p_new_name']}'.toLowerCase()] = (row, old.value.$2);
      return ok([row]);
    };
  }
}

/// What an admin does on another device.
void renameOnServer(String from, String to) {
  final (row, password) = people.remove(from.toLowerCase())!;
  people[to.toLowerCase()] = ({...row, 'user_name': to}, password);
}

Future<Map<String, dynamic>> saved(String key) async => Map.from(
    jsonDecode((await SharedPreferences.getInstance()).getString(key) ?? '{}')
        as Map);
Future<Map<String, dynamic>> credentials() =>
    saved('elysium_offline_credentials');

void main() {
  final auth = AuthService.instance;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    BlobStore.debugInstance = MemoryBlobStore();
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
    auth.newName.value = null;
    await auth.startGoogleListener();
    asked.clear();
    answers = {};
    people = {'דנה': (account('דנה'), 'pretend')};
    serve();
    EnglishNamePrompt.debugReset();
    FormFocus.instance.debugReset();
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  test('isEnglish: ASCII letters, digits, signs and line breaks', () {
    for (final text in [
      '',
      'Dana 12',
      "O'Neil-Cohen (2) & co. ~!",
      'a\nb\r\n'
    ]) {
      expect(isEnglish(text), isTrue, reason: text);
    }
    for (final text in ['דנה', 'Dana ד', 'José', 'a\u200fb', 'a\tb', '“a”']) {
      expect(isEnglish(text), isFalse, reason: text);
    }
  });

  group('a new name', () {
    test('a Hebrew name still logs in', () async {
      await auth.login(name: 'דנה', password: 'pretend');
      expect(auth.currentUser?.name, 'דנה');
      expect(await auth.currentPassword(), 'pretend');
    });

    for (final program in ['frc', 'ftc']) {
      test('moves the saved sign-in ($program)', () async {
        people = {'דנה': (account('דנה', program: program), 'pretend')};
        await auth.login(name: 'דנה', password: 'pretend');
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('elysium_biometric_account', 'דנה');
        await auth.renameMe(' Dana ');
        expect(asked.last.$1,
            program == 'ftc' ? 'ftc_profile_update' : 'profile_update');
        expect(asked.last.$2, containsPair('p_new_password', 'pretend'));
        expect(auth.currentUser?.name, 'Dana');
        expect(auth.currentUser?.isFtc, program == 'ftc');
        expect(await auth.currentPassword(), 'pretend');
        expect(await credentials(), {'dana': 'pretend'});
        expect((await saved('elysium_offline_profiles')).keys, ['dana']);
        expect(await auth.biometricAccount(), 'dana');
        // After a restart too.
        await auth.restoreSession();
        expect(auth.currentUser?.name, 'Dana');
        expect((await auth.teamCredentials())?.password, 'pretend');
      });
    }

    test('stays a Google account', () async {
      await auth.login(name: 'דנה', password: 'pretend');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('elysium_google_accounts', ['דנה']);
      await auth.startGoogleListener();
      expect(auth.isGoogleAccount, isTrue);
      await auth.renameMe('Dana');
      expect(auth.isGoogleAccount, isTrue);
      expect(prefs.getStringList('elysium_google_accounts'), ['dana']);
    });

    test('has to be English, and a refusal changes nothing', () async {
      await auth.login(name: 'דנה', password: 'pretend');
      for (final name in ['דני', '  ']) {
        await expectLater(auth.renameMe(name), throwsA(anything));
      }
      expect(asked.any((a) => a.$1 == 'profile_update'), isFalse);
      answers['profile_update'] =
          (_) => refuse('This name is already taken. Choose another name.');
      await expectLater(auth.renameMe('Admin'), throwsA(anything));
      expect(auth.currentUser?.name, 'דנה');
      expect(await auth.currentPassword(), 'pretend');
    });

    test('the profile keeps a Hebrew name, but takes no new one', () async {
      await auth.login(name: 'דנה', password: 'pretend');
      await auth.updateProfile(currentPassword: 'pretend', name: 'דנה');
      expect(asked.last.$1, 'profile_update');
      await expectLater(
        auth.updateProfile(currentPassword: 'pretend', name: 'דני'),
        throwsA(predicate((e) => '$e'.contains('English letters'))),
      );
    });

    test('a new account needs an English name; its password does not',
        () async {
      answers['app_signup'] = (a) => ok([account('${a['p_name']}')]);
      Future<void> signUp(String name) => auth.signUp(
            name: name,
            password: 'סיסמה',
            role: 'Scouter',
            roleAccessCode: 'קוד',
            teamNumber: 1937,
            teamName: 'Elysium',
          );
      await expectLater(signUp('נועה'),
          throwsA(predicate((e) => '$e'.contains('English letters'))));
      expect(asked, isEmpty);
      await signUp('Noa');
      expect(asked.last.$2, containsPair('p_password', 'סיסמה'));
      expect(asked.last.$2, containsPair('p_code', 'קוד'));
    });
  });

  group('an admin changed the name', () {
    test('the open sign-in goes on, under the new name', () async {
      await auth.login(name: 'דנה', password: 'pretend');
      renameOnServer('דנה', 'Dana');
      // Before the app hears about it, everything still works.
      expect((await auth.teamCredentials())?.userId, 'u1');
      await auth.refreshName();
      expect(auth.currentUser?.name, 'Dana');
      expect(auth.newName.value, 'Dana');
      expect(await auth.currentPassword(), 'pretend');
      expect(await credentials(), {'dana': 'pretend'});
    });

    test('no internet or an older server changes nothing', () async {
      await auth.login(name: 'דנה', password: 'pretend');
      answers.remove('account_name');
      await auth.refreshName();
      expect(auth.currentUser?.name, 'דנה');
      expect(auth.newName.value, isNull);
      expect(await auth.currentPassword(), 'pretend');
    });

    test('the old name still opens the account on its own device', () async {
      await auth.login(name: 'דנה', password: 'pretend');
      await auth.logout();
      renameOnServer('דנה', 'Dana');
      await auth.login(name: 'דנה', password: 'pretend');
      expect(auth.currentUser?.name, 'Dana');
      expect(auth.newName.value, 'Dana');
      expect(await credentials(), {'dana': 'pretend'});
    });

    test('a wrong password is still wrong', () async {
      await auth.login(name: 'דנה', password: 'pretend');
      await auth.logout();
      renameOnServer('דנה', 'Dana');
      await expectLater(
        auth.login(name: 'דנה', password: 'other'),
        throwsA(predicate((e) => '$e'.contains('Invalid name or password'))),
      );
    });

    test('elsewhere the login says that names are English now', () async {
      people = {};
      answers['app_options'] = (_) => ok({'english_names': false});
      await expectLater(
        auth.login(name: 'דנה', password: 'pretend'),
        throwsA(predicate((e) => '$e'.contains('Invalid name or password'))),
      );
      answers['app_options'] = (_) => ok({'english_names': true});
      await expectLater(
        auth.login(name: 'דנה', password: 'pretend'),
        throwsA(predicate((e) => '$e'.contains('Ask an admin'))),
      );
    });

    test('a sign-in of somebody else under the old name stays', () async {
      await auth.login(name: 'דנה', password: 'pretend');
      renameOnServer('דנה', 'Dana');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('elysium_offline_credentials',
          jsonEncode({'דנה': 'pretend', 'noa': 'x'}));
      await auth.refreshName();
      expect(await credentials(), {'noa': 'x', 'dana': 'pretend'});
    });
  });

  // ------------------------------------------------------------- the pages

  Widget app(Widget home) => MaterialApp(theme: Elysium.theme(), home: home);

  Future<void> signIn(WidgetTester tester, String name) =>
      tester.runAsync(() => auth.login(name: name, password: 'pretend'));

  const home = EnglishNamePrompt(child: Scaffold(body: Text('home')));

  group('the page that asks for an English name', () {
    testWidgets('comes once per start, and can be closed', (tester) async {
      await signIn(tester, 'דנה');
      await tester.pumpWidget(app(home));
      await tester.pumpAndSettle();
      expect(find.byType(EnglishNamePage), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(auth.currentUser?.name, 'דנה');
      // The same run: not again.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(home));
      await tester.pumpAndSettle();
      expect(find.byType(EnglishNamePage), findsNothing);
      // The next start.
      EnglishNamePrompt.debugReset();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app(home));
      await tester.pumpAndSettle();
      expect(find.byType(EnglishNamePage), findsOneWidget);
    });

    testWidgets('an English name never sees it', (tester) async {
      people = {'dana': (account('Dana'), 'pretend')};
      await signIn(tester, 'Dana');
      await tester.pumpWidget(app(home));
      await tester.pumpAndSettle();
      expect(find.byType(EnglishNamePage), findsNothing);
    });

    testWidgets('waits until a form is closed', (tester) async {
      await signIn(tester, 'דנה');
      Widget page(bool form) => app(EnglishNamePrompt(
            child: Scaffold(
              body: form
                  ? const FormFocusMarker(child: Text('form'))
                  : const Text('home'),
            ),
          ));
      await tester.pumpWidget(page(true));
      await tester.pumpAndSettle();
      expect(find.byType(EnglishNamePage), findsNothing);
      await tester.pumpWidget(page(false));
      await tester.pumpAndSettle();
      expect(find.byType(EnglishNamePage), findsOneWidget);
    });

    testWidgets('saves the new name', (tester) async {
      await signIn(tester, 'דנה');
      await tester.pumpWidget(app(home));
      await tester.pumpAndSettle();
      // Hebrew can't be typed, and an empty name is not saved.
      await tester.enterText(find.byType(TextField), 'דני');
      expect(find.text('דני'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(EnglishNamePage), findsOneWidget);
      expect(auth.currentUser?.name, 'דנה');
      await tester.enterText(find.byType(TextField), 'Dana');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(EnglishNamePage), findsNothing);
      expect(auth.currentUser?.name, 'Dana');
    });

    testWidgets('says why a name was refused', (tester) async {
      await signIn(tester, 'דנה');
      answers['profile_update'] =
          (_) => refuse('This name is already taken. Choose another name.');
      await tester.pumpWidget(app(home));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Dana');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('This name is already taken. Choose another name.'),
          findsOneWidget);
      expect(find.byType(EnglishNamePage), findsOneWidget);
    });

    testWidgets('a name changed by an admin is shown', (tester) async {
      await signIn(tester, 'דנה');
      renameOnServer('דנה', 'Dana');
      await tester.pumpWidget(app(home));
      await tester.pumpAndSettle();
      expect(find.byType(EnglishNamePage), findsNothing);
      expect(find.text('Your name was changed'), findsOneWidget);
      expect(find.textContaining('Dana'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Your name was changed'), findsNothing);
      expect(auth.newName.value, isNull);
    });
  });

  group('Admin tools', () {
    late List<Map<String, dynamic>> all;
    late bool english;

    setUp(() {
      english = false;
      all = [
        account('Noa', id: 'admin'),
        account('דנה', id: 'u2', role: 'Scouter'),
        {...account('גיל', id: 'f1', program: 'ftc'), 'team_number': 9662},
        account('Tal', id: 'u3', role: 'Strategy'),
      ];
      people = {'noa': (account('Noa', id: 'admin'), 'pretend')};
      answers['admin_accounts'] = (_) => ok(all);
      answers['app_options'] = (_) => ok({'english_names': english});
      answers['admin_english_names'] = (a) {
        english = a['p_on'] as bool;
        return ok(english);
      };
      answers['admin_rename'] = (a) {
        all.firstWhere((x) =>
            x['user_id'] == a['p_member_id'] &&
            x['program'] == a['p_program'])['user_name'] = a['p_name'];
        return ok(a['p_name']);
      };
      answers['admin_password_code'] = (_) => ok('00000042');
    });

    testWidgets('lists the Hebrew names, renames, then allows the switch',
        (tester) async {
      await signIn(tester, 'Noa');
      await tester.pumpWidget(app(const AccountNamesPage()));
      await tester.pumpAndSettle();
      expect(find.text('דנה'), findsOneWidget);
      expect(find.text('גיל'), findsOneWidget);
      expect(find.text('Tal'), findsNothing);
      SwitchListTile onOff() => tester.widget(find.byType(SwitchListTile));
      expect(onOff().onChanged, isNull);

      for (final (old, name) in [('דנה', 'Dana'), ('גיל', 'Gil')]) {
        await tester.tap(find.text(old));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), name);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(find.text(old), findsNothing);
      }
      expect(asked.where((a) => a.$1 == 'admin_rename').last.$2, {
        'p_user_id': 'admin',
        'p_password': 'pretend',
        'p_program': 'ftc',
        'p_member_id': 'f1',
        'p_name': 'Gil',
      });
      expect(onOff().onChanged, isNotNull);
      expect(onOff().value, isFalse);
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(english, isTrue);
      expect(onOff().value, isTrue);
    });

    testWidgets('an admin renames the own account like the profile',
        (tester) async {
      people = {'נועה': (account('נועה', id: 'admin'), 'pretend')};
      all.first['user_name'] = 'נועה';
      await signIn(tester, 'נועה');
      await tester.pumpWidget(app(const AccountNamesPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('נועה'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Noa');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(asked.any((a) => a.$1 == 'admin_rename'), isFalse);
      expect(asked.any((a) => a.$1 == 'profile_update'), isTrue);
      expect(auth.currentUser?.name, 'Noa');
      expect(await auth.currentPassword(), 'pretend');
    });

    testWidgets('a recovery code for anybody, found by name or team',
        (tester) async {
      await signIn(tester, 'Noa');
      await tester.pumpWidget(app(const PasswordCodesPage(admin: true)));
      await tester.pumpAndSettle();
      // Not for the own account: this is for somebody who cannot log in.
      expect(find.text('Noa'), findsNothing);
      for (final name in ['דנה', 'גיל', 'Tal']) {
        expect(find.text(name), findsOneWidget);
      }
      await tester.enterText(find.byType(TextField), '9662');
      await tester.pumpAndSettle();
      expect(find.text('גיל'), findsOneWidget);
      expect(find.text('Tal'), findsNothing);
      await tester.enterText(find.byType(TextField), 'tA');
      await tester.pumpAndSettle();
      expect(find.text('גיל'), findsNothing);
      await tester.tap(find.text('Tal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create a code'));
      await tester.pumpAndSettle();
      expect(find.text('0000 0042'), findsOneWidget);
      expect(asked.last.$2, containsPair('p_member_id', 'u3'));
      expect(asked.last.$2, containsPair('p_program', 'frc'));
    });
  });

  test('the new texts have Hebrew', () async {
    await LocaleService.instance.setLocale(const Locale('he'));
    for (final text in [
      'Write the name in English letters.',
      'Names are in English letters now. Ask an admin for your new name.',
      'Your name in English',
      'The app writes names in English letters now. Your password stays the same. Next time, log in with the new name.',
      'Name in English letters',
      'Your new name is saved.',
      'Your name was changed',
      'From now on, log in with this name:',
      'Names in English',
      'Accounts with a Hebrew name',
      'These accounts still have a name that is not in English letters. Tap one to change it, and tell the person the new name.',
      'All names are in English letters.',
      'English names only',
      'New accounts need an English name, and nobody can log in with a Hebrew one.',
      'Change all the names above first.',
      'Search by name or team',
      'This account was not found.',
      'Some accounts still have a name that is not in English letters.',
    ]) {
      expect(LocaleService.instance.text(text), isNot(text), reason: text);
    }
  });
}
