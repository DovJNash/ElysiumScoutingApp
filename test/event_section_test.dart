import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/playoffs.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/super_scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/ftc_data_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/event_section.dart';
import 'package:frc_scouting_app/widgets/team_event_forms.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V2.2.5: the Event section. The results are real: the playoffs of the
/// FIRST Israel Off Season (2026isios) and of an Israeli FTC championship
/// division (2025/26, ILCMPMSDA).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final real = json.decode(
    File('test/fixtures/event_info.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final frc = [
    for (final m in real['frc_playoffs'] as List)
      TbaMatch.fromJson(Map<String, dynamic>.from(m as Map)),
  ];
  const ftcEvent = '2526-ILCMPMSDA';
  final ftcRows = [
    for (final m in real['ftc_playoffs'] as List)
      Map<String, dynamic>.from(m as Map),
  ];
  final ftc = FtcDataService.matchesFromScout(ftcRows, ftcEvent);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  Playoffs hadera([List<TbaMatch>? matches]) =>
      Playoffs.of(matches ?? frc, ftc: false, teamCount: 36);

  /// Every winner and loser of [playoffs] must go where the bracket says.
  void follows(Playoffs playoffs) {
    var checked = 0;
    for (final slot in [...playoffs.shape!.slots, playoffs.shape!.last]) {
      final match = slot.match == playoffs.shape!.last.match
          ? playoffs.finals.first
          : playoffs.bracket[slot.match]!.first;
      for (final (from, side) in [
        (slot.red, match.redTeams),
        (slot.blue, match.blueTeams),
      ]) {
        expect(
          playoffs.comingFrom(from)?.number,
          playoffs.allianceOf(side)?.number,
          reason: 'match ${slot.match}, $from',
        );
        checked++;
      }
    }
    expect(checked, (playoffs.shape!.slots.length + 1) * 2);
  }

  test('FRC: the alliances of Hadera, as The Blue Alliance lists them', () {
    final playoffs = hadera();
    expect(playoffs.shape, BracketShape.eight);
    expect(
      {for (final a in playoffs.alliances) a.number: a.teams.take(3).toSet()},
      {
        1: {1690, 2231, 5928},
        2: {2630, 4744, 4661},
        3: {4590, 2230, 6740},
        4: {1574, 3316, 10935},
        5: {5951, 5614, 2679},
        6: {7039, 2096, 11905},
        7: {5990, 5715, 1942},
        8: {8223, 7845, 8175},
      },
    );
    // 10695 replaced a robot of alliance 7 in match 6.
    expect(playoffs.allianceWith(10695)?.number, 7);
    expect(playoffs.finals.map((m) => m.key),
        ['2026isios_f1m1', '2026isios_f1m2']);
  });

  test('the real results follow the drawn brackets, FRC and FTC', () {
    follows(hadera());
    follows(Playoffs.of(ftc, ftc: true, teamCount: 18));
  });

  test('a match that is not out yet shows who comes to it', () {
    final playoffs = hadera([
      for (final m in frc)
        if (m.matchLevel == 'sf' && m.setNumber <= 4) m,
    ]);
    expect(playoffs.comingFrom((BracketFrom.winner, 1))?.number, 1);
    expect(playoffs.comingFrom((BracketFrom.loser, 2))?.number, 4);
    expect(playoffs.comingFrom((BracketFrom.winner, 7)), isNull);
  });

  test('FTC: four alliances, the captain first', () {
    final alliances = FtcDataService.alliancesFromScout(ftcRows, ftcEvent, 18);
    expect(alliances.map((a) => (a.number, a.teams)).toString(),
        '((1, [25041, 16473]), (2, [23422, 25040]), (3, [9662, 15811]), (4, [32573, 25037]))');
    expect(alliances.every((a) => a.captainKnown), isTrue);
    // The server function before V2.2.5 does not send the roles.
    final old = [
      for (final row in ftcRows)
        {
          ...row,
          'teams': [
            for (final t in row['teams'] as List) {...t as Map}..remove('role'),
          ],
        },
    ];
    expect(FtcDataService.alliancesFromScout(old, ftcEvent, 18), isEmpty);
    expect(Playoffs.of(ftc, ftc: true, teamCount: 18).alliances.length, 4);
  });

  test('the number of alliances, and brackets the app does not draw', () {
    PlayoffAlliance a(int n) => PlayoffAlliance(number: n, teams: [n]);
    BracketShape? shape(int teams, {bool isFtc = true, int official = 0}) =>
        Playoffs.of(isFtc ? ftc : frc, ftc: isFtc, teamCount: teams, official: [
          for (var i = 1; i <= official; i++) a(i),
        ]).shape;
    expect(shape(18), BracketShape.four);
    expect(shape(22), BracketShape.six);
    expect(shape(8), isNull);
    expect(shape(64), isNull);
    expect(shape(36, isFtc: false, official: 8), BracketShape.eight);
    expect(shape(36, isFtc: false, official: 6), isNull);
    // Before 2023: quarter-finals, best of three.
    final old = Playoffs.of([
      TbaMatch.fromJson({
        ...Map<String, dynamic>.from(
            (real['frc_playoffs'] as List).first as Map),
        'comp_level': 'qf',
      }),
    ], ftc: false, teamCount: 36);
    expect(old.shape, isNull);
    expect(old.matches, hasLength(1));
    expect(Playoffs.of(const [], ftc: false, teamCount: 36).isEmpty, isTrue);
  });

  test('reads the alliances of The Blue Alliance, with a backup robot', () {
    final list = PlayoffAlliance.fromTba([
      {
        'name': 'Alliance 1',
        'picks': ['frc1690', 'frc2231', 'frc5928'],
        'backup': {'in': 'frc1937', 'out': 'frc2231'},
      },
      {
        'picks': ['frc2630', 'frc4744'],
        'backup': null,
      },
    ]);
    expect(list.first.teams, [1690, 2231, 5928, 1937]);
    expect(list.last.number, 2);
    final saved = PlayoffAlliance.fromJson(
      json.decode(json.encode(list.first.toJson())) as Map<String, dynamic>,
    );
    expect(saved.teams, list.first.teams);
    // The backup robot is in the alliance, but nobody chose it.
    expect(saved.places, {1690: 0, 2231: 1, 5928: 2});
  });

  EventInfo info({bool withPlayoffs = true, List official = const []}) {
    final matches = withPlayoffs ? frc : <TbaMatch>[];
    return EventInfo(
      id: '2026isios',
      teams: [
        for (final n in [1690, 2231, 5928, 8223])
          TeamInfo(number: n, name: 'Robot $n', logoUrl: ''),
      ],
      matches: matches,
      rankings: TbaRankings.fromJson(
        Map<String, dynamic>.from(real['frc_rankings'] as Map),
      ),
      playoffs: Playoffs.of(
        matches,
        ftc: false,
        teamCount: 36,
        official: PlayoffAlliance.fromTba(official),
      ),
      city: 'Hadera',
      startDate: '2026-12-06',
      endDate: '2026-12-08',
    );
  }

  Future<void> show(WidgetTester tester, Widget view, {bool he = false}) async {
    if (he) {
      await tester
          .runAsync(() => LocaleService.instance.setLocale(const Locale('he')));
    }
    tester.view.physicalSize = const Size(375, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: he ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(body: view),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('teams: place and dates, and a team opens its matches',
      (tester) async {
    await show(tester, EventTeamsView(info: info()));
    expect(find.textContaining('Hadera'), findsOneWidget);
    expect(find.textContaining('06/12 – 08/12/2026'), findsOneWidget);
    expect(find.textContaining('Alliance 8'), findsOneWidget);
    await tester.tap(find.text('5928 — Robot 5928'));
    await tester.pumpAndSettle();
    expect(find.byType(EventTeamPage), findsOneWidget);
    // Matches 1, 7 and 11 and two finals.
    expect(find.byType(EventMatchRow), findsNWidgets(5));
    expect(find.text('Playoff match 11'), findsOneWidget);
    expect(find.text('Final 2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rankings: record and Ranking Score, in order', (tester) async {
    await show(tester, EventRankingsView(info: info()), he: true);
    final first = info().rankings!.rows.first;
    expect(find.textContaining('${first.teamNumber} — '), findsOneWidget);
    expect(find.text(first.sortValues.first), findsWidgets);
    expect(find.text('RP ממוצע'), findsOneWidget);
    // The other official numbers, as in the old Official tab.
    expect(find.text('מיון לפי'), findsOneWidget);
    final fuel = info().sorts.firstWhere((s) => s.label == 'Avg Auto Fuel');
    final best = fuel.sorted(info().rankings!.rows);
    for (var i = 1; i < best.length; i++) {
      expect(
          fuel.value(best[i - 1])!, greaterThanOrEqualTo(fuel.value(best[i])!));
    }
    await tester.tap(find.text('מקום רשמי'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('פיול ממוצע באוטונומי').last);
    await tester.pumpAndSettle();
    expect(find.text(fuel.shown(best.first)), findsWidgets);
    expect(find.textContaining('מקום 1 ·'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('playoffs: alliances and the bracket, in Hebrew on a phone',
      (tester) async {
    await show(tester, EventPlayoffsView(info: info()), he: true);
    expect(find.text('בריתות'), findsOneWidget);
    expect(find.text('עץ הפלייאוף'), findsOneWidget);
    expect(find.text('משחק 13'), findsOneWidget);
    expect(find.text('גמר 2'), findsOneWidget);
    expect(find.text('688'), findsOneWidget);
    // Left to right in Hebrew too.
    expect(
      tester.getCenter(find.text('משחק 1')).dx,
      lessThan(tester.getCenter(find.text('משחק 7')).dx),
    );
  });

  const official = [
    {
      'picks': ['frc1690', 'frc2231', 'frc5928']
    },
    {
      'picks': ['frc2630', 'frc4744', 'frc4661']
    },
    {
      'picks': ['frc4590', 'frc2230', 'frc6740']
    },
    {
      'picks': ['frc1574', 'frc3316', 'frc10935']
    },
    {
      'picks': ['frc5951', 'frc5614', 'frc2679']
    },
    {
      'picks': ['frc7039', 'frc2096', 'frc11905']
    },
    {
      'picks': ['frc5990', 'frc5715', 'frc1942']
    },
    {
      'picks': ['frc8223', 'frc7845', 'frc8175']
    },
  ];

  testWidgets('teams: captain, choice 1 and choice 2, in Hebrew',
      (tester) async {
    final event = info(official: official);
    await show(tester, EventTeamsView(info: event), he: true);
    expect(find.textContaining('ברית 1 · קפטן'), findsOneWidget);
    expect(find.textContaining('ברית 1 · בחירה 1'), findsOneWidget);
    expect(find.textContaining('ברית 1 · בחירה 2'), findsOneWidget);
    // The substitute is not on the official list: its alliance, no place.
    final seventh = event.playoffs.allianceWith(10695)!;
    expect(seventh.number, 7);
    expect(seventh.places[10695], isNull);
  });

  test('FTC: the place comes from the role, not from the order', () {
    final alliances = FtcDataService.alliancesFromScout(ftcRows, ftcEvent, 18);
    expect(alliances.first.places, {25041: 0, 16473: 1});
  });

  Future<void> signIn(String role) async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        UserModel(id: 'me', name: 'Me', role: role, teamNumber: 1937).toMap(),
      ),
    });
    await AuthService.instance.restoreSession();
  }

  ScoutingEntry form(String id, int match,
          {String scouter = 'Noa', int team = 1690, String level = 'qm'}) =>
      ScoutingEntry.fromMap({
        'ID': id,
        'uniqueKey': id,
        'competition': '2026isios',
        'scouterId': 's-$scouter',
        'scouterName': scouter,
        'teamNum': team,
        'matchNum': match,
        'matchLevel': level,
        'matchSet': 1,
        'createdAt': '2026-12-07T10:30:00',
      });

  test('forms of a team: ours and the others, once each, in match order', () {
    final list = TeamEventForms.matchForms(
      [form('a', 12), form('b', 3), form('x', 4, team: 2231)],
      [
        form('a', 12, scouter: 'Team 1574'),
        form('c', 1, level: 'sf'),
        form('d', 1)
      ],
      eventId: '2026isios',
      team: 1690,
    );
    expect(list.map((e) => e.id), ['d', 'b', 'a', 'c']);
    expect(list[2].scouterName, 'Noa');
  });

  testWidgets('a team of an alliance shows its forms, and a form opens',
      (tester) async {
    await tester.runAsync(() => signIn(UserRole.strategy));
    addTearDown(() {
      DataRepository.instance.scouting = [];
      DataRepository.instance.superScouting = [];
    });
    DataRepository.instance.scouting = [form('a', 12), form('b', 3)];
    DataRepository.instance.superScouting = [
      SuperScoutingEntry.fromMap(const {
        'ID': 's',
        'uniqueKey': 's',
        'competition': '2026isios',
        'scouterId': 'dana',
        'scouterName': 'Dana',
        'teamNum': 1690,
        'createdAt': '2026-12-07T11:00:00',
      }),
    ];
    await show(tester, EventPlayoffsView(info: info(official: official)));
    await tester.tap(find.text('1690').first);
    await tester.pumpAndSettle();
    expect(find.text('Match forms (2)'), findsOneWidget);
    expect(find.text('Super Scouting (1)'), findsOneWidget);
    expect(find.text('Captain'), findsOneWidget);
    await tester.tap(find.text('Qualification 12'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Qualification 12'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scouters do not see the forms of others', (tester) async {
    await tester.runAsync(() => signIn(UserRole.scouter));
    expect(TeamEventForms.shownFor('2026isios'), isFalse);
    await tester.runAsync(() => signIn(UserRole.leader));
    expect(TeamEventForms.shownFor('2026isios'), isTrue);
    expect(TeamEventForms.shownFor('2627-ILSOM1'), isFalse);
  });
}
