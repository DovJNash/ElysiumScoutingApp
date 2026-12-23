import 'dart:convert';


import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/ftc_team_numbers.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/ftc_home_screen.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/ftc_data_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/widgets/event_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 18735 and 15637 at the South League Meet of 2026-12-21, as
/// ftcscout-proxy sends them.
Map<String, dynamic> _row(int team, int rank, double opr,
        {int played = 6, Map<String, dynamic>? numbers}) =>
    {
      'teamNumber': team,
      'stats': {
        'rank': rank,
        'rp': 3.17,
        'wins': 5,
        'losses': 1,
        'ties': 0,
        'played': played,
        'opr': opr,
        if (numbers != null) 'numbers': numbers,
      },
    };

Map<String, dynamic> _season2026(double auto, double teleop) => {
      'opr': {
        'autoPoints': auto,
        'dcPoints': teleop,
        'autoHivePoints': 11.5,
        'dcHivePoints': 25.2,
        'dcGardenPoints': -0.4,
      },
      'avg': {
        'totalPointsNp': 73.5,
        'autoLeavePointsIndividual': 2.5,
        'autoParkPointsIndividual': 1.67,
        'dcParkPointsIndividual': 4.17,
      },
      'min': {'totalPointsNp': 41},
      'max': {'totalPointsNp': 98},
      'dev': {'totalPointsNp': 17.2},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const event = '2627-ILSOM1';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    FtcOfflineBundle.debugSet({
      'teams': [
        {'number': 18735, 'name': 'RinGoStar'},
        {'number': 15637, 'name': 'Fata Morgana'},
      ],
      'event_teams': {
        event: [
          _row(18735, 1, 45.8, numbers: _season2026(12.9, 33)),
          _row(15637, 2, 49.8, numbers: _season2026(15.7, 34.1)),
          _row(12016, 3, 20),
          {'teamNumber': 12201, 'stats': null},
        ],
      },
    });
  });
  tearDown(() async {
    FtcOfflineBundle.debugSet(null);
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  test('a team reads all its numbers', () {
    final t = FtcTeamNumbers.fromRow(
      _row(18735, 1, 45.8, numbers: _season2026(12.9, 33)),
      const {18735: 'RinGoStar'},
    )!;
    expect(t.title, '18735 — RinGoStar');
    expect([t.adds, t.addsAuto, t.addsTeleop], [45.8, 12.9, 33]);
    expect([t.hiveAuto, t.hiveTeleop], [11.5, 25.2]);
    expect([t.leave, t.autoPark, t.endPark], [2.5, 1.67, 4.17]);
    expect([t.average, t.best, t.worst, t.change], [73.5, 98, 41, 17.2]);
    expect(t.artifactsAuto, isNull, reason: 'last season\'s game');
    expect(t.endParkMax, 5);
  });

  test('last season: artifacts, and up to 10 points for the base', () {
    final t = FtcTeamNumbers.fromRow(
      _row(9662, 1, 80, numbers: {
        'opr': {'autoArtifactPoints': 37.2, 'dcArtifactPoints': 104.5},
        'avg': {'dcBasePointsIndividual': 9.17},
      }),
      const {},
    )!;
    expect([t.artifactsAuto, t.artifactsTeleop], [37.2, 104.5]);
    expect([t.endPark, t.endParkMax], [9.17, 10]);
    expect(t.hiveAuto, isNull);
    expect(t.title, '9662');
  });

  test('no result yet is no team; a small minus is 0', () {
    expect(FtcTeamNumbers.fromRow({'teamNumber': 1, 'stats': null}, {}), null);
    expect(FtcTeamNumbers.fromRow(_row(1, 1, 5, played: 0), {}), isNull);
    expect(FtcTeamNumbers.fromRow(_row(1, 1, -0.6), {})!.adds, 0);
  });

  Future<EventInfo> load() => EventInfo.load(
        const CompetitionInfo(id: event, name: 'Meet', teams: []),
        saved: true,
      );

  testWidgets('sorting: the best first, unknown last', (tester) async {
    final info = (await tester.runAsync(load))!;
    List<int> by(String label) => [
          for (final TbaRankingRow row in info.sorts
              .firstWhere((s) => s.label == label)
              .sorted(info.rankings!.rows))
            row.teamNumber,
        ];
    expect(info.sorts.map((s) => s.label), [
      'Official rank',
      'OPR',
      'Auto OPR',
      'Teleop OPR',
      'Average alliance score',
    ]);
    expect(by('Official rank'), [18735, 15637, 12016]);
    expect(by('OPR'), [15637, 18735, 12016]);
    expect(by('Auto OPR'), [15637, 18735, 12016]);
  });

  Future<void> show(WidgetTester tester, {bool hebrew = false}) async {
    if (hebrew) {
      await tester.runAsync(
          () => LocaleService.instance.setLocale(const Locale('he')));
    }
    final info = (await tester.runAsync(load))!;
    tester.view.physicalSize = const Size(375, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: hebrew ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(body: EventRankingsView(info: info)),
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  }

  testWidgets('the rankings sort by OPR and open a team', (tester) async {
    await show(tester);
    double y(String s) => tester.getTopLeft(find.text(s)).dy;
    expect(y('18735 — RinGoStar'), lessThan(y('15637 — Fata Morgana')));
    await tester.tap(find.text('Official rank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPR').last);
    await tester.pumpAndSettle();
    expect(y('15637 — Fata Morgana'), lessThan(y('18735 — RinGoStar')));
    expect(find.textContaining('Rank 2 · '), findsOneWidget);
    await tester.tap(find.text('18735 — RinGoStar'));
    await tester.pumpAndSettle();
    expect(find.text('What the robot adds to its alliance'), findsOneWidget);
    expect(find.text('OPR'), findsOneWidget, reason: 'only once');
    expect(find.text('2.5 of 3 points'), findsOneWidget);
    expect(find.text('98'), findsOneWidget);
    expect(find.text('Artifacts in Teleop'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an old saved copy shows what it has', (tester) async {
    await show(tester);
    await tester.tap(find.textContaining('12016').last);
    await tester.pumpAndSettle();
    expect(find.text('OPR'), findsOneWidget);
    expect(find.text('What the robot did itself'), findsNothing);
    expect(find.text('Its alliance\'s scores'), findsNothing);
  });

  testWidgets('no results yet: nothing to sort', (tester) async {
    FtcOfflineBundle.debugSet({'teams': [], 'event_teams': {}});
    final info = (await tester.runAsync(load))!;
    expect(info.rankings, isNull);
    expect(info.sorts, isEmpty);
  });

  testWidgets('Hebrew at phone width: all translated, nothing cut',
      (tester) async {
    await show(tester, hebrew: true);
    final english = RegExp(r'[A-Za-z]{3,}');
    void allHebrew() {
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        final shown = (text.data ?? '')
            .replaceAll(RegExp('FTCScout|FTC|OPR|RP|RinGoStar|Fata Morgana'), '');
        expect(shown, isNot(matches(english)));
      }
      expect(tester.takeException(), isNull);
    }

    allHebrew();
    await tester.tap(find.text('18735 — RinGoStar'));
    await tester.pumpAndSettle();
    expect(find.text('2.5 מתוך 3 נקודות'), findsOneWidget);
    allHebrew();
  });

  testWidgets('the Data page has the FRC tabs, without the official numbers',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        const UserModel(
          id: 'ftc-l',
          name: 'Noa',
          role: UserRole.leader,
          teamNumber: 18735,
          program: Program.ftc,
        ).toMap(),
      ),
    });
    await AuthService.instance.restoreSession();
    await tester.runAsync(
        () => LocaleService.instance.setLocale(const Locale('he')));
    tester.view.physicalSize = const Size(375, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: FtcDataPage()),
      ),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final xs = [
      for (final tab in ['סקאוטינג', 'סופר', 'פיט סקאוטינג'])
        tester.getCenter(find.text(tab)).dx,
    ];
    expect(xs, [...xs]..sort((a, b) => b.compareTo(a)), reason: 'FRC order');
    expect(find.text('רשמי'), findsNothing);

    await tester.tap(find.text('פיט סקאוטינג'));
    await tester.pumpAndSettle();
    expect(find.text('טופסי הפיט סקאוטינג שלכם יופיעו כאן.'), findsOneWidget);
    await tester.tap(find.text('סופר'));
    await tester.pumpAndSettle();
    expect(find.text('טופסי הסופר סקאוטינג שלכם יופיעו כאן.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
