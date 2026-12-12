import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/ftc_home_screen.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/services/ftc_data_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/nexus_service.dart';
import 'package:frc_scouting_app/widgets/team_picker.dart';
import 'package:frc_scouting_app/widgets/alliance_text.dart';
import 'package:frc_scouting_app/widgets/ftc_team_badge.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A match as ftcscout-proxy sends it. [teams]: (team, alliance, station).
Map<String, dynamic> scoutMatch(
  int id, {
  String level = 'Quals',
  int series = 0,
  List<(int, String, String)> teams = const [],
  int? red,
  int? blue,
  bool played = false,
  List<int> surrogates = const [],
}) =>
    {
      'id': id,
      'level': level,
      'series': series,
      'played': played,
      'scheduled': '2026-12-21T08:45:00.000Z',
      'started': played ? '2026-12-21T08:56:35.091Z' : null,
      'red': red,
      'blue': blue,
      'teams': [
        for (final (team, alliance, station) in teams)
          {
            'team': team,
            'alliance': alliance,
            'station': station,
            'surrogate': surrogates.contains(team),
            'noShow': false,
          },
      ],
    };

Future<void> signIn(UserModel user) async {
  SharedPreferences.setMockInitialValues({
    'current_frc_user_v3_${SupabaseConfig.projectRef}':
        json.encode(user.toMap()),
  });
  await AuthService.instance.restoreSession();
  await LocaleService.instance.setLocale(const Locale('en'));
}

const ftcLeader = UserModel(
  id: 'ftc-l',
  name: 'Lior',
  role: UserRole.leader,
  teamNumber: 13452,
  teamName: 'BTJ',
  program: Program.ftc,
);

const ftcScouter = UserModel(
  id: 'ftc-s',
  name: 'Noa',
  role: UserRole.scouter,
  teamNumber: 13452,
  teamName: 'BTJ',
  program: Program.ftc,
);

const frcScouter = UserModel(
  id: 'frc-s',
  name: 'Dana',
  role: UserRole.scouter,
  teamNumber: 1937,
  teamName: 'Elysium',
);

