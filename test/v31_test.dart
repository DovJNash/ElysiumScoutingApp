import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/auth_screen.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/local_db_prefs.dart';
import 'package:frc_scouting_app/services/local_db_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/password_code_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/filled_by.dart';
import 'package:frc_scouting_app/widgets/forgot_password_page.dart';
import 'package:frc_scouting_app/widgets/password_codes_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Storage like shared_preferences on Windows: when it can't write the file
/// it does not throw, it only answers false.
class FullDisk extends InMemorySharedPreferencesStore {
  FullDisk() : super.empty();
  bool full = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      full ? false : super.setValue(valueType, key, value);
}

Map<String, dynamic> form(String id, {String key = 'k1', int synced = 0}) =>
    {'ID': id, 'uniqueKey': key, 'isSynced': synced, 'scouterId': 'me'};

final List<(String, Map<String, dynamic>)> asked = [];
Map<String, Object? Function(Map<String, dynamic>)> answers = {};

Future<http.Response> server(http.Request request) async {
  final fn = request.url.pathSegments.last;
  final sent = request.body.isEmpty ? null : jsonDecode(request.body);
  final body = Map<String, dynamic>.from(sent as Map? ?? const {});
  asked.add((fn, body));
  return http.Response(jsonEncode((answers[fn] ?? (_) => [])(body)), 200,
      headers: {'content-type': 'application/json'}, request: request);
}

Map<String, dynamic> account(String role) => {
      'user_id': 'u1',
      'user_name': 'Noa',
      'user_role': role,
      'team_number': 1937,
      'team_name': 'Elysium',
    };

