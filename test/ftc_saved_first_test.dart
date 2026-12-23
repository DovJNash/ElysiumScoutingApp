import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/ftc_data_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/offline_bundle.dart';
import 'package:frc_scouting_app/widgets/match_schedule_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _event(String code, String name) => {
      'season': 2026,
      'code': code,
      'name': name,
      'type': 'LeagueMeet',
      'start': '2026-11-0${code.length % 9 + 1}',
      'end': '2026-11-10',
      'country': 'Israel',
    };

Map<String, dynamic> _team(int number) => {'teamNumber': number, 'stats': null};

/// V2.2.5: FTC shows what is saved at once, like FRC, and the two programs'
/// events never mix.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const meet = '2627-ILSOM1';
  final asked = <Map<String, dynamic>>[];

  Future<void> signIn(String program) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'current_frc_user_v3_${SupabaseConfig.projectRef}',
      json.encode(UserModel(
        id: program,
        name: 'Noa',
        role: UserRole.leader,
        teamNumber: program == Program.ftc ? 18735 : 1937,
        program: program,
      ).toMap()),
    );
    await AuthService.instance.restoreSession();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    asked.clear();
    CompetitionRepository.invalidate();
    CurrentEvent.instance.debugSet([], null);
    OfflineBundle.debugSet({
      'teams': [],
      'events': {
        '2027': [
          {
            'key': '2027isde1',
            'name': 'ISR District Event #1',
            'country': 'Israel',
          },
        ],
      },
    });
    FtcOfflineBundle.debugSet({
      'teams': [
        {'number': 18735, 'name': 'RinGoStar'},
      ],
      'events': {
        '2027': [
          _event('ILSOM1', 'South League Meet 1'),
          _event('ILNOM1', 'North League Meet 1'),
        ],
      },
      'event_teams': {
        meet: [_team(18735), _team(15637)],
      },
      'event_matches': {
        meet: [
          {
            'id': 1,
            'level': 'Quals',
            'series': 0,
            'played': true,
            'red': 41,
            'blue': 98,
            'teams': [
              {'team': 18735, 'alliance': 'Red', 'station': 'One'},
              {'team': 15637, 'alliance': 'Blue', 'station': 'One'},
            ],
          },
        ],
      },
    });
  });

  tearDown(() {
    FtcDataService.debugAnswer = null;
    FtcOfflineBundle.debugSet(null);
    OfflineBundle.debugSet(null);
    CompetitionRepository.invalidate();
    CurrentEvent.instance.debugSet([], null);
  });

  test('FTC events that finish loading after the switch stay out of FRC',
      () async {
    await signIn(Program.ftc);
    final server = Completer<Object?>();
    FtcDataService.debugAnswer = (_) => server.future;
    final slow = CompetitionRepository.loadCompetitions(year: 2027);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await signIn(Program.frc);
    server.complete([_event('ILSOM1', 'South League Meet 1')]);
    expect((await slow).map((c) => c.id), [meet]);

    final frc = await CompetitionRepository.loadCompetitions(year: 2027);
    expect(frc.map((c) => c.id), isNot(contains(meet)));
    expect(frc, isNotEmpty);
    await signIn(Program.ftc);
    final ftc = await CompetitionRepository.loadCompetitions(year: 2027);
    expect(ftc.every((c) => FtcDataService.isFtcEventKey(c.id)), isTrue);
  });

  test('the saved FTC events show while the server still thinks', () async {
    await signIn(Program.ftc);
    final server = Completer<Object?>();
    FtcDataService.debugAnswer = (_) => server.future;
    final events = CurrentEvent.instance;
    final load = events.year == 2027 ? events.reload() : events.setYear(2027);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(events.competitions.map((c) => c.id), contains(meet));
    expect(
      events.competitions.firstWhere((c) => c.id == meet).teams,
      hasLength(2),
    );
    expect(events.loading, isTrue);
    server.complete(<Object>[]);
    await load;
  });

  test('the FTC list asks for the events, not for every event\'s teams',
      () async {
    await signIn(Program.ftc);
    FtcDataService.debugAnswer = (body) async {
      asked.add(body);
      return body['kind'] == 'events'
          ? [for (var i = 1; i <= 20; i++) _event('ILM$i', 'Meet $i')]
          : [_team(18735)];
    };
    final list = await CompetitionRepository.loadCompetitions(year: 2027);
    expect(list, hasLength(20));
    expect(asked.where((b) => b['kind'] == 'event_teams'), isEmpty);
  });

  test('choosing an FTC event brings its newest teams', () async {
    await signIn(Program.ftc);
    FtcDataService.debugAnswer = (body) async => switch (body['kind']) {
          'events' => [_event('ILSOM1', 'South League Meet 1')],
          'event_teams' => [_team(18735), _team(15637), _team(12016)],
          _ => <Object>[],
        };
    final events = CurrentEvent.instance;
    await (events.year == 2027 ? events.reload() : events.setYear(2027));
    await events.select(events.competitions.first);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(events.competition!.teams, hasLength(3));
  });

  test('the same question at the same time is asked once', () async {
    await signIn(Program.ftc);
    FtcDataService.debugAnswer = (body) async {
      asked.add(body);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return [_team(18735)];
    };
    final ftc = FtcDataService.instance;
    await (
      ftc.teamsAtEvent(meet),
      ftc.rankingsAtEvent(meet),
      ftc.numbersAtEvent(meet),
    ).wait;
    expect(asked.where((b) => b['kind'] == 'event_teams'), hasLength(1));
  });

  testWidgets('the saved matches show while the server still thinks',
      (tester) async {
    await tester.runAsync(() => signIn(Program.ftc));
    FtcDataService.debugAnswer = (_) => Completer<Object?>().future;
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: MatchSchedulePage(
          competition: CompetitionInfo(id: meet, name: 'Meet', teams: []),
        ),
      ),
    ));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(find.textContaining('18735'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });
}
