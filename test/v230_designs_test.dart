import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/form_drafts.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/app_back.dart';
import 'package:frc_scouting_app/widgets/alliance_text.dart';
import 'package:frc_scouting_app/widgets/assignments_overview.dart';
import 'package:frc_scouting_app/widgets/event_bar.dart';
import 'package:frc_scouting_app/widgets/form_blocks.dart';
import 'package:frc_scouting_app/widgets/match_form.dart';
import 'package:frc_scouting_app/widgets/match_list.dart';
import 'package:frc_scouting_app/widgets/match_schedule_page.dart';
import 'package:frc_scouting_app/widgets/role_shell.dart';
import 'package:frc_scouting_app/widgets/scout_match_picker.dart';

import 'own_font.dart';

/// The five designs of V2.3: one header, the whole phone during a match, lists
/// that begin with the next match, and red and blue side by side. (The pick
/// list is in v230_strategy_test.dart.)
const event = CompetitionInfo(
  id: '2026test',
  name: 'FIRST Israel District Championship – Hadera',
  teams: [
    TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
    TeamInfo(number: 254, name: 'The Cheesy Poofs', logoUrl: ''),
  ],
);

const red = [1937, 254, 1690], blue = [5951, 2230, 4590];

/// A match that starts [minutes] from now (played, when that is over).
TbaMatch match(int number, int minutes, {String level = 'qm'}) => TbaMatch(
      key: '${event.id}_$level$number',
      competitionKey: event.id,
      matchLevel: level,
      matchNumber: number,
      setNumber: 1,
      redTeams: red,
      blueTeams: blue,
      scheduledAt: DateTime.now().add(Duration(minutes: minutes, seconds: -20)),
      redScore: minutes < 0 && level != 'pm' ? 100 + number : null,
      blueScore: minutes < 0 && level != 'pm' ? 50 : null,
    );

/// 4 practice matches yesterday, 30 played matches, the next in 6 minutes.
List<TbaMatch> wholeEvent() => [
      for (var n = 1; n <= 4; n++) match(n, -1500 + n * 10, level: 'pm'),
      for (var n = 1; n <= 60; n++) match(n, 6 + (n - 31) * 8),
    ];

