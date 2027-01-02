import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/network_gate.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/sync_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/above_system_bar.dart';
import 'package:frc_scouting_app/widgets/alliance_text.dart';
import 'package:frc_scouting_app/widgets/auto_assign_page.dart';
import 'package:frc_scouting_app/widgets/leader_operations_page.dart';
import 'package:frc_scouting_app/widgets/role_home.dart';
import 'package:frc_scouting_app/widgets/scout_match_picker.dart';
import 'package:frc_scouting_app/widgets/step_frame.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3.1.4: what the check on a real phone found.
const event = CompetitionInfo(
  id: '2026test',
  name: 'Test event',
  teams: [TeamInfo(number: 254, name: 'Poofs', logoUrl: '')],
);

TbaMatch qual(int number, {DateTime? at, int? score}) => TbaMatch(
      key: '${event.id}_qm$number',
      competitionKey: event.id,
      matchLevel: 'qm',
      matchNumber: number,
      setNumber: 1,
      redTeams: const [11, 254, 1690],
      blueTeams: const [5951, 2230, 4590],
      scheduledAt: at,
      redScore: score,
      blueScore: score,
    );

ScoutingEntry entry(int match, {String level = 'qm'}) => ScoutingEntry.fromMap({
      'ID': '$level$match',
      'uniqueKey': '$level$match',
      'competition': event.id,
      'scouterId': 'me',
      'scouterName': 'Noa',
      'teamNum': 254,
      'matchNum': match,
      'matchLevel': level,
      'matchSet': 1,
      'createdAt': '2026-12-08T10:00:00Z',
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ScheduleService.instance.watch(() => null);

  Future<void> start(List<TbaMatch> matches) async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        UserModel(id: 'me', name: 'Noa', role: 'Leader', teamNumber: 1937)
            .toMap(),
      ),
      'elysium_offline_credentials': json.encode({'noa': 'only-in-tests'}),
      'tba_matches_${event.id}':
          json.encode([for (final m in matches) m.toJson()]),
    });
    await AuthService.instance.restoreSession();
    await LocaleService.instance.setLocale(const Locale('en'));
    CurrentEvent.instance.debugSet([event], event);
    EventMatches.instance.debugSet(event.id, matches);
    DataRepository.instance
      ..scouting = []
      ..superScouting = [];
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(MaterialApp(home: page));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  testWidgets('pages, menus and lists end above the buttons of the phone',
      (tester) async {
    phone(tester);
    tester.view.viewPadding = const FakeViewPadding(bottom: 60);
    tester.view.padding = const FakeViewPadding(bottom: 60);
    await tester.pumpWidget(MaterialApp(
      builder: (_, child) => AboveSystemBar(child: child!),
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(children: [
            TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                useSafeArea: true,
                builder: (_) => const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [Text('menu')],
                ),
              ),
              child: const Text('open'),
            ),
            const Spacer(),
            const Text('last'),
          ]),
        ),
      ),
    ));
    expect(tester.getBottomLeft(find.text('last')).dy, 740);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.text('menu')).dy, 740);
  });

  testWidgets('a team name is in one piece where letters are spaced',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Center(
        child: SizedBox(
          width: 80,
          child: DefaultTextStyle(
            style: TextStyle(letterSpacing: 1),
            child: Column(children: [TeamNameText('Steampunk', maxLines: 2)]),
          ),
        ),
      ),
    ));
    expect(tester.getSize(find.text('Steampunk')).height, lessThan(14));
  });

  testWidgets('"Assign matches" opens the assignments', (tester) async {
    await start([qual(1)]);
    phone(tester);
    await show(tester, const LeaderOperationsPage(initialTab: 1));
    final tabs = DefaultTabController.of(tester.element(find.byType(TabBar)));
    expect(tabs.index, 1);
    await show(tester, const SizedBox());
    // The row on Home opens it there.
    expect(
      File('lib/screens/leader_home_screen.dart').readAsStringSync(),
      contains('LeaderOperationsPage(initialTab: 1)'),
    );
  });

  group('An event that is over', () {
    final past = DateTime.now().subtract(const Duration(days: 20));

    testWidgets('has nothing up next', (tester) async {
      Future<void> picker(List<TbaMatch> matches, {int scouted = 1}) async {
        await start(matches);
        DataRepository.instance.scouting = [entry(scouted)];
        phone(tester);
        await show(
          tester,
          Scaffold(
            body: ScoutMatchPicker(
              key: UniqueKey(),
              competition: event,
              onPick: (_, __) {},
              onManual: () {},
            ),
          ),
        );
      }

      await picker([qual(1, at: past), qual(2, at: past), qual(3, at: past)]);
      expect(find.textContaining('Up next'), findsNothing);
      // At an event that goes on it is the next one without a result.
      final soon = DateTime.now().add(const Duration(hours: 1));
      await picker([
        qual(1, at: soon),
        qual(2, at: soon),
        qual(3, at: soon, score: 9),
        qual(4, at: soon),
      ], scouted: 2);
      expect(find.text('Up next: Qualification 4'), findsOneWidget);
      await show(tester, const SizedBox());
    });

    testWidgets('does not wait for our matches on Home', (tester) async {
      phone(tester);
      await start([qual(1, at: past)]);
      await show(tester, const Scaffold(body: RoleHome(competition: event)));
      expect(find.text('Our next match'), findsNothing);
      await show(tester, const SizedBox());

      await start([qual(1, at: DateTime.now().add(const Duration(hours: 2)))]);
      await show(tester, const Scaffold(body: RoleHome(competition: event)));
      expect(
          find.text('Our matches are not in the schedule yet'), findsOneWidget);
      await show(tester, const SizedBox());
    });

    testWidgets('has nothing to assign', (tester) async {
      phone(tester);
      await start([qual(1, at: past)]);
      const page = TbaEvent(key: '2026test', name: 'Test event');
      await show(
        tester,
        AutoAssignPage(
          event: page,
          matches: [qual(1, at: past), qual(2, at: past, score: 9)],
          members: const [],
        ),
      );
      expect(find.text('All the matches here were played.'), findsOneWidget);
      expect(find.text('From'), findsNothing);
      await show(
        tester,
        AutoAssignPage(
          key: UniqueKey(),
          event: page,
          matches: [qual(1, at: past), qual(2)],
          members: const [],
        ),
      );
      expect(find.text('From'), findsOneWidget);
    });
  });

  test('a match has its phase and number', () async {
    await start([]);
    String he(String text) => LocaleService.instance.text(text);
    await LocaleService.instance.setLocale(const Locale('he'));
    expect(he('Practice 2 • Team 7845'), 'Practice 2 • קבוצה 7845');
    expect(he('Qualification 2 • Team 254'), 'Qualification 2 • קבוצה 254');
    expect(he('Qualification 2 • Team 254 submitted & synced!'),
        startsWith('Qualification 2 • קבוצה 254'));
  });

  testWidgets('while writing, the form makes room for the text',
      (tester) async {
    phone(tester);
    await LocaleService.instance.setLocale(const Locale('en'));
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StepFrame(
          team: event.teams.first,
          titles: const ['Before', 'Endgame'],
          step: 1,
          maxStep: 1,
          onJump: (_) {},
          clock: const Text('2:10'),
          body: TextField(controller: text),
          onBack: () {},
          backLabel: 'Back',
          onNext: () {},
          nextLabel: 'Submit',
          nextIcon: Icons.send,
        ),
      ),
    ));
    expect(find.text('Submit'), findsOneWidget);
    await tester.showKeyboard(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 420);
    await tester.pump();
    expect(find.text('Submit'), findsNothing);
    expect(find.text('Endgame'), findsNothing);
    expect(find.text('2:10'), findsOneWidget);
    // The text field is the same one and still has the keyboard.
    tester.testTextInput.enterText('fast robot');
    expect(text.text, 'fast robot');
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(find.text('Submit'), findsOneWidget);
    expect(text.text, 'fast robot');
  });

  test('one failed try to reach the server is not a problem yet', () {
    final sync = SyncService.instance;
    final lost = OfflineException();
    sync.debugFinish(null);
    sync.debugFinish(lost);
    expect(sync.lastError, isNull);
    sync.debugFinish(lost);
    expect(sync.lastError, isNotNull);
    sync.debugFinish(null);
    expect(sync.lastError, isNull);
    // Something else than the connection shows at once.
    sync.debugFinish('The server did not allow deleting a form');
    expect(sync.lastError, isNotNull);
    sync.debugFinish(null);
  });

  test('gray texts follow dark mode', () {
    final fixed = [
      for (final folder in ['lib/widgets', 'lib/screens'])
        for (final file in Directory(folder).listSync(recursive: true))
          if (file is File &&
              file.readAsLinesSync().any((line) =>
                  RegExp(r'Elysium\.muted\b').hasMatch(line) &&
                  !line.contains('dark ?')))
            file.path,
    ];
    expect(fixed, isEmpty);
  });
}
