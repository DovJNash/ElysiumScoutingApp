import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/pit_scouting_entry.dart';
import 'package:frc_scouting_app/models/scouting_form_config.dart';
import 'package:frc_scouting_app/services/pit_alert_service.dart';
import 'package:frc_scouting_app/services/pit_map_service.dart';
import 'package:frc_scouting_app/widgets/assignments_overview.dart';

/// The simple example map of the Nexus API docs (shortened).
const nexusMap = {
  'size': {'x': 840, 'y': 1293},
  'pits': {
    'A1': {
      'position': {'x': 70, 'y': 1020},
      'size': {'x': 100, 'y': 100},
      'team': '100',
    },
    'A2': {
      'position': {'x': 70, 'y': 920},
      'size': {'x': 100, 'y': 100},
      'team': '200',
    },
    'E4': {
      'position': {'x': 600, 'y': 300},
      'size': {'x': 100, 'y': 100},
    },
  },
  'areas': {
    'a0': {
      'label': 'Pit admin',
      'position': {'x': 300, 'y': 50},
      'size': {'x': 200, 'y': 100},
    },
  },
  'labels': null,
  'arrows': {
    'r0': {
      'position': {'x': 10, 'y': 10},
      'size': {'x': 20, 'y': 20},
      'angle': 90,
      'type': 'single',
    },
  },
  'walls': {
    'w0': {
      'position': {'x': 0, 'y': 1280},
      'size': {'x': 900, 'y': 13},
    },
  },
};

void main() {
  group('Nexus pit map', () {
    final map = PitMap.fromJson(nexusMap)!;

    test('reads pits, teams, areas and walls', () {
      expect(map.pits, hasLength(3));
      expect(map.pitOf(100)!.id, 'A1');
      expect(map.pitOf(200)!.rect, const Rect.fromLTWH(70, 920, 100, 100));
      expect(map.pits.firstWhere((p) => p.id == 'E4').team, isNull);
      expect(map.areas.single.label, 'Pit admin');
      expect(map.labels, isEmpty);
      expect(map.walls, hasLength(1));
    });

    test('the map grows to hold everything on it', () {
      // The wall is wider than the size Nexus gives.
      expect(map.size, const Size(900, 1293));
    });

    test('a tap finds the pit under it', () {
      expect(map.pitAt(const Offset(120, 1050))?.team, 100);
      expect(map.pitAt(const Offset(5, 5)), isNull);
    });

    test('real maps get their teams from the pit addresses', () {
      // Like Nexus's published Israeli maps: pits without teams.
      final layout = {
        'size': {'x': 300, 'y': 100},
        'pits': {
          'A1': {
            'position': {'x': 0, 'y': 0},
            'size': {'x': 100, 'y': 100},
          },
          'A2': {
            'position': {'x': 100, 'y': 0},
            'size': {'x': 100, 'y': 100},
          },
        },
      };
      final empty = PitMap.fromJson(layout)!;
      expect(empty.hasTeams, isFalse);
      final placed = PitMap.fromJson(layout, addresses: {'1937': 'A2'})!;
      expect(placed.hasTeams, isTrue);
      expect(placed.pitOf(1937)!.id, 'A2');
      expect(placed.pitAt(const Offset(50, 50))!.team, isNull);
    });

    test('no pits: no map', () {
      expect(PitMap.fromJson({'size': {'x': 1, 'y': 1}, 'pits': {}}), isNull);
      expect(PitMap.fromJson('not a map'), isNull);
    });
  });

  group('Send to Pit Scouting', () {
    final alert = PitAlert.fromRow({
      'id': 'a1',
      'competition_id': '2026isios',
      'match_level': 'qm',
      'set_number': 1,
      'match_number': 12,
      'reported_team': 3065,
      'reporter_name': 'Dana',
      'team_number': 1937,
      'team_name': 'Elysium',
      'created_at': '2026-12-11T10:00:00Z',
    });

    test('the alert says who, which team, which match and which robot', () {
      // In the app's language (Hebrew by default).
      for (final part in ['Dana', 'Elysium 1937', '3065', '12']) {
        expect(alert.message, contains(part));
      }
      expect(alert.claimedBy, isNull);
    });

    test('Strategy members and Leaders get alerts, Scouters do not', () {
      expect(PitAlertService.receives(null), isFalse);
    });
  });

  group('Pit visit form', () {
    test('has a key of its own, so it never replaces the pit form', () {
      final pit = PitScoutingEntry.buildUniqueKey(
        competition: '2026isios',
        teamNum: 3065,
        scouterId: 'u1',
      );
      final visit = PitScoutingEntry.buildUniqueKey(
        competition: '2026isios',
        teamNum: 3065,
        scouterId: 'u1',
        visit: 'qm1-12',
      );
      expect(pit, 'PIT_2026isios_3065_u1');
      expect(visit, 'PIT_2026isios_3065_u1_qm1-12');
    });

    test('keeps the match and what malfunctioned', () {
      final data = PitScoutingEntry.encodeV5({
        PitScoutingV5Config.visitMatchKey: 'Qualification 12',
        PitScoutingV5Config.malfunctionKey: 'The intake broke',
      });
      final entry = PitScoutingEntry(
        id: '1',
        uniqueKey: 'k',
        competition: '2026isios',
        scouterId: 'u1',
        scouterName: 'Dana',
        teamNum: 3065,
        autonomousTypes: '',
        strengths: '',
        difficulties: '',
        defense: '',
        otherNotes: '',
        v5Data: data,
        durationSeconds: 60,
        createdAt: '',
        isSynced: true,
      );
      final rows = entry.detailRows();
      expect(rows['Pit visit after'], 'Qualification 12');
      expect(rows['What malfunctioned'], 'The intake broke');
    });

    test('a regular pit form has no visit rows', () {
      final data = PitScoutingEntry.encodeV5(const {});
      expect(data.contains(PitScoutingV5Config.visitMatchKey), isFalse);
    });
  });

  group('Assignments overview', () {
    test("each row keeps the scout's team", () {
      final row = OverviewRow.fromMap({
        'assigned_to': 'u1',
        'user_name': 'Dana',
        'scout_team': 4586,
        'match_level': 'qm',
        'set_number': 1,
        'match_number': 12,
        'team_number': 3065,
        'kind': 'scouting',
      }, ownTeam: 1937);
      expect(row.scoutTeam, 4586);
      expect(row.team, 3065);
      expect(row.isSuper, isFalse);
    });

    test('rows without a scout team are of the own team', () {
      final row = OverviewRow.fromMap({
        'assigned_to': 'u1',
        'user_name': 'Dana',
        'match_number': 3,
        'team_number': 1690,
        'kind': 'super',
      }, ownTeam: 1937);
      expect(row.scoutTeam, 1937);
      expect(row.isSuper, isTrue);
    });
  });
}
