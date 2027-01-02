import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/leader_home_screen.dart';
import 'package:frc_scouting_app/screens/strategy_home_screen.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/network_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/shared_scouting_page.dart';
import 'package:frc_scouting_app/widgets/what_is_shared_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3.2: everything about shared scouting is in its own section, and only
/// for a team that wants it.
const event = CompetitionInfo(id: '2027test', name: 'Event', teams: [
  TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
]);

const question = 'Does your team want shared scouting?';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ScheduleService.instance.watch(() => null);
  final network = NetworkService.instance;

  Future<void> signIn(String role, {String program = 'frc'}) async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(UserModel(
        id: 'me',
        name: 'Noa',
        role: role,
        teamNumber: 1937,
        program: program,
      ).toMap()),
      'elysium_offline_credentials': json.encode({'noa': 'only-in-tests'}),
    });
    await AuthService.instance.restoreSession();
  }

  setUp(() async {
    BlobStore.debugInstance = MemoryBlobStore();
    await signIn('Leader');
    await LocaleService.instance.setLocale(const Locale('en'));
    DataRepository.instance
      ..scouting = []
      ..superScouting = [];
    CurrentEvent.instance.debugSet([event], event);
    network.forgetAdmin();
    SharingQuestion.debugReset();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> show(WidgetTester tester, Widget page,
      {double width = 360}) async {
    tester.view.physicalSize = Size(width, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: Elysium.theme(),
      builder: (context, child) => Directionality(
        textDirection: LocaleService.instance.isHebrew
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: child!,
      ),
      home: page,
    ));
    await settle(tester);
  }

  group('The section', () {
    for (final (name, page) in [
      ('Leader', const LeaderHomeScreen()),
      ('Strategy', const StrategyHomeScreen()),
    ]) {
      testWidgets('is left of Strategy, only when the team shares ($name)',
          (tester) async {
        await signIn(name);
        for (final language in ['en', 'he']) {
          await LocaleService.instance.setLocale(Locale(language));
          final t = LocaleService.instance.text;
          for (final width in [360.0, 1280.0]) {
            for (final answer in [null, false]) {
              network.debugSetSharing(answer);
              await show(tester, page, width: width);
              expect(find.text(t('Shared')), findsNothing);
            }
            network.debugSetSharing(true);
            await settle(tester);
            final shared = tester.getCenter(find.text(t('Shared')));
            final strategy = tester.getCenter(find.text(t('Strategy')));
            if (width < 840) expect(shared.dx, lessThan(strategy.dx));
            expect(tester.takeException(), isNull);
            await tester.pumpWidget(const SizedBox());
          }
        }
      });
    }

    testWidgets('comes and goes without closing the open page', (tester) async {
      await show(tester, const LeaderHomeScreen());
      await tester.tap(find.text('Strategy'));
      await settle(tester);
      int open() => tester
          .widget<NavigationBar>(find.byType(NavigationBar))
          .selectedIndex;
      expect(open(), 3);
      network.debugSetSharing(true);
      await settle(tester);
      expect(open(), 4);
      await tester.tap(find.text('Shared'));
      await settle(tester);
      expect(find.byType(SharedScoutingPage), findsOneWidget);
      // The team stops: the section goes, and Home opens.
      network.debugSetSharing(false);
      await settle(tester);
      expect(find.byType(SharedScoutingPage), findsNothing);
      expect(open(), 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('The question', () {
    const home = SharingQuestion(child: Scaffold(body: Text('home')));

    testWidgets('is a window for a Leader whose team did not choose',
        (tester) async {
      await show(tester, home);
      // An older server does not know the choice.
      expect(find.text(question), findsNothing);
      network.debugSetSharing(null);
      await settle(tester);
      expect(find.text(question), findsOneWidget);
      // A tap next to the window does not close it.
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);
      expect(find.text(question), findsOneWidget);
      expect(find.text('Yes'), findsOneWidget);
      expect(find.text('No'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('does not come after an answer', (tester) async {
      for (final answer in [true, false]) {
        network.debugSetSharing(answer);
        await show(tester, home);
        expect(find.text(question), findsNothing);
      }
    });

    testWidgets('is not for others', (tester) async {
      for (final (role, program) in [
        ('Strategy', 'frc'),
        ('Scouter', 'frc'),
        ('Strategy', 'ftc'),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await signIn(role, program: program);
        network.debugSetSharing(null);
        await show(tester, home);
        expect(find.text(question), findsNothing, reason: '$role $program');
      }
    });
  });

  testWidgets('only a Leader can stop sharing', (tester) async {
    for (final role in ['Leader', 'Strategy']) {
      await signIn(role);
      await show(tester, const WhatIsSharedPage());
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await settle(tester);
      expect(find.text('Stop shared scouting'),
          role == 'Leader' ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('An admin turns it on again', () {
    const orbit = (number: 1690, name: 'Orbit');
    const text = 'These teams said No. Turn it on only when a Leader of the '
        'team asks.';

    Widget section(List<PrivateTeam> teams, List<int> on, {Object? fails}) =>
        Scaffold(
          body: PrivateTeamsSection(
            load: () async => teams,
            turnOn: (team) async {
              if (fails != null) throw fails;
              on.add(team);
            },
          ),
        );

    testWidgets('nothing is there when no team said No', (tester) async {
      await show(tester, section(const [], []));
      expect(find.text('Shared scouting'), findsNothing);
      expect(find.byType(Switch), findsNothing);
    });

    testWidgets('for the chosen team only, after a question', (tester) async {
      final on = <int>[];
      await show(
          tester, section(const [orbit, (number: 254, name: 'Poofs')], on));
      expect(find.text(text), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(2));
      await tester.tap(find.byType(Switch).first);
      await settle(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(on, isEmpty);
      await tester.tap(find.byType(Switch).first);
      await settle(tester);
      await tester.tap(find.text('Yes'));
      await settle(tester);
      expect(on, [1690]);
      expect(find.textContaining('Orbit'), findsNothing);
      expect(find.textContaining('Poofs'), findsOneWidget);
    });

    testWidgets('the team stays when it failed', (tester) async {
      await show(tester,
          section(const [orbit], [], fails: StateError('Log in again.')));
      await tester.tap(find.byType(Switch));
      await settle(tester);
      await tester.tap(find.text('Yes'));
      await settle(tester);
      expect(find.text('Log in again.'), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);
    });

    testWidgets('in Hebrew', (tester) async {
      await LocaleService.instance.setLocale(const Locale('he'));
      await show(tester, section(const [orbit], []));
      expect(find.text(text), findsNothing);
      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(find.textContaining('Turn on'), findsNothing);
      expect(find.textContaining('Other teams'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  test('no other page has a text about it', () {
    const own = [
      'shared_scouting_page.dart',
      'what_is_shared_page.dart',
      'shared_assignments_page.dart',
      'coordinators_page.dart',
      'team_request_page.dart',
      'locale_service.dart',
      'all_teams_data_service.dart',
      'network_service.dart',
      'pretend_server.dart',
    ];
    final about = RegExp(
        r"""['"][^'"]*(what is shared|shared scouting|all forms|\bour forms|other teams never|forms of all teams|from all teams)""",
        caseSensitive: false);
    final found = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !own.any(file.path.endsWith))
          for (final (i, line) in file.readAsLinesSync().indexed)
            if (!line.trimLeft().startsWith('//') && about.hasMatch(line))
              '${file.path}:${i + 1} $line',
    ];
    expect(found, isEmpty);
  });
}