/// Everyone but 4590 has a scout in matches 30 to 32, and 254 a Super Scouter.
List<Map<String, dynamic>> assigned() => [
      for (final number in [30, 31, 32])
        for (final (i, team) in [...red, ...blue].indexed)
          if (team != 4590)
            {
              'assigned_to': '$i',
              'user_name': 'Scout ${i + 1}',
              'match_level': 'qm',
              'set_number': 1,
              'match_number': number,
              'team_number': team,
              'kind': team == 254 ? 'super' : 'scouting',
            },
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The app asks for the schedule every 2 minutes for as long as it runs.
  ScheduleService.instance.watch(() => null);

  /// Signed in, with what the device saved earlier (no server in tests).
  Future<void> signIn(
    String role, {
    String program = 'frc',
    List<Map<String, dynamic>> mine = const [],
  }) async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        UserModel(
          id: 'me',
          name: 'Noa',
          role: role,
          teamNumber: 1937,
          program: program,
        ).toMap(),
      ),
      'elysium_offline_credentials': json.encode({'noa': 'only-in-tests'}),
      'tba_matches_${event.id}':
          json.encode([for (final m in wholeEvent()) m.toJson()]),
      'assignment_overview_v2_${event.id}': json.encode(assigned()),
      'elysium_match_assignments_me': json.encode(mine),
    });
    await AuthService.instance.restoreSession();
  }

  setUp(() async {
    await signIn('Leader');
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    FormLibrary.instance.debugSet([
      FormFile.tryDecode(
          File('assets/forms/frc-2026-match.json').readAsStringSync())!,
    ]);
    await FormDrafts.instance.debugReset();
    DataRepository.instance.scouting = [];
    CurrentEvent.instance.debugSet([event], event);
    EventMatches.instance.debugSet(event.id, wholeEvent());
    FormFocus.instance.debugReset();
  });

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget page) =>
      MaterialApp(theme: Elysium.theme(), home: Scaffold(body: page));

  /// Shows [page] and waits until it read what the device saved.
  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(app(page));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expectOwnFont();
  }

  MatchForm matchForm() => MatchForm(
        competition: event,
        team: event.teams[1],
        match: (level: 'qm', set: 1, number: 31),
        red: true,
        form: FormLibrary.instance.formFor(FormKind.match, event.id)!,
        onLeave: () {},
        onSubmitted: () {},
      );

  Widget shell(List<(String, Widget)> pages) => MaterialApp(
        theme: Elysium.theme(),
        home: RoleShell(destinations: [
          for (final (label, page) in pages)
            ShellDestination(
              icon: Icons.circle_outlined,
              selectedIcon: Icons.circle,
              label: label,
              eventBar: label != 'My forms',
              builder: (_) => page,
            ),
        ]),
      );

  group('One header', () {
    testWidgets('has the event in the blue bar, and a tap changes it',
        (tester) async {
      size(tester, 389, 842);
      await tester.pumpWidget(shell([
        (
          'Home',
          const Align(alignment: Alignment.topLeft, child: Text('page'))
        ),
        ('My forms', const Text('forms')),
      ]));
      await tester.pump();
      final name = find.descendant(
          of: find.byType(AppBar), matching: find.text(event.name));
      expect(name, findsOneWidget);
      // The page begins right under the only header.
      expect(tester.getTopLeft(find.text('page')).dy, EventTitle.height);

      // The list of my forms is about every event.
      await tester.tap(find.text('My forms'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(name, findsNothing);
      await tester.tap(find.text('Home'));
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(name);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(BottomSheet), findsOneWidget);
    });

    testWidgets('is the same in FTC, with its own logos', (tester) async {
      size(tester, 389, 842);
      await signIn('Leader', program: 'ftc');
      await tester.pumpWidget(shell([
        ('Home', const Text('page')),
        ('Data', const Text('data')),
      ]));
      await tester.pump();
      expect(find.byType(EventTitle), findsOneWidget);
      expect(find.byType(FtcLogo), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaves its place to an open match form', (tester) async {
      size(tester, 389, 842);
      await tester.pumpWidget(shell([
        ('Scout', matchForm()),
        ('Data', const Text('data')),
      ]));
      await tester.pump();
      await tester.pump();
      // The blue bar without the event, and no sections.
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.byType(EventTitle), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.textContaining('Orbit'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      expect(FormFocus.instance.active, isFalse);
    });
  });

  testWidgets('a tab that is partly outside the phone moves into it',
      (tester) async {
    size(tester, 320, 700);
    const tabs = [
      (0, 'Matches'),
      (1, 'Teams'),
      (2, 'Rankings'),
      (3, 'Playoffs'),
      (4, 'Assignments'),
    ];
    var picked = 0;
    await tester.pumpWidget(app(StatefulBuilder(
      builder: (context, setState) => Column(children: [
        TextTabs<int>(
          scrolls: true,
          tabs: tabs,
          selected: picked,
          onSelected: (tab) => setState(() => picked = tab),
        ),
      ]),
    )));
    // Whichever tab is at the edge.
    await tester.tapAt(const Offset(315, 20));
    await tester.pump();
    final tab = find.text(tabs[picked].$2);
    expect(tester.getRect(tab).right, greaterThan(320));
    await tester.pumpAndSettle();
    expect(tester.getRect(tab).right, lessThanOrEqualTo(320));
    expect(tester.getRect(tab).left, greaterThanOrEqualTo(0));
  });

  group('A match list', () {
    test('folds practice and what was played', () {
      final groups = MatchGroups.of(wholeEvent());
      expect(groups.practice, hasLength(4));
      expect(groups.played, hasLength(30));
      expect(groups.coming, hasLength(30));
      expect(groups.next!.matchNumber, 31);
    });

    test('on the practice day begins with a practice match', () {
      final matches = [
        for (var n = 1; n <= 6; n++) match(n, (n - 4) * 20 + 5, level: 'pm'),
        for (var n = 1; n <= 3; n++) match(n, 1000 + n * 8),
      ];
      EventMatches.instance.debugSet(event.id, matches);
      final groups = MatchGroups.of(matches);
      expect(groups.next!.title, 'Practice 4');
      expect(groups.practice, isEmpty);
      expect(groups.played, hasLength(3));
    });

    testWidgets('opens what was played by itself only when all is over',
        (tester) async {
      size(tester, 389, 842);
      for (final (matches, open) in [
        ([match(1, -30), match(2, 5)], false),
        ([match(1, -60), match(2, -30)], true),
      ]) {
        EventMatches.instance.debugSet(event.id, matches);
        await tester.pumpWidget(app(ListView(
          children: foldedMatches(
            MatchGroups.of(matches),
            folds: MatchFolds(),
            onFold: () {},
            row: (match) => MatchRow(match: match),
          ),
        )));
        expect(
            find.text('Qualification 1'), open ? findsOneWidget : findsNothing);
      }
    });

    testWidgets('for scouting begins with the next match', (tester) async {
      size(tester, 389, 1400);
      TbaMatch? chosen;
      await show(
        tester,
        ScoutMatchPicker(
          competition: event,
          onPick: (match, _) => chosen = match,
          onManual: () {},
        ),
      );
      expect(find.text('Practice matches (4)'), findsNothing);
      expect(find.textContaining('Practice matches'), findsOneWidget);
      expect(find.text('Qualification 30'), findsNothing);
      expect(find.text('Qualification 31'), findsOneWidget);
      expect(find.text('in 6 min'), findsOneWidget);
      // The first match of the list is not shown a second time above it.
      expect(find.text('Up next'), findsNothing);

      // A tap opens what was played, and closes it.
      await tester.tap(find.textContaining('Already played'));
      await tester.pump();
      expect(find.text('Qualification 1'), findsOneWidget);
      await tester.tap(find.textContaining('Already played'));
      await tester.pump();
      expect(find.text('Qualification 1'), findsNothing);

      // A search looks in all of them.
      await tester.enterText(find.byType(TextField), '12');
      await tester.pump();
      expect(find.text('Qualification 12'), findsOneWidget);
      expect(find.textContaining('Already played'), findsNothing);

      await tester.tap(find.text('Qualification 12'));
      await tester.pump();
      await tester.tap(find.textContaining('Orbit').first);
      expect(chosen!.matchNumber, 12);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is a table on a laptop, opened at the next match',
        (tester) async {
      size(tester, 1000, 560);
      final all = wholeEvent();
      Widget table() => app(MatchTable(
            matches: all,
            next: MatchGroups.of(all).next,
            start: (m) => m.shownTime,
            robot: (m, team, red) => RobotNumber(team, red: red),
            more: [
              (
                label: 'Result',
                width: 150,
                cell: (m) => m.redScore == null
                    ? null
                    : MatchScore(red: m.redScore!, blue: m.blueScore!),
              ),
            ],
          ));
      await tester.pumpWidget(table());
      final top = tester.getTopLeft(find.byType(ListView)).dy;
      // Three played matches stand above it, with their results.
      expect(find.text('Qualification 27'), findsNothing);
      expect(find.text('Qualification 28'), findsOneWidget);
      expect(find.text('130'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Qualification 31')).dy,
          inInclusiveRange(top + 150, top + 200));
      expect(find.text('in 6 min'), findsOneWidget);
      // A robot of the third blue place is always in the same column.
      final places = {
        for (final e in find.text('\u20664590\u2069').evaluate())
          (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dx,
      };
      expect(places, hasLength(1));

      // It stays where somebody scrolled to.
      double offset() => tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .pixels;
      final before = offset();
      await tester.drag(find.byType(ListView), const Offset(0, 300));
      await tester.pumpAndSettle();
      final after = offset();
      expect(after, lessThan(before));
      await tester.pumpWidget(table());
      await tester.pump();
      expect(offset(), after);
    });
  });

  testWidgets('the ways to choose a robot keep their words on a narrow phone',
      (tester) async {
    for (final (width, icons) in [(311.0, false), (360.0, true)]) {
      size(tester, width, 674);
      await show(
        tester,
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            ScoutModeSwitch(mode: ScoutPickMode.byMatch, onChanged: (_) {}),
          ]),
        ),
      );
      expect(find.byIcon(Icons.checklist_rounded),
          icons ? findsOneWidget : findsNothing);
      // One line each: none is higher than the button itself.
      expect(tester.getSize(find.byType(ScoutModeSwitch)).height, 48);
      expect(tester.takeException(), isNull);
    }
  });

  group('The schedule', () {
    for (final program in ['frc', 'ftc']) {
      testWidgets('of $program on a phone', (tester) async {
        size(tester, 389, 842);
        await signIn('Leader', program: program);
        await show(tester, const MatchSchedulePage(competition: event));
        // It begins with the next match (FTC too since V3).
        expect(find.text('Practice 1'), findsNothing);
        expect(find.text('Qualification 31'), findsOneWidget);
        expect(find.textContaining('Already played'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('keeps the robots of a match on one line', (tester) async {
      size(tester, 311, 674);
      await show(tester, const MatchSchedulePage(competition: event));
      final lines = find.byType(AllianceText);
      expect(lines, findsWidgets);
      for (final line in lines.evaluate()) {
        final box = line.renderObject! as RenderBox;
        // The numbers on one line, the names on at most two under them.
        expect(box.size.height, lessThan(50));
        expect(box.size.width, lessThanOrEqualTo(311 - 32));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    /// The room of each robot in the first row of the table.
    List<double> room(WidgetTester tester) {
      final centers = [
        for (var i = 0; i < 6; i++)
          tester.getCenter(find.byType(RobotNumber).at(i)).dx,
      ];
      return [for (var i = 1; i < 6; i++) centers[i] - centers[i - 1]];
    }

    testWidgets('has room for every robot in a narrow window', (tester) async {
      size(tester, 760, 620);
      await show(tester, const MatchSchedulePage(competition: event));
      expect(find.byType(MatchTable), findsOneWidget);
      // A number of 5 digits is about 46 wide.
      expect(room(tester), everyElement(greaterThan(58)));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is a table with your robot when there is room for it',
        (tester) async {
      await signIn('Scouter', mine: [
        {
          'competition_id': event.id,
          'match_level': 'qm',
          'set_number': 1,
          'match_number': 32,
          'team_number': 254,
          'kind': 'scouting',
        },
      ]);
      size(tester, 800, 620);
      await show(tester, const MatchSchedulePage(competition: event));
      expect(find.byType(MatchTable), findsNothing);
      expect(find.text('Your robot: 254'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      size(tester, 860, 620);
      await show(tester, const MatchSchedulePage(competition: event));
      expect(find.byType(MatchTable), findsOneWidget);
      expect(find.text('Your robot'), findsOneWidget);
      expect(find.text('\u2066254\u2069'), findsWidgets);
      expect(room(tester), everyElement(greaterThan(58)));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('is a table on a laptop', (tester) async {
      size(tester, 1000, 620);
      await show(tester, const MatchSchedulePage(competition: event));
      expect(find.byType(MatchTable), findsOneWidget);
      expect(find.text('Red alliance'), findsOneWidget);
      expect(find.text('Result'), findsOneWidget);
      expect(find.text('Qualification 31'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('Assignments', () {
    Future<void> showByMatch(WidgetTester tester) async {
      await show(tester, const AssignmentsOverview(competition: event));
      await tester.tap(find.text('By match'));
      await tester.pump();
    }

    testWidgets('have red and blue side by side on a phone', (tester) async {
      size(tester, 389, 842);
      await showByMatch(tester);
      // They begin with the next match; what was played is folded.
      expect(find.text('Qualification 30'), findsNothing);
      expect(find.text('Qualification 31'), findsOneWidget);
      expect(find.text('in 6 min'), findsOneWidget);
      final ours = tester.getTopLeft(find.text('\u20661937\u2069').first);
      final theirs = tester.getTopLeft(find.text('\u20665951\u2069').first);
      expect(ours.dy, theirs.dy);
      expect(theirs.dx, greaterThan(ours.dx + 100));
      expect(find.text('Scout 2 (Super)'), findsNWidgets(2));
      expect(find.text('Nobody'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('are one table on a laptop', (tester) async {
      size(tester, 1100, 620);
      await showByMatch(tester);
      expect(find.byType(MatchTable), findsOneWidget);
      expect(find.text('Red alliance'), findsOneWidget);
      expect(find.text('Scout 1'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('of FTC begin with the next match too', (tester) async {
      size(tester, 389, 842);
      await signIn('Leader', program: 'ftc');
      await showByMatch(tester);
      expect(find.text('Qualification 30'), findsNothing);
      expect(find.text('Qualification 31'), findsOneWidget);
      expect(find.textContaining('Already played'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
