import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'blob_store.dart';
import 'match_assignment_service.dart';
import 'tba_service.dart';

/// The shared plan of one event (V3.3), as a Leader of a team that shares
/// gets it. People of other teams have a key instead of their account, a
/// first name and a team.
class SharedPlan {
  /// This account makes the plan.
  final bool coordinator;

  /// Everybody who makes it: "Dana, 1690".
  final List<String> coordinators;

  /// The accounts of our team that we give.
  final Set<String> mine;

  /// The assignments, with the columns of the assignments overview.
  final List<Map<String, dynamic>> rows;

  /// For who makes the plan: everybody's scouts, and the matches they have
  /// from their own team.
  final List<TeamMember> people;
  final List<Map<String, dynamic>> busy;

  /// The copy saved on the device (no connection).
  final bool saved;

  const SharedPlan({
    this.coordinator = false,
    this.coordinators = const [],
    this.mine = const {},
    this.rows = const [],
    this.people = const [],
    this.busy = const [],
    this.saved = false,
  });

  static String _person(Object? name, Object? team) => '$name, $team';

  factory SharedPlan.fromJson(Map<String, dynamic> m, {bool saved = false}) {
    List<Map<String, dynamic>> list(String key) => [
          for (final row in m[key] as List? ?? const [])
            Map<String, dynamic>.from(row as Map),
        ];
    return SharedPlan(
      coordinator: m['coordinator'] == true,
      coordinators: [
        for (final c in list('coordinators')) _person(c['name'], c['team']),
      ],
      mine: {for (final id in m['mine'] as List? ?? const []) id.toString()},
      rows: [
        for (final row in list('plan'))
          {...row, 'user_name': _person(row['user_name'], row['scout_team'])},
      ],
      people: [
        for (final p in list('pool'))
          TeamMember(
            id: p['user_id'].toString(),
            name: _person(p['user_name'], p['scout_team']),
            role: p['user_role'].toString(),
          ),
      ],
      busy: list('busy'),
      saved: saved,
    );
  }

  /// For the automatic plan: what is planned, and what stays in any case.
  List<EventAssignment> existing(String event) => [
        for (final row in rows)
          EventAssignment(
            assignedTo: row['assigned_to'].toString(),
            ownTeam: true,
            assignment:
                MatchAssignment.fromMap({...row, 'competition_id': event}),
          ),
        for (final row in busy)
          EventAssignment(
            assignedTo: row['assigned_to'].toString(),
            ownTeam: true,
            fixed: true,
            assignment:
                MatchAssignment.fromMap({...row, 'competition_id': event}),
          ),
      ];
}

/// The assignments that teams make together (V3.3).
class SharedPlanService {
  SharedPlanService._();
  static final instance = SharedPlanService._();

  static const _key = 'shared_plan_v1';

  static String _fn(String name) =>
      (AuthService.instance.currentUser?.isFtc ?? false) ? 'ftc_$name' : name;

  Future<Object?> _rpc(String function, Map<String, dynamic> params) async {
    final account = await AuthService.instance.teamCredentials();
    if (account == null) throw StateError('Log in again.');
    return Supabase.instance.client.rpc(_fn(function), params: {
      'p_user_id': account.userId,
      'p_password': account.password,
      ...params,
    }).timeout(const Duration(seconds: 30));
  }

  /// The plan of [event]. Without a connection, the copy on the device.
  Future<SharedPlan> load(String event) async {
    final who = '${AuthService.instance.currentUser?.id}|$event';
    try {
      final answer = await _rpc('shared_plan_get', {'p_competition': event});
      final map = Map<String, dynamic>.from(answer as Map);
      if (who == '${AuthService.instance.currentUser?.id}|$event') {
        try {
          await BlobStore.instance
              .write(_key, json.encode({'who': who, 'plan': map}));
        } catch (_) {} // Not saved: only not there without a connection.
      }
      return SharedPlan.fromJson(map);
    } on PostgrestException {
      rethrow;
    } catch (_) {
      final text = await BlobStore.instance.read(_key);
      final copy = text == null ? null : json.decode(text) as Map;
      if (copy?['who'] != who) rethrow;
      return SharedPlan.fromJson(
          Map<String, dynamic>.from(copy!['plan'] as Map),
          saved: true);
    }
  }

  /// A Leader: these accounts of the team are given to the plan of [event].
  Future<void> give(String event, Set<String> accounts) =>
      _rpc('leader_set_event_pool', {
        'p_competition': event,
        'p_user_ids': accounts.toList(),
      });

  /// Who makes the plan: [rows] are saved, after everything in the matches
  /// of [clear] is removed. What a scout has from the own team stays. The
  /// answer is how many were saved.
  Future<int> save(
    String event, {
    required List<TbaMatch> clear,
    required List<(TeamMember, MatchAssignment)> rows,
  }) async {
    final saved = await _rpc('coordinator_save_shared_plan', {
      'p_competition': event,
      'p_clear': [
        for (final m in clear)
          MatchAssignment.matchKeyOf(m.matchLevel, m.setNumber, m.matchNumber),
      ],
      'p_rows': [
        for (final (person, a) in rows)
          {
            'assigned_to': person.id,
            'match_level': a.matchLevel,
            'set_number': a.setNumber,
            'match_number': a.matchNumber,
            'team_number': a.teamNumber,
            'kind': a.kind,
          },
      ],
    });
    return (saved as num?)?.toInt() ?? rows.length;
  }

  /// Logging out, and a team that stops sharing.
  Future<void> clear() => BlobStore.instance.delete(_key);
}
