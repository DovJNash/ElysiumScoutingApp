import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/scouting_v4.dart';
import 'package:frc_scouting_app/models/super_scouting_v5.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/network_gate.dart';
import 'package:frc_scouting_app/services/offline_bundle.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/auto_direction_text_field.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('V1.4.7 offline', () {
    setUp(NetworkGate.reset);

    test('after a failed request the next ones fail at once', () async {
      var calls = 0;
      final client = OfflineAwareClient(MockClient((_) async {
        calls++;
        throw const SocketException('Failed host lookup');
      }));
      final url = Uri.parse('https://example.com');
      await expectLater(client.get(url), throwsA(isA<Exception>()));
      expect(NetworkGate.isOffline, isTrue);
      await expectLater(client.get(url), throwsA(isA<OfflineException>()));
      expect(calls, 1, reason: 'the second request never went out');
      // Something the user asked for (logging in) still tries the network.
      await expectLater(
        NetworkGate.tryNow(() => client.get(url)),
        throwsA(isA<Exception>()),
      );
      expect(calls, 2);
    });

    test('an answer from the server opens the gate again', () async {
      final client =
          OfflineAwareClient(MockClient((_) async => http.Response('[]', 200)));
      NetworkGate.reportFailure();
      expect(NetworkGate.isOffline, isTrue);
      NetworkGate.setNetworkAvailable(true); // the connection came back
      final response = await client.get(Uri.parse('https://example.com'));
      expect(response.statusCode, 200);
      expect(NetworkGate.isOffline, isFalse);
    });

    test('no network at all: requests fail at once, even when asked',
        () async {
      final client =
          OfflineAwareClient(MockClient((_) async => http.Response('[]', 200)));
      NetworkGate.setNetworkAvailable(false);
      await expectLater(
        NetworkGate.tryNow(() => client.get(Uri.parse('https://example.com'))),
        throwsA(isA<OfflineException>()),
      );
      expect(NetworkGate.isNetworkError(OfflineException()), isTrue);
    });

    test('the bundled TBA data has events, teams and schedules', () async {
      SharedPreferences.setMockInitialValues({});
      OfflineBundle.debugSet(null);
      final raw = File('assets/offline/tba_snapshot.json').readAsStringSync();
      final data = Map<String, dynamic>.from(json.decode(raw) as Map);
      // Last season is not in the app since V3.2: a few rows of it.
      (data['events'] as Map)['2026'] = [
        {'key': '2026isde1', 'name': 'ISR District Event #1'},
        {'key': '2026iscmp', 'name': 'FIRST Israel District Championship'},
        {'key': '2026isios', 'name': 'FIRST Israel Off Season'},
      ];
      data['rosters'] = {
        '2026isios': [1937, 5990, 7039],
      };
      data['matches'] = {
        '2026isios': [
          [
            'qm',
            1,
            1,
            [5990, 7039, 2096],
            [8175, 10935, 3316]
          ],
        ],
        '2026iscmp': [
          [
            'sf',
            10,
            1,
            [1, 2, 3],
            [4, 5, 6]
          ],
        ],
      };
      OfflineBundle.debugSet(data);
      final tba = TbaService.instance;
      final events2026 = await tba.cachedIsraeliEvents(year: 2026);
      expect(events2026.map((e) => e.key), contains('2026isios'));
      final district = await tba.cachedIsraeliDistrictEvents(year: 2026);
      expect(district.map((e) => e.key), isNot(contains('2026isios')));
      expect((await tba.cachedIsraeliEvents(year: 2027)), isNotEmpty);

      final teams = await tba.cachedIsraeliTeams();
      expect(teams.firstWhere((t) => t.number == 1937).name, 'Elysium');

      final roster = await tba.cachedTeams('2026isios');
      expect(roster.length, 3);
      // An event whose teams are not known yet lists every Israeli team.
      expect((await tba.cachedTeams('2027isde1')).length, teams.length);
      expect(await tba.cachedTeams('2025xyz'), isEmpty);

      final matches = await tba.cachedMatches('2026isios');
      expect(matches.length, 1);
      final q1 = matches.firstWhere((m) => m.key == '2026isios_qm1');
      expect(q1.matchLevel, 'qm');
      expect(q1.matchNumber, 1);
      expect(q1.redTeams, [5990, 7039, 2096]);
      expect(q1.blueTeams, [8175, 10935, 3316]);
      expect(q1.redScore, isNull);
      final sf = (await tba.cachedMatches('2026iscmp'))
          .firstWhere((m) => m.key == '2026iscmp_sf10m1');
      expect((sf.matchLevel, sf.setNumber, sf.matchNumber), ('sf', 10, 1));

      // A copy saved on the device wins over the bundle.
      SharedPreferences.setMockInitialValues({
        'tba_teams_2026isios': json.encode([
          {'key': 'frc1937', 'nickname': 'Elysium'},
        ]),
      });
      expect((await tba.cachedTeams('2026isios')).length, 1);
    });
  });

  group('V1.4.7 match form', () {
    test('one Teleop step keeps the totals of the older columns', () {
      final active = TeleopPhaseV4(active: true)
        ..scored = true
        ..ballsShot = 30
        ..facedDefense = true
        ..defenseHandling = 4;
      final inactive = TeleopPhaseV4(active: false)
        ..actions = ['Delivery', 'Defense']
        ..ballsDelivered = 12
        ..defenseEffectiveness = 2;
      final form = ScoutingV4Data.combined(
        startZone: 'Hub',
        auto: AutoV4(),
        active: active,
        inactive: inactive,
        endgame: EndgameV4()
          ..shot = true
          ..ballsShot = 5,
        driverSkill: 4,
      );
      final copy = ScoutingV4Data.tryDecode(form.encode())!;
      expect(copy.combinedTeleop, isTrue);
      expect(copy.driverSkill, 4);
      expect(copy.driverSkillOutOf10, 8);
      expect(copy.teleopBallsShot, 35);
      expect(copy.teleopBallsDelivered, 12);
      expect(copy.playedDefense, isTrue);
      expect(copy.defenseRating, 2);
      expect(copy.defenseResilience, 4);
      final rows = copy.detailRows((s) => s);
      expect(rows['Teleop · Hub active · Balls shot'], '30');
      expect(rows['Teleop · Hub inactive · Balls delivered'], '12');
      expect(rows.containsKey('Teleop order'), isFalse);
      expect(rows['Driver skill'], startsWith('4/5'));
    });

    test('older forms keep their shifts and have no driver rating', () {
      final old = ScoutingV4Data(
        startZone: 'Hub',
        auto: AutoV4(),
        phases: [TeleopPhaseV4(active: true), TeleopPhaseV4(active: false)],
        endgame: EndgameV4(),
      );
      final copy = ScoutingV4Data.tryDecode(old.encode())!;
      expect(copy.combinedTeleop, isFalse);
      expect(copy.driverSkill, 0);
      expect(copy.detailRows((s) => s).containsKey('Teleop order'), isTrue);
    });

    test('Hebrew has the V1.4.7 wording', () async {
      SharedPreferences.setMockInitialValues({'elysium_locale': 'he'});
      await LocaleService.instance.initialize();
      final t = LocaleService.instance.text;
      expect(t('General notes'), 'הערות כלליות');
      expect(t('How well was the robot driven?'), isNot('How well was the robot driven?'));
      expect(t('Teleop · Hub active · Balls shot'), startsWith('Teleop'));
    });
  });

  group('V1.4.7 Super Scouting', () {
    test('general notes are saved, shown and copied to a text column', () {
      final form = SuperV5Data()..generalNotes = '  Great driver, weak climb ';
      final copy = SuperV5Data.tryDecode(form.encode())!;
      expect(copy.generalNotes, 'Great driver, weak climb');
      expect(copy.legacyColumns()['DriverTechnique'], 'Great driver, weak climb');
    });
  });

  group('V1.4.7 text boxes', () {
    test('direction follows the first letter typed', () {
      expect(textDirectionOf(''), isNull);
      expect(textDirectionOf('12, 3'), isNull);
      expect(textDirectionOf('MK4i, 2 motors.'), TextDirection.ltr);
      expect(textDirectionOf('סוורב MK4i'), TextDirection.rtl);
      expect(textDirectionOf('4 מנועים'), TextDirection.rtl);
    });

    testWidgets('an English answer in the Hebrew app is left-to-right',
        (tester) async {
      final controller = TextEditingController();
      await tester.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Material(child: AutoDirectionTextField(controller: controller)),
        ),
      ));
      TextField field() => tester.widget<TextField>(find.byType(TextField));
      expect(field().textDirection, isNull);
      await tester.enterText(find.byType(TextField), 'MK4i, 2 motors.');
      await tester.pump();
      expect(field().textDirection, TextDirection.ltr);
      // Notes from before V3.2 can still be in Hebrew.
      controller.text = 'שני מנועים';
      await tester.pump();
      expect(field().textDirection, TextDirection.rtl);
    });
  });
}
