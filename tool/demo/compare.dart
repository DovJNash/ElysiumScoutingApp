// Asks the local copy (the real supabase_setup.sql) and the pretend server of
// the test app the same questions, and shows where the answers differ:
//   node tool/local_server/server.mjs build/web_v23 8870
//   dart run tool/demo/compare.dart
import 'dart:convert';
import 'dart:io';

import 'package:frc_scouting_app/demo/pretend_server.dart';
import 'package:http/http.dart' as http;

const copy = 'http://127.0.0.1:8870';
const ev = '2027iscmp';

/// The form of an answer: names and kinds of values, not the values.
String shape(Object? v, [String at = '']) => switch (v) {
      Map() =>
        (v.keys.toList()..sort()).map((k) => shape(v[k], '$at.$k')).join('\n'),
      List() => v.isEmpty ? '$at[]' : shape(v.first, '$at[]'),
      num() => '$at number',
      null => '$at null',
      _ => '$at ${v.runtimeType == bool ? 'bool' : 'text'}',
    };

/// With the names of a map in order.
Object? sorted(Object? v) => switch (v) {
      Map() => {for (final k in v.keys.toList()..sort()) k: sorted(v[k])},
      List() => v.map(sorted).toList(),
      _ => v,
    };

Future<void> main() async {
  final now = DateTime.now();
  final ours = PretendServer(
    pretendData(),
    firstStart: now,
    start: now,
  );
  final theirs = http.Client();
  var different = 0;

  Future<(int, Object?)> ask(http.Client c, String fn, Map a, String pw) async {
    final r = await c.post(Uri.parse('$copy/rest/v1/rpc/$fn'),
        body: jsonEncode({...a, 'p_password': pw}));
    return (r.statusCode, r.body.isEmpty ? null : jsonDecode(r.body));
  }

  Future<List<Object?>> both(String fn, String who, Map a,
      {bool values = false}) async {
    final asks = {
      fn.startsWith('leader_set_match') ||
              fn.startsWith('leader_clear') ||
              fn.startsWith('leader_event_a') ||
              fn.startsWith('leader_member') ||
              fn.startsWith('leader_team') ||
              fn.startsWith('leader_save_q') ||
              fn.startsWith('leader_delete') ||
              fn.startsWith('leader_update') ||
              fn.startsWith('delete_') ||
              fn == 'create_competition'
          ? 'p_requester_id'
          : 'p_user_id': who,
      ...a,
    };
    final (s1, b1) = await ask(theirs, fn, asks, 'local-test');
    final (s2, b2) = await ask(ours, fn, asks, PretendServer.password);
    // An empty answer without a value is 204 there and "null" here.
    final x = '${s1 == 204 ? 200 : s1} '
        '${values ? jsonEncode(sorted(b1)) : '${b1 is List ? b1.length : ''}\n${shape(b1)}'}';
    final y =
        '$s2 ${values ? jsonEncode(sorted(b2)) : '${b2 is List ? b2.length : ''}\n${shape(b2)}'}';
    if (x == y) {
      print('same       $fn ($who) $s1');
    } else {
      different++;
      final l1 = x.split('\n').toSet(), l2 = y.split('\n').toSet();
      print('DIFFERENT  $fn ($who)\n   there: ${l1.difference(l2).join(' | ')}'
          '\n   here:  ${l2.difference(l1).join(' | ')}');
    }
    return [b1, b2];
  }

  const l = 'p-leader', s = 'p-strategy1', c = 'p-scouter';
  for (final who in [l, s, c]) {
    await both('network_status', who, {'p_competition': ev});
    await both('team_form_settings_get', who, {}, values: true);
    await both('my_match_assignments', who, {});
    await both('match_plans_get', who, {'p_competition': ev});
    await both('scouting_forms_get', who, {'p_after': 0});
    await both('team_pit_alerts', who, {});
    await both('team_scouting_since', who, {'p_since': null});
    await both('team_super_scouting_since', who, {'p_since': null});
    await both('team_pit_scouting', who, {});
    await both('all_teams_scouting_since', who,
        {'p_competition': ev, 'p_since': null});
    await both('team_deleted_forms_since', who, {'p_since': null});
    await both('team_assignment_overview', who, {'p_competition_id': ev});
    await both('leader_team_members', who, {});
    await both('leader_event_assignments', who, {'p_competition_id': ev});
    await both('pick_list_sync', who,
        {'p_competition': ev, 'p_since': null, 'p_changes': []});
  }
  await both('leader_member_match_assignments', l, {'p_assigned_to': c});

  // Sending a form, reading it back, correcting and deleting it.
  final rows = await both('team_scouting_since', l, {'p_since': null});
  final row = {
    ...(rows[1] as List).last as Map,
    'ID': 'mine',
    'uniqueKey': 'mine',
    'scouterId': c,
    'scouterName': 'Demo Scouter',
  }..remove('updated_at');
  final since = DateTime.now().toUtc().toIso8601String();
  await both('submit_scouting', c, {'p_row': row}, values: true);
  await both('submit_scouting', s, {'p_row': row}, values: true);
  await both('team_scouting_since', l, {'p_since': since});
  await both(
      'leader_edit_form',
      l,
      {
        'p_kind': 'match',
        'p_row': {...row, 'notes': 'x'}
      },
      values: true);
  await both('leader_edit_form', c, {'p_kind': 'match', 'p_row': row});
  await both('delete_scouting_record', s, {'p_record_id': 'mine'},
      values: true);
  await both('delete_scouting_record', l, {'p_record_id': 'mine'},
      values: true);
  await both('team_deleted_forms_since', l, {'p_since': since});
  await both(
      'all_teams_deleted_since', l, {'p_competition': ev, 'p_since': since});

  // Strategy.
  await both('pick_list_sync', s, {
    'p_competition': ev,
    'p_since': since,
    'p_changes': [
      {'robot': 1690, 'taken': true},
      {'robot': 254, 'position': 2.5, 'notes': 'new'},
    ],
  });
  final plan = {
    'p_competition': ev,
    'p_match': 'qm37',
    'p_body': {'text': 'a'},
  };
  await both('match_plan_save', s, {...plan, 'p_base': 1});
  await both('match_plan_save', l, {...plan, 'p_base': 1});
  await both('match_plan_save', c, {...plan, 'p_base': 2});

  // Assigning.
  final match = {'match_level': 'qm', 'set_number': 1, 'match_number': 50};
  await both(
      'leader_clear_match_assignments',
      l,
      {
        'p_competition_id': ev,
        'p_matches': [match],
        'p_member_ids': null,
      },
      values: true);
  await both(
      'leader_set_match_assignments',
      l,
      {
        'p_competition_id': ev,
        'p_rows': [
          {...match, 'assigned_to': c, 'team_number': 1690},
          {...match, 'assigned_to': s, 'team_number': 2231, 'kind': 'super'},
        ],
      },
      values: true);
  await both(
      'leader_set_match_assignment',
      l,
      {
        'p_assigned_to': c,
        'p_competition_id': ev,
        for (final e in match.entries) 'p_${e.key}': e.value,
        'p_assigned': false,
        'p_team_number': 1690,
        'p_kind': 'scouting',
      },
      values: true);
  await both('team_assignment_overview', l, {'p_competition_id': ev});
  await both('my_match_assignments', s, {}, values: true);

  // The form editor.
  Map<String, Object?> form(int base, bool own) => {
        'p_body': {
          'program': 'frc',
          'season': 2027,
          'kind': 'match',
          'questions': [
            {'id': 'a', 'type': 'counter'},
          ],
        },
        'p_base': base,
        'p_own_team': own,
      };
  await both('scouting_form_publish', l, form(0, false));
  await both('scouting_form_publish', l, form(0, false));
  await both('scouting_form_publish', l, form(1, false));
  await both('scouting_form_publish', l, form(0, true));
  await both('scouting_form_publish', c, form(0, true));
  await both('scouting_forms_get', c, {'p_after': 0});
  final picture = {'p_data': 'A' * 200, 'p_own_team': true};
  final ids = await both('form_image_put', l, picture);
  print('picture ids: ${ids.map((i) => '$i'.length)}');

  // An own event, pit alerts and the shared network.
  final teams = [for (var i = 1; i <= 12; i++) i];
  await both(
      'create_competition',
      l,
      {
        'p_id': 'practice',
        'p_name': 'Practice',
        'p_team_numbers': teams,
        'p_team_names': {'1': 'One'},
      },
      values: true);
  await both(
      'leader_save_quals',
      l,
      {
        'p_competition_id': 'practice',
        'p_matches': [
          {
            'match_number': 1,
            'red': [1, 2, 3],
            'blue': [4, 5, 6]
          },
        ],
      },
      values: true);
  await both('leader_delete_competition', l, {'p_id': 'practice'},
      values: true);
  final alert = await both('send_pit_alert', c, {
    'p_competition_id': ev,
    'p_match_level': 'qm',
    'p_set_number': 1,
    'p_match_number': 35,
    'p_reported_team': 1690,
  });
  await both('team_pit_alerts', s, {});
  for (final (i, client) in [theirs, ours].indexed) {
    final (_, b) = await ask(
        client,
        'claim_pit_alert',
        {'p_user_id': s, 'p_alert_id': alert[i]},
        i == 0 ? 'local-test' : 'demo');
    print('claim: ${jsonEncode(b)}');
  }
  // What is shared (V3.3), before the question and after each answer.
  Future<void> shared(String who) async {
    await both('network_status', who, {'p_competition': ev});
    for (final kind in ['match', 'super', 'pit']) {
      await both('shared_forms_since', who,
          {'p_competition': ev, 'p_kind': kind, 'p_since': null});
    }
    await both(
        'shared_forms_changes', who, {'p_competition': ev, 'p_since': since});
    await both('shared_plan_get', who, {'p_competition': ev});
  }

  await shared(l);
  await both('team_sharing_answer', c, {'p_shared': true});
  await both('team_sharing_set', l, {'p_shared': true}, values: true);
  await shared(l);
  await both('team_sharing_answer', l, {'p_shared': true}, values: true);
  final admin = {
    'p_competition': ev,
    'p_program': 'frc',
    'p_member_id': l,
    'p_on': true,
  };
  await both('admin_coordinator_set', s, admin);
  await both('admin_coordinator_set', l, admin, values: true);
  await both(
      'admin_coordinators', l, {'p_competition': ev, 'p_program': 'frc'});
  await both('admin_ftc_private_teams', l, {});
  await both(
      'leader_set_event_pool',
      l,
      {
        'p_competition': ev,
        'p_user_ids': [c, 'p-s1']
      },
      values: true);
  await both(
      'coordinator_save_shared_plan',
      l,
      {
        'p_competition': ev,
        'p_clear': ['qm_1_50'],
        'p_rows': [
          {...match, 'assigned_to': c, 'team_number': 1690},
        ],
      },
      values: true);
  await both(
      'leader_save_form_settings',
      l,
      {
        'p_hidden': ['x']
      },
      values: true);
  await both('team_form_settings_get', c, {}, values: true);
  await both('network_status', c, {'p_competition': ev}, values: true);
  await shared(l);
  await shared(s);
  await both('team_assignment_overview', l, {'p_competition_id': ev});
  await both('leader_event_assignments', l, {'p_competition_id': ev});

  // FTC, with an event, people and a plan of its own.
  const ftc = '2627-ILCMP', f = 'f-leader';
  Future<void> ftcAsks(String fn, Map a, {bool values = false}) =>
      both('ftc_$fn', f, a, values: values);
  await ftcAsks('team_scouting_since', {'p_since': null});
  await ftcAsks('leader_team_members', {'p_requester_id': f});
  await ftcAsks('network_status', {'p_competition': ftc});
  await ftcAsks('team_sharing_answer', {'p_shared': true}, values: true);
  await ftcAsks('network_status', {'p_competition': ftc});
  await ftcAsks('shared_forms_since',
      {'p_competition': ftc, 'p_kind': 'match', 'p_since': null});
  await ftcAsks('shared_forms_since',
      {'p_competition': ftc, 'p_kind': 'pit', 'p_since': null});
  await ftcAsks(
      'shared_forms_changes', {'p_competition': ftc, 'p_since': since});
  await both(
      'admin_coordinator_set',
      l,
      {
        'p_competition': ftc,
        'p_program': 'ftc',
        'p_member_id': f,
        'p_on': true,
      },
      values: true);
  await ftcAsks(
      'leader_set_event_pool',
      {
        'p_competition': ftc,
        'p_user_ids': ['f-scouter']
      },
      values: true);
  await ftcAsks(
      'coordinator_save_shared_plan',
      {
        'p_competition': ftc,
        'p_clear': ['qm_1_2'],
        'p_rows': [
          {
            'match_level': 'qm',
            'set_number': 1,
            'match_number': 2,
            'assigned_to': 'f-scouter',
            'team_number': 12016,
          },
        ],
      },
      values: true);
  await ftcAsks('shared_plan_get', {'p_competition': ftc});
  await both('my_match_assignments', c, {});

  // No: everything of the team leaves.
  await both('team_sharing_answer', l, {'p_shared': false}, values: true);
  await shared(l);
  print(different == 0 ? 'ALL THE SAME' : '$different DIFFERENT');
  exit(0);
}
