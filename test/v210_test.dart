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
import 'package:frc_scouting_app/services/toa_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/nexus_service.dart';
import 'package:frc_scouting_app/widgets/team_picker.dart';
import 'package:frc_scouting_app/widgets/alliance_text.dart';
import 'package:frc_scouting_app/widgets/ftc_team_badge.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A TOA match row as the toa-proxy sends it.
Map<String, dynamic> toaMatch(
  String key,
  String name, {
  List<(int, int)> stations = const [],
  int red = 0,
  int blue = 0,
  String? started,
}) =>
    {
      'match_key': key,
      'event_key': '2627-ISR-SOM1',
      'match_name': name,
      'scheduled_time': '2026-12-21T08:45:00.000Z',
      'match_start_time': started,
      'red_score': red,
      'blue_score': blue,
      'participants': [
        for (final (station, team) in stations)
          {'station': station, 'team_key': '$team'},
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
  group('V2.1 FTC events from The Orange Alliance', () {
    test('seasons and event keys', () {
      expect(ToaService.seasonKey(2027), '2627');
      expect(ToaService.seasonKey(2026), '2526');
      expect(ToaService.isFtcEventKey('2627-ISR-SOM1'), isTrue);
      expect(ToaService.isFtcEventKey('2627-ISR-CMP'), isTrue);
      expect(ToaService.isFtcEventKey('2026isios'), isFalse);
      expect(ToaService.isFtcEventKey('2027isde1'), isFalse);
      // Opening an event by its key finds its season.
      expect(CurrentEvent.yearOfKey('2627-ISR-SOM1'), 2027);
      expect(CurrentEvent.yearOfKey('2526-ISR-CMP'), 2026);
      expect(CurrentEvent.yearOfKey('2026isios'), 2026);
    });

    test('an event reads like a TBA event', () {
      final event = ToaService.eventFromToa({
        'event_key': '2627-ISR-SOM1',
        'event_name': 'South League Meet #1',
        'city': 'Beer Sheva',
        'country': 'Israel',
        'start_date': '2026-12-21T00:00:00.000Z',
        'end_date': '2026-12-21T00:00:00.000Z',
      });
      expect(event.key, '2627-ISR-SOM1');
      expect(event.label, 'South League Meet #1 — Beer Sheva');
      expect(event.startDate, '2026-12-21');
      expect(event.isOn(DateTime(2026, 12, 21)), isTrue);
    });

    test('championship divisions get their names; "TBD" is no city', () {
      final masada = ToaService.eventFromToa({
        'event_key': '2526-ISR-CMP1',
        'event_name': 'Israel Championship',
        'division_name': 'Masada',
        'city': 'Hadera',
      });
      expect(masada.label, 'Israel Championship · Masada — Hadera');
      final north = ToaService.eventFromToa({
        'event_key': '2627-ISR-NOM1',
        'event_name': 'North League Meet #1',
        'division_name': null,
        'city': 'TBD',
      });
      expect(north.label, 'North League Meet #1');
    });

    test('a qualification match: stations 1x are red, 2x blue', () {
      final match = ToaService.matchFromToa(toaMatch(
        '2627-ISR-SOM1-Q012-1',
        'Quals 12',
        stations: [(22, 33849), (11, 9662), (21, 13452), (12, 11192)],
        red: 175,
        blue: 108,
        started: '2026-12-21T08:56:35.091Z',
      ))!;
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
      final match = ToaService.matchFromToa(toaMatch(
        '2627-ISR-SOM1-Q001-1',
        'Quals 1',
        stations: [(11, 1), (12, 2), (21, 3), (22, 4)],
      ))!;
      expect(match.redScore, isNull);
      expect(match.blueScore, isNull);
      expect(match.playedAt, isNull);
    });

    test('playoff bracket matches and the final', () {
      final bracket = ToaService.matchFromToa(
        toaMatch('2627-ISR-CMP-E301-1', 'Lower Bracket  Round 2 Match 3'),
      )!;
      expect(bracket.matchLevel, 'sf');
      expect(bracket.setNumber, 3);
      expect(bracket.matchNumber, 1);
      // The final bracket is the finals (like FRC's 'f').
      final last = ToaService.matchFromToa(
        toaMatch('2627-ISR-CMP-E601-1', 'Final Bracket  Round 4 Match 6'),
      )!;
      expect(last.matchLevel, 'f');
      expect(ToaService.matchFromToa({'match_key': 'nonsense'}), isNull);
    });

    test('finals are numbered 1, 2, 3 in both TOA formats', () {
      // A championship's finals: "Finals 1/2/3" (E101, E102, E103).
      final champs = ToaService.matchesFromToa([
        toaMatch('2526-ISR-CMP-E103-1', 'Finals 3', red: 374, blue: 421),
        toaMatch('2526-ISR-CMP-E101-1', 'Finals 1', red: 393, blue: 349),
        toaMatch('2526-ISR-CMP-E102-1', 'Finals 2', red: 381, blue: 427),
      ]);
      expect([for (final m in champs) m.title], ['F 1-1', 'F 1-2', 'F 1-3']);
      expect(champs.first.redScore, 393);
      // A qualifier's bracket: matches 1-9, then final matches 10 and 11.
      final bracket = ToaService.matchesFromToa([
        toaMatch('2526-ISR-KSQ1-E1101-1', 'Final Bracket  Round 7 Match 11'),
        toaMatch('2526-ISR-KSQ1-E1001-1', 'Final Bracket  Round 6 Match 10'),
        toaMatch('2526-ISR-KSQ1-E901-1', 'Lower Bracket  Round 5 Match 9'),
        toaMatch('2526-ISR-KSQ1-Q001-1', 'Quals 1'),
      ]);
      expect([for (final m in bracket) m.title],
          ['Qualification 1', 'SF 9-1', 'F 1-1', 'F 1-2']);
      expect(bracket.map((m) => m.key).toSet().length, 4);
    });

    test('surrogates are marked (TOA station_status 0)', () {
      final row = toaMatch('2526-ISR-CMP1-Q009-1', 'Quals 9');
      row['participants'] = [
        {'station': 11, 'team_key': '23422', 'station_status': 0},
        {'station': 12, 'team_key': '24321', 'station_status': 1},
        {'station': 21, 'team_key': '15811', 'station_status': 1},
        {'station': 22, 'team_key': '25041', 'station_status': 0},
      ];
      final match = ToaService.matchFromToa(row)!;
      expect(match.surrogateTeams, [23422, 25041]);
      expect(TbaMatch.fromJson(match.toJson()).surrogateTeams, [23422, 25041]);
    });

    test('rankings read like the TBA ranking table', () {
      final rankings = ToaService.rankingsFromToa([
        {
          'team_key': '13452',
          'rank': 2,
          'wins': 4,
          'losses': 2,
          'ties': 0,
          'played': 6,
          'ranking_points': 3.5,
          'tie_breaker_points': 180.5,
          'highest_qual_score': 282,
          'opr': 143.42026,
        },
        {'team_key': '9662', 'rank': 1, 'wins': 6, 'played': 6},
      ]);
      expect(rankings.sortColumns, ['Ranking Points', 'TBP', 'High Score']);
      expect(rankings.extraColumns, ['OPR']);
      expect(rankings.rows.map((r) => r.teamNumber), [9662, 13452]);
      final btj = rankings.rows.last;
      expect(btj.record, '4-2-0');
      expect(btj.sortValues, ['3.50', '180.50', '282']);
      expect(btj.extraValues, ['143.42']);
      final back = TbaRankings.fromCacheJson(rankings.toJson());
      expect(back.rows.length, 2);
    });

    test('an event team row with its nested team', () {
      final team = ToaService.teamFromToa({
        'team_number': 9662,
        'team_key': '9662',
        'team': {'team_number': 9662, 'team_name_short': 'Apollo'},
      });
      expect(team.number, 9662);
      expect(team.name, 'Apollo');
      expect(team.logoUrl, '');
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

  group('V2.1 FTC offline', () {
    tearDown(() => FtcOfflineBundle.debugSet(null));

    test('never online: events, teams, matches and rankings from the app',
        () async {
      SharedPreferences.setMockInitialValues({});
      FtcOfflineBundle.debugSet({
        'events': {
          '2026': [
            {
              'event_key': '2526-ISR-CMP1',
              'event_name': 'Israel Championship',
              'division_name': 'Masada',
              'city': 'Hadera',
              'start_date': '2026-03-04T00:00:00.000Z',
            },
          ],
        },
        'event_teams': {
          '2526-ISR-CMP1': [
            {
              'team_number': 9662,
              'team': {'team_number': 9662, 'team_name_short': 'Apollo'},
            },
          ],
        },
        'event_matches': {
          '2526-ISR-CMP1': [
            toaMatch('2526-ISR-CMP1-Q001-1', 'Quals 1',
                stations: [(11, 9662), (12, 2), (21, 3), (22, 4)],
                red: 10,
                blue: 5,
                started: '2026-03-04T08:00:00.000Z'),
          ],
        },
        'event_rankings': {
          '2526-ISR-CMP1': [
            {'team_key': '9662', 'rank': 1, 'wins': 1, 'played': 1},
          ],
        },
        'logos': {'9662': 'AAAA'},
      });
      final toa = ToaService.instance;
      final events = await toa.cachedIsraeliEvents(year: 2026);
      expect(events.single.name, 'Israel Championship · Masada');
      expect((await toa.cachedTeams('2526-ISR-CMP1')).single.name, 'Apollo');
      final match = (await toa.cachedMatches('2526-ISR-CMP1')).single;
      expect(match.redTeams, [9662, 2]);
      expect(match.redScore, 10);
      final rankings = await toa.cachedRankings('2526-ISR-CMP1');
      expect(rankings!.rows.single.teamNumber, 9662);
      expect((await FtcOfflineBundle.logos()).keys, ['9662']);
      // A season or event the bundle does not have is simply empty.
      expect(await toa.cachedIsraeliEvents(year: 2027), isEmpty);
    });

    test('the bundled snapshot has both seasons', () {
      final data = json.decode(
        File('assets/offline/toa_snapshot.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final events = data['events'] as Map<String, dynamic>;
      expect((events['2026'] as List).length, greaterThanOrEqualTo(9));
      expect((events['2027'] as List).length, greaterThanOrEqualTo(21));
      final matches = data['event_matches'] as Map<String, dynamic>;
      expect(matches['2526-ISR-CMP1'], isNotEmpty);
    });
  });

  group('V2.1 FTC Nexus', () {
    tearDown(() => FtcOfflineBundle.debugSet(null));

    test('a TOA event maps to its ftc.nexus key by FIRST\'s code', () async {
      FtcOfflineBundle.debugSet({
        'events': {
          '2026': [
            {
              'event_key': '2526-ISR-CMP1',
              'event_code': 'CMP1',
              'first_event_code': 'ILCMPMSDA',
              'event_name': 'Israel Championship',
            },
          ],
        },
      });
      expect(await ToaService.nexusKey('2526-ISR-CMP1'), '2025ilcmpmsda');
      // Not in the bundle: the country and TOA's code.
      expect(await ToaService.nexusKey('2627-ISR-SOM1'), '2026ilsom1');
      expect(await ToaService.nexusKey('2026isde'), isNull);
    });

    test('the real bundle has FIRST\'s codes', () async {
      expect(await ToaService.nexusKey('2627-ISR-CMP'), '2026ilcmp');
      expect(await ToaService.nexusKey('2526-ISR-CMP2'), '2025ilcmpqmrn');
    });

    test('playoffs without robots take them from Nexus', () {
      final toa = ToaService.matchesFromToa([
        toaMatch('2627-ISR-SOM1-E101-1', 'Upper Bracket  Round 1 Match 1',
            red: 120, blue: 80, started: '2026-12-21T12:00:00.000Z'),
        toaMatch('2627-ISR-SOM1-Q001-1', 'Quals 1',
            stations: [(11, 1), (12, 2), (21, 3), (22, 4)]),
      ]);
      final nexus = [
        NexusMatch.fromJson({
          'label': 'Playoff 1',
          'redTeams': ['13452', '12201'],
          'blueTeams': ['9662', '15811'],
        })!
            .toTbaMatch('2627-ISR-SOM1'),
        NexusMatch.fromJson({
          'label': 'Qualification 1',
          'redTeams': ['5', '6'],
          'blueTeams': ['7', '8'],
        })!
            .toTbaMatch('2627-ISR-SOM1'),
      ];
      final merged = ScheduleService.mergeSchedule(toa, nexus);
      expect(merged, hasLength(2));
      final playoff = merged.firstWhere((m) => m.matchLevel == 'sf');
      expect(playoff.redTeams, [13452, 12201]);
      expect(playoff.blueTeams, [9662, 15811]);
      expect(playoff.redScore, 120);
      expect(playoff.key, '2627-ISR-SOM1-E101-1');
      // TOA's own robots win when it has them.
      expect(merged.firstWhere((m) => m.matchLevel == 'qm').redTeams, [1, 2]);
    });
  });
}