Widget app(Widget home) => MaterialApp(theme: Elysium.theme(), home: home);

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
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
    asked.clear();
    answers = {};
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  group('a form that Windows could not store', () {
    late FullDisk disk;
    late PrefsLocalDb db;

    setUp(() async {
      disk = FullDisk();
      SharedPreferences.resetStatic();
      SharedPreferencesStorePlatform.instance = disk;
      db = PrefsLocalDb();
      await db.initialize();
    });
    tearDown(SharedPreferences.resetStatic);

    test('is reported, and is not listed as saved', () async {
      disk.full = true;
      await expectLater(db.putRow(LocalTable.scouting, form('a')),
          throwsA(isA<FormNotSaved>()));
      expect(await db.getRows(LocalTable.scouting), isEmpty);
    });

    test('does not remove the earlier form it would replace', () async {
      await db.putRow(LocalTable.scouting, form('a'));
      disk.full = true;
      await expectLater(db.putRow(LocalTable.scouting, form('b')),
          throwsA(isA<FormNotSaved>()));
      final rows = await db.getRows(LocalTable.scouting);
      expect(rows.map((r) => r['ID']), ['a']);
    });

    test('can be sent again when there is room', () async {
      disk.full = true;
      await expectLater(db.putRow(LocalTable.superScouting, form('a')),
          throwsA(isA<FormNotSaved>()));
      disk.full = false;
      await db.putRow(LocalTable.superScouting, form('a'));
      final again = PrefsLocalDb();
      await again.initialize();
      expect(await again.getRows(LocalTable.superScouting), hasLength(1));
    });
  });

  group('a deleted account', () {
    test('is named in the language of the app', () async {
      expect(personName('Deleted account'), 'Deleted account');
      expect(personName('Noa'), 'Noa');
      await LocaleService.instance.setLocale(const Locale('he'));
      expect(filledByLine('Deleted account'), contains('חשבון שנמחק'));
      expect(personName('Noa'), 'Noa');
    });
  });

  group('a forgotten password', () {
    test('tells what is wrong with a code', () async {
      for (final (said, shown) in [
        ('ok', null),
        ('short', contains('at least 5 characters')),
        ('wrong', contains('Ask for a new code')),
      ]) {
        answers['password_code_use'] = (_) => said;
        expect(
          await PasswordCodeService.instance
              .useCode(name: ' Noa ', code: '1234 5678', newPassword: 'new-1'),
          shown,
        );
      }
      expect(asked.first.$2, {
        'p_name': 'Noa',
        'p_code': '1234 5678',
        'p_new_password': 'new-1',
      });
    });

    testWidgets('opens from the login form with the name filled in',
        (tester) async {
      await tester.pumpWidget(app(const AuthScreen()));
      await tester.tap(find.text('Log In'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Noa');
      await tester.ensureVisible(find.text('Forgot your password?'));
      await tester.tap(find.text('Forgot your password?'));
      await tester.pumpAndSettle();
      expect(find.byType(ForgotPasswordPage), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Noa'), findsOneWidget);
    });

    testWidgets('a wrong code is shown and nothing is signed in',
        (tester) async {
      answers['password_code_use'] = (_) => 'wrong';
      await tester.pumpWidget(app(const ForgotPasswordPage(name: 'Noa')));
      await tester.enterText(find.byType(TextField).at(1), '12345678');
      await tester.enterText(find.byType(TextField).at(2), 'new-pass');
      await tester.tap(find.text('Save and log in'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ask for a new code'), findsOneWidget);
      expect(asked.map((a) => a.$1), ['password_code_use']);
      expect(AuthService.instance.isAuthenticated, isFalse);
    });

    testWidgets('a Leader makes a code for a member, not for a Leader',
        (tester) async {
      answers['app_login_any'] = (_) => [account('Leader')];
      await tester.runAsync(
          () => AuthService.instance.login(name: 'Noa', password: 'pretend'));
      addTearDown(AuthService.instance.logout);
      answers['leader_team_members'] = (_) => [
            {'user_id': 'u1', 'user_name': 'Noa', 'user_role': 'Leader'},
            {'user_id': 'u2', 'user_name': 'Tal', 'user_role': 'Scouter'},
          ];
      answers['leader_password_code'] = (_) => '12345678';
      asked.clear();
      await tester.pumpWidget(app(const PasswordCodesPage()));
      await tester.pumpAndSettle();
      expect(find.text('Noa'), findsNothing);
      await tester.tap(find.text('Tal'));
      await tester.pumpAndSettle();
      // Nothing is made before the Leader says so.
      expect(asked.any((a) => a.$1 == 'leader_password_code'), isFalse);
      await tester.tap(find.text('Make a code'));
      await tester.pumpAndSettle();
      expect(find.text('1234 5678'), findsOneWidget);
      expect(
        asked.firstWhere((a) => a.$1 == 'leader_password_code').$2,
        containsPair('p_member_id', 'u2'),
      );
    });

    testWidgets('an admin sees the Leaders of FRC and FTC', (tester) async {
      answers['app_login_any'] = (_) => [account('Leader')];
      await tester.runAsync(
          () => AuthService.instance.login(name: 'Noa', password: 'pretend'));
      addTearDown(AuthService.instance.logout);
      answers['admin_leaders'] = (_) => [
            {
              'program': 'ftc',
              'user_id': 'f1',
              'user_name': 'Gil',
              'team_number': 9662
            },
          ];
      answers['admin_password_code'] = (_) => '00000042';
      await tester.pumpWidget(app(const PasswordCodesPage(admin: true)));
      await tester.pumpAndSettle();
      expect(find.textContaining('FTC'), findsOneWidget);
      await tester.tap(find.text('Gil'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Make a code'));
      await tester.pumpAndSettle();
      expect(find.text('0000 0042'), findsOneWidget);
      expect(asked.last.$2, containsPair('p_program', Program.ftc));
    });
  });

  group('texts', () {
    test('fuel is פיול everywhere', () {
      final text = File('lib/services/locale_service.dart').readAsStringSync();
      expect(text.contains('דלק'), isFalse);
      expect(text.contains("'Teleop fuel': 'פיול בטלאופ'"), isTrue);
    });

    test('every new text has Hebrew', () async {
      await LocaleService.instance.setLocale(const Locale('he'));
      for (final text in [
        FormNotSaved.message,
        'Forgot your password?',
        'Save and log in',
        'Somebody forgot their password',
        'Make a password code for a Leader',
        'Works once, for one hour. On the login screen: "Forgot your password?"',
        'The name or the code is not right, or the code is too old. Ask for a new code.',
        '3 of your forms could not be sent and will be lost. Delete the account anyway?',
        'This permanently deletes your account. The forms you submitted stay with your team, without your name. This cannot be undone.',
      ]) {
        expect(LocaleService.instance.text(text), isNot(text), reason: text);
      }
    });
  });

  test('Android has its own id and no debug key for releases', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    expect(gradle, contains('applicationId = "com.elysium1937.scouting"'));
    expect(gradle, isNot(contains('getByName("debug")')));
    expect(gradle, isNot(contains('com.example')));
  });
}