void main() {
  group('V2.2 FTC events from FTCScout', () {
    test('seasons and event keys', () {
      expect(FtcDataService.seasonKey(2027), '2627');
      expect(FtcDataService.seasonKey(2026), '2526');
      expect(FtcDataService.eventKey(2026, 'ilsom1'), '2627-ILSOM1');
      expect(FtcDataService.isFtcEventKey('2627-ILSOM1'), isTrue);
      expect(FtcDataService.isFtcEventKey('2526-ILCMPMSDA'), isTrue);
      expect(FtcDataService.isFtcEventKey('2026isios'), isFalse);
      expect(FtcDataService.isFtcEventKey('2027isde1'), isFalse);
      final id = FtcDataService.parseEventKey('2526-ILCMPMSDA')!;
      expect(id.season, 2025);
      expect(id.code, 'ILCMPMSDA');
      // Opening an event by its key finds its season.
      expect(CurrentEvent.yearOfKey('2627-ILSOM1'), 2027);
      expect(CurrentEvent.yearOfKey('2526-ILCMP'), 2026);
      expect(CurrentEvent.yearOfKey('2026isios'), 2026);
    });

    test('an event reads like a TBA event', () {
      final event = FtcDataService.eventFromScout({
        'season': 2026,
        'code': 'ILSOM1',
        'name': 'South League Meet #1',
        'type': 'LeagueMeet',
        'city': 'Sderot',
        'country': 'Israel',
        'start': '2026-12-21',
        'end': '2026-12-21',
      })!;
      expect(event.key, '2627-ILSOM1');
      expect(event.label, 'South League Meet #1 — Sderot');
      expect(event.startDate, '2026-12-21');
      expect(event.isOn(DateTime(2026, 12, 21)), isTrue);
    });

    test('the kickoff is left out; "TBD" is no city; sorted by date', () {
      final events = FtcDataService.eventsFromScout([
        {
          'season': 2026,
          'code': 'ILNOM1',
          'name': 'North League Meet #1',
          'type': 'LeagueMeet',
          'city': 'TBD',
          'start': '2026-12-23',
        },
        {
          'season': 2026,
          'code': 'ILBYKO',
          'name': 'Israel Kickoff',
          'type': 'Kickoff',
          'start': '2026-09-15',
        },
        {
          'season': 2026,
          'code': 'ILSOM1',
          'name': 'South League Meet #1',
          'type': 'LeagueMeet',
          'start': '2026-12-21',
        },
      ]);
      expect([for (final e in events) e.key], ['2627-ILSOM1', '2627-ILNOM1']);
      expect(events.last.label, 'North League Meet #1');
    });

    test('a qualification match: red and blue by station', () {
      final match = FtcDataService.matchFromScout(
        scoutMatch(12,
            teams: [
              (33849, 'Blue', 'Two'),
              (9662, 'Red', 'One'),
              (13452, 'Blue', 'One'),
              (11192, 'Red', 'Two'),
            ],
            red: 175,
            blue: 108,
            played: true),
        '2627-ILSOM1',
      )!;
      expect(match.key, '2627-ILSOM1_qm12');
      expect(match.matchLevel, 'qm');
      expect(match.matchNumber, 12);
      expect(match.setNumber, 1);
      expect(match.redTeams, [9662, 11192]);
      expect(match.blueTeams, [13452, 33849]);
      expect(match.redScore, 175);
      expect(match.blueScore, 108);
      expect(match.playedAt, isNotNull);
      // Saved and read back the same (the offline copy).
      final back = TbaMatch.fromJson(match.toJson());
      expect(back.redTeams, match.redTeams);
      expect(back.blueTeams, match.blueTeams);
      expect(back.matchNumber, 12);
    });

    test('a match not played yet has no score', () {
      final match = FtcDataService.matchFromScout(
        scoutMatch(1, red: 0, blue: 0),
        '2627-ILSOM1',
      )!;
      expect(match.redScore, isNull);
      expect(match.blueScore, isNull);
      expect(match.playedAt, isNull);
    });

    test('bracket matches (with their teams) and the finals', () {
      final matches = FtcDataService.matchesFromScout([
        scoutMatch(20002, level: 'Finals', red: 381, blue: 427, played: true),
        scoutMatch(20001, level: 'Finals', red: 393, blue: 349, played: true),
        scoutMatch(23001,
            level: 'DoubleElim',
            series: 3,
            teams: [
              (32573, 'Red', 'One'),
              (25037, 'Red', 'Two'),
              (9662, 'Blue', 'One'),
              (15811, 'Blue', 'Two'),
            ],
            red: 80,
            blue: 114,
            played: true),
        scoutMatch(1),
        scoutMatch(5, level: 'Unknown'),
      ], '2526-ILCMPMSDA');
      expect([for (final m in matches) m.title],
          ['Qualification 1', 'SF 3-1', 'F 1-1', 'F 1-2']);
      final bracket = matches[1];
      expect(bracket.key, '2526-ILCMPMSDA_sf3m1');
      expect(bracket.redTeams, [32573, 25037]);
      expect(bracket.blueTeams, [9662, 15811]);
      expect(matches[2].redScore, 393);
    });

    test('surrogates are marked', () {
      final match = FtcDataService.matchFromScout(
        scoutMatch(9, teams: [
          (23422, 'Red', 'One'),
          (24321, 'Red', 'Two'),
          (15811, 'Blue', 'One'),
          (25041, 'Blue', 'Two'),
        ], surrogates: [
          23422,
          25041
        ]),
        '2526-ILCMPMSDA',
      )!;
      expect(match.surrogateTeams, [23422, 25041]);
      expect(TbaMatch.fromJson(match.toJson()).surrogateTeams, [23422, 25041]);
    });

    test('rankings read like the TBA ranking table', () {
      final rankings = FtcDataService.rankingsFromScout([
        {
          'teamNumber': 13452,
          'stats': {
            'rank': 2,
            'rp': 3.5,
            'tb1': 180.5,
            'tb2': 14,
            'wins': 4,
            'losses': 2,
            'ties': 0,
            'dqs': 0,
            'played': 6,
            'opr': 143.42026,
          },
        },
        {
          'teamNumber': 9662,
          'stats': {'rank': 1, 'wins': 6, 'played': 6},
        },
        {'teamNumber': 11635, 'stats': null},
      ]);
      expect(rankings.sortColumns, ['Ranking Score', 'TB1', 'TB2']);
      expect(rankings.extraColumns, ['OPR']);
      expect(rankings.rows.map((r) => r.teamNumber), [9662, 13452]);
      final btj = rankings.rows.last;
      expect(btj.record, '4-2-0');
      expect(btj.sortValues, ['3.50', '180.50', '14']);
      expect(btj.extraValues, ['143.42']);
      final back = TbaRankings.fromCacheJson(rankings.toJson());
      expect(back.rows.length, 2);
    });

    test('event teams get their names; a division keeps the teams that played',
        () {
      const names = {
        9662: FtcTeam(number: 9662, name: 'Apollo'),
        13452: FtcTeam(number: 13452, name: 'BTJ'),
      };
      final before = FtcDataService.teamsFromScout([
        {'teamNumber': 13452, 'stats': null},
        {'teamNumber': 9662, 'stats': null},
        {'teamNumber': 5, 'stats': null},
      ], names);
      expect([for (final t in before) t.number], [5, 9662, 13452]);
      expect(before[1].name, 'Apollo');
      expect(before.first.name, 'Team 5');
      expect(before.first.logoUrl, '');
      final after = FtcDataService.teamsFromScout([
        {
          'teamNumber': 13452,
          'stats': {'rank': 1}
        },
        {'teamNumber': 9662, 'stats': null},
      ], names);
      expect([for (final t in after) t.number], [13452]);
    });

    test('a team as FTCScout sends it', () {
      final team = FtcTeam.fromScout(const {
        'number': 13452,
        'name': 'BTJ',
        'city': 'Jerusalem',
      });
      expect(team.number, 13452);
      expect(team.name, 'BTJ');
      expect(FtcTeam.fromScout(const {'number': 7}).name, 'Team 7');
    });
  });

  group('V2.1 FTC screens', () {
    testWidgets('the Scout tab: coming soon, the account and the forms',
        (tester) async {
      await signIn(ftcLeader);
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: FtcComingSoonPage(showForms: true)),
      ));
      expect(find.text('Coming soon'), findsWidgets);
      expect(find.text('Match scouting'), findsOneWidget);
      expect(find.text('Pit scouting'), findsOneWidget);
      expect(find.text('Super Scouting'), findsOneWidget);
      expect(find.textContaining('Leader tools'), findsOneWidget);
    });

    testWidgets('a match without robots says so, not a lone "vs"',
        (tester) async {
      await signIn(ftcLeader);
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: AllianceText(red: [], blue: [])),
      ));
      expect(find.text('Teams not listed'), findsOneWidget);
      expect(find.textContaining('vs'), findsNothing);
    });

    testWidgets('the other tabs say what will be there', (tester) async {
      await signIn(ftcScouter);
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body:
              FtcComingSoonPage(message: 'The forms you send will show here.'),
        ),
      ));
      expect(find.text('The forms you send will show here.'), findsOneWidget);
      expect(find.text('Match scouting'), findsNothing);
    });

    testWidgets('FTC teams show the FTC badge, FRC teams their avatar',
        (tester) async {
      const team = TeamInfo(number: 13452, name: 'BTJ', logoUrl: '');
      await signIn(ftcScouter);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TeamLogo(team: team))),
      );
      expect(find.byType(FtcTeamBadge), findsOneWidget);

      await signIn(frcScouter);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TeamLogo(team: team))),
      );
      expect(find.byType(FtcTeamBadge), findsNothing);
    });

    test('Hebrew for the new FTC wording', () async {
      SharedPreferences.setMockInitialValues({});
      final he = LocaleService.instance;
      final before = he.locale;
      await he.setLocale(const Locale('he'));
      try {
        for (final text in [
          'Teams not published yet',
          'Access codes of team',
          'No events are available for this season yet.',
          'The forms you send will show here.',
          'Until then, the event and its schedule already work.',
          'Super Scouting goes to Leaders. They can also be match scouts.',
          'The Scouter and Leader codes must be different',
          'Teams not listed',
        ]) {
          expect(he.text(text), isNot(text), reason: text);
        }
        expect(
          he.text('Not enough people for 1 + 1 on all 4 robots (8 people, 4 '
              'of them Leaders). Here: 5 people, 2 of them Leaders.'),
          contains('כאן: 5 אנשים, 2 מהם'),
        );
      } finally {
        await he.setLocale(before);
      }
    });
  });

  group('V2.2 FTC offline', () {
    tearDown(() => FtcOfflineBundle.debugSet(null));

    test('never online: events, teams, matches and rankings from the app',
        () async {
      SharedPreferences.setMockInitialValues({});
      FtcOfflineBundle.debugSet({
        'teams': [
          {'number': 9662, 'name': 'Apollo', 'city': 'Misgav'},
        ],
        'events': {
          '2026': [
            {
              'season': 2025,
              'code': 'ILCMPMSDA',
              'name': 'Israel Championship - Masada Division',
              'type': 'Championship',
              'city': 'Hadera',
              'start': '2026-07-09',
            },
          ],
        },
        'event_teams': {
          '2526-ILCMPMSDA': [
            {
              'teamNumber': 9662,
              'stats': {'rank': 1, 'rp': 3, 'wins': 1, 'played': 1},
            },
          ],
        },
        'event_matches': {
          '2526-ILCMPMSDA': [
            scoutMatch(1,
                teams: [
                  (9662, 'Red', 'One'),
                  (2, 'Red', 'Two'),
                  (3, 'Blue', 'One'),
                  (4, 'Blue', 'Two'),
                ],
                red: 10,
                blue: 5,
                played: true),
          ],
        },
        'logos': {'9662': 'AAAA'},
      });
      final ftc = FtcDataService.instance;
      final events = await ftc.cachedIsraeliEvents(year: 2026);
      expect(events.single.key, '2526-ILCMPMSDA');
      expect(events.single.name, 'Israel Championship - Masada Division');
      expect((await ftc.cachedTeams('2526-ILCMPMSDA')).single.name, 'Apollo');
      final match = (await ftc.cachedMatches('2526-ILCMPMSDA')).single;
      expect(match.redTeams, [9662, 2]);
      expect(match.redScore, 10);
      final rankings = await ftc.cachedRankings('2526-ILCMPMSDA');
      expect(rankings!.rows.single.teamNumber, 9662);
      expect((await FtcOfflineBundle.logos()).keys, ['9662']);
      // A season or event the bundle does not have is simply empty.
      expect(await ftc.cachedIsraeliEvents(year: 2027), isEmpty);
      expect(await ftc.cachedRankings('2627-ILSOM1'), isNull);
    });

    test('the bundled snapshot has both seasons, with playoff teams', () {
      final data = json.decode(
        File('assets/offline/ftc_snapshot.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      expect((data['teams'] as List).length, greaterThanOrEqualTo(100));
      final events = data['events'] as Map<String, dynamic>;
      expect((events['2026'] as List).length, greaterThanOrEqualTo(9));
      expect((events['2027'] as List).length, greaterThanOrEqualTo(21));
      final matches = FtcDataService.matchesFromScout([
        for (final row in (data['event_matches']
            as Map<String, dynamic>)['2526-ILCMPMSDA'] as List)
          Map<String, dynamic>.from(row as Map),
      ], '2526-ILCMPMSDA');
      final playoffs = matches.where((m) => m.matchLevel != 'qm').toList();
      expect(playoffs, isNotEmpty);
      expect(playoffs.every((m) => m.redTeams.isNotEmpty), isTrue);
    });
  });

  group('V2.1 FTC Nexus', () {
    test('an FTC event maps to its ftc.nexus key', () {
      expect(FtcDataService.nexusKey('2526-ILCMPMSDA'), '2025ilcmpmsda');
      expect(FtcDataService.nexusKey('2627-ILSOM1'), '2026ilsom1');
      expect(FtcDataService.nexusKey('2026isde'), isNull);
    });

    test('matches without robots take them from Nexus', () {
      final ftc = FtcDataService.matchesFromScout([
        scoutMatch(21001,
            level: 'DoubleElim', series: 1, red: 120, blue: 80, played: true),
        scoutMatch(1, teams: [
          (1, 'Red', 'One'),
          (2, 'Red', 'Two'),
          (3, 'Blue', 'One'),
          (4, 'Blue', 'Two'),
        ]),
      ], '2627-ILSOM1');
      final nexus = [
        NexusMatch.fromJson({
          'label': 'Playoff 1',
          'redTeams': ['13452', '12201'],
          'blueTeams': ['9662', '15811'],
        })!
            .toTbaMatch('2627-ILSOM1'),
        NexusMatch.fromJson({
          'label': 'Qualification 1',
          'redTeams': ['5', '6'],
          'blueTeams': ['7', '8'],
        })!
            .toTbaMatch('2627-ILSOM1'),
      ];
      final merged = ScheduleService.mergeSchedule(ftc, nexus);
      expect(merged, hasLength(2));
      final playoff = merged.firstWhere((m) => m.matchLevel == 'sf');
      expect(playoff.redTeams, [13452, 12201]);
      expect(playoff.blueTeams, [9662, 15811]);
      expect(playoff.redScore, 120);
      expect(playoff.key, '2627-ILSOM1_sf1m1');
      // FTCScout's own robots win when it has them.
      expect(merged.firstWhere((m) => m.matchLevel == 'qm').redTeams, [1, 2]);
    });
  });
}
