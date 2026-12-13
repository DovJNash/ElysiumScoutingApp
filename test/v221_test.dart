import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/all_teams_data_service.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/local_db_prefs.dart';
import 'package:frc_scouting_app/services/local_db_service.dart';
import 'package:frc_scouting_app/services/network_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('V2.2.1 median per robot per match', () {
    var n = 0;
    ScoutingEntry form({
      int team = 1937,
      int match = 1,
      String level = 'qm',
      int set = 1,
      int fuel = 0,
      int defence = 0,
      int driver = 0,
    }) {
      n++;
      return ScoutingEntry.fromMap({
        'ID': 'f$n',
        'uniqueKey': 'u$n',
        'competition': 'c',
        'scouterId': 's$n',
        'scouterName': 'Scout $n',
        'teamNum': team,
        'matchNum': match,
        'matchLevel': level,
        'matchSet': set,
        'teleopShoot': fuel,
        'doingDefence': defence,
        'driverSkill': driver,
      });
    }

    final competition = CompetitionInfo(
      id: 'c',
      name: 'Event',
      teams: [TeamInfo(number: 1937, name: 'Elysium', logoUrl: '')],
    );

    TeamStandingSummary standing(List<ScoutingEntry> forms) =>
        AnalyticsService.computeTeamStandings(
          competition: competition,
          scoutingEntries: forms,
          superEntries: const [],
        ).single;

    test('one match with three scouts counts once, with the median', () {
      final s = standing([
        form(match: 1, fuel: 10, defence: 4, driver: 6),
        form(match: 1, fuel: 12, defence: 4, driver: 0),
        form(match: 1, fuel: 100, defence: 0, driver: 10),
        form(match: 2, fuel: 20, defence: 0, driver: 4),
      ]);
      expect(s.matchesScouted, 2);
      // Match 1: median of 10, 12, 100 = 12. Match 2: 20.
      expect(s.avgTeleopFuel, 16);
      // Match 1: 2 of 3 played defense -> yes. Match 2: no.
      expect(s.defenseRate, 0.5);
      // Match 1: ratings 3 and 5 (0 = not rated) -> 4. Match 2: 2.
      expect(s.avgDriver, 3);
    });

    test('a careless form cannot move a match much', () {
      final s = standing([
        form(fuel: 10),
        form(fuel: 11),
        form(fuel: 500),
      ]);
      expect(s.avgTeleopFuel, 11);
    });

    test('an even number of forms takes the middle two', () {
      final s = standing([form(fuel: 10), form(fuel: 20)]);
      expect(s.avgTeleopFuel, 15);
    });

    test('the level and set tell matches apart', () {
      final s = standing([
        form(level: 'qm', set: 1, match: 1, fuel: 10),
        form(level: 'sf', set: 1, match: 1, fuel: 20),
        form(level: 'sf', set: 2, match: 1, fuel: 30),
      ]);
      expect(s.matchesScouted, 3);
      expect(s.avgTeleopFuel, 20);
    });
  });

  group('V2.2.1 core match form', () {
    test('only the cycles and the notes can be removed', () {
      final removable = [
        for (final item in FormCatalog.match)
          if (!item.core) item.key,
      ];
      expect(removable, ['match.auto.cycles', 'match.notes']);
      for (final key in FormCatalog.core) {
        expect(FormCatalog.match.any((i) => i.key == key), isTrue, reason: key);
      }
      expect(FormCatalog.superScouting.any((i) => i.core), isFalse);
      expect(FormCatalog.pit.any((i) => i.core), isFalse);
    });

    test('a removed core question is still shown', () {
      FormSettingsService.instance
          .debugSet({'match.auto.ballsShot', 'match.notes'});
      expect(
          FormSettingsService.instance.shows('match.auto.ballsShot'), isTrue);
      expect(FormSettingsService.instance.shows('match.notes'), isFalse);
      expect(FormSettingsService.instance.hidden, {'match.notes'});
      FormSettingsService.instance.debugSet({});
    });
  });

  group('V2.2.1 all teams data changes', () {
    test('a newer form replaces the old one and deleted forms leave', () {
      final into = <String, Map<String, dynamic>>{
        'a': {'ID': 'a', 'uniqueKey': 'k1'},
        'b': {'ID': 'b', 'uniqueKey': 'k2'},
        'c': {'ID': 'c', 'uniqueKey': 'k3'},
      };
      AllTeamsDataService.applyChanges(
        into,
        [
          {'ID': 'a2', 'uniqueKey': 'k1'},
          {'ID': 'd', 'uniqueKey': 'k4'},
        ],
        {'b'},
      );
      expect(into.keys.toSet(), {'a2', 'c', 'd'});
    });

    test('a form sent again with the same ID is updated in place', () {
      final into = <String, Map<String, dynamic>>{
        'a': {'ID': 'a', 'uniqueKey': 'k1', 'teleopShoot': 1},
      };
      AllTeamsDataService.applyChanges(
        into,
        [
          {'ID': 'a', 'uniqueKey': 'k1', 'teleopShoot': 5},
        ],
        const {},
      );
      expect(into.length, 1);
      expect(into['a']!['teleopShoot'], 5);
    });

    test('the newest change is found by time, as the server wrote it', () {
      expect(AllTeamsDataService.newestUpdate(const []), isNull);
      expect(
        AllTeamsDataService.newestUpdate([
          {'updated_at': '2026-12-13T10:00:00.123456+00:00'},
          {'updated_at': '2026-12-13T12:00:00+02:00'}, // 10:00 UTC, older
          {'updated_at': '2026-12-13T10:00:00.5+00:00'},
          {'updated_at': null},
        ]),
        '2026-12-13T10:00:00.5+00:00',
      );
    });
  });

  group('V2.2.1 network status', () {
    test('is read and saved the same way', () {
      final json = {
        'admin': true,
        'coordinator': true,
        'team_forms': 7,
        'forms_needed': 10,
        'data_open': false,
        'scouts_per_team': 3,
        'pool': ['u1', 'u2'],
        'coordinators': [
          {'name': 'Dana', 'team': 1937},
        ],
      };
      final status = NetworkStatus.fromJson(json);
      expect(status.admin, isTrue);
      expect(status.coordinator, isTrue);
      expect(status.teamForms, 7);
      expect(status.formsNeeded, 10);
      expect(status.dataOpen, isFalse);
      expect(status.scoutsPerTeam, 3);
      expect(status.pool, {'u1', 'u2'});
      expect(status.coordinators, [('Dana', 1937)]);
      final again = NetworkStatus.fromJson(
        Map<String, dynamic>.from(
            jsonDecode(jsonEncode(status.toJson())) as Map),
      );
      expect(again.toJson(), status.toJson());
    });

    test('missing fields fall back to safe values', () {
      final status = NetworkStatus.fromJson(const {});
      expect(status.admin, isFalse);
      expect(status.dataOpen, isFalse);
      expect(status.formsNeeded, 10);
      expect(status.scoutsPerTeam, 2);
      expect(status.pool, isEmpty);
      expect(status.coordinators, isEmpty);
    });
  });

  group('V2.2.1 storage', () {
    test('the memory store reads, writes and deletes', () async {
      final store = MemoryBlobStore();
      expect(await store.read('k'), isNull);
      await store.write('k', 'v');
      expect(await store.read('k'), 'v');
      await store.delete('k');
      expect(await store.read('k'), isNull);
    });

    test('website forms move from localStorage to IndexedDB', () async {
      final key = 'frc_local_db_v2_${SupabaseConfig.projectRef}';
      final old = {
        'scouting': [
          {'ID': 'old', 'uniqueKey': 'old-key', 'synced': 1},
        ],
        'superScouting': [],
        'deletions': [],
      };
      SharedPreferences.setMockInitialValues({key: jsonEncode(old)});
      final blobs = MemoryBlobStore();
      final db = PrefsLocalDb(blobs: blobs);
      await db.initialize();
      // The old copy is read.
      final rows = await db.getRows(LocalTable.scouting);
      expect(rows.map((r) => r['ID']), ['old']);

      await db
          .putRow(LocalTable.scouting, {'ID': 'new', 'uniqueKey': 'new-key'});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(key), isFalse);
      final saved = jsonDecode(blobs.values[key]!) as Map;
      expect(
        (saved['scouting'] as List).map((r) => (r as Map)['ID']).toSet(),
        {'old', 'new'},
      );

      // A new start reads IndexedDB.
      final again = PrefsLocalDb(blobs: blobs);
      await again.initialize();
      expect((await again.getRows(LocalTable.scouting)).length, 2);
    });

    test('without IndexedDB (Windows) the forms stay in preferences', () async {
      final key = 'frc_local_db_v2_${SupabaseConfig.projectRef}';
      SharedPreferences.setMockInitialValues({});
      final db = PrefsLocalDb();
      await db.initialize();
      await db.putRow(LocalTable.scouting, {'ID': 'x', 'uniqueKey': 'xk'});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(key), contains('"x"'));
    });
  });
}
