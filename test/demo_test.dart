import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/demo/pretend_server.dart';
import 'package:http/http.dart' as http;

/// The pretend server of the test app (lib/demo). tool/demo/compare.dart
/// compares its answers with the real database functions.
void main() {
  final data = pretendData();
  final day = DateTime.utc(2026, 12, 25, 10);

  Future<dynamic> ask(http.Client server, String path, Map body) async {
    final r = await server.post(Uri.parse('https://demo.invalid$path'),
        body: jsonEncode(body));
    return jsonDecode(r.body);
  }

  Future<dynamic> rpc(http.Client server, String who, String fn, [Map? args]) =>
      ask(server, '/rest/v1/rpc/$fn', {
        'p_user_id': who,
        'p_password': PretendServer.password,
        ...?args,
      });
  Future<List> matches(http.Client server) async => await ask(
      server,
      '/functions/v1/tba-proxy',
      {'path': '/event/2027iscmp/matches/simple'}) as List;
  final all = {'p_since': null};

  test('our next match is 12 minutes after the start', () async {
    final server =
        PretendServer(data, firstStart: day, start: day, clock: () => day);
    final list = await matches(server);
    final next = list
        .singleWhere((m) => m['comp_level'] == 'qm' && m['match_number'] == 37);
    expect(next['time'] * 1000,
        day.add(const Duration(minutes: 12)).millisecondsSinceEpoch);
    expect(next['actual_time'], isNull);
    expect(next['alliances']['red']['score'], -1);
    expect(list.where((m) => m['comp_level'] != 'qm'), isEmpty);
  });

  test('the forms of the others come when their match is over', () async {
    var now = day;
    final server =
        PretendServer(data, firstStart: day, start: day, clock: () => now);
    final List before =
        await rpc(server, 'p-leader', 'team_scouting_since', all);
    expect(before.where((f) => (f['matchNum'] as num) >= 36), isEmpty);
    now = day.add(const Duration(minutes: 20));
    final List after =
        await rpc(server, 'p-leader', 'team_scouting_since', all);
    expect(after.where((f) => f['matchNum'] == 36), isNotEmpty);
    expect(after.length, greaterThan(before.length));
    final won = (await matches(server))
        .singleWhere((m) => m['comp_level'] == 'qm' && m['match_number'] == 36);
    expect(won['alliances']['red']['score'], greaterThanOrEqualTo(0));
  });

  test('what was sent is still there after a restart', () async {
    var saved = '[]';
    PretendServer open(DateTime start) => PretendServer(data,
        firstStart: day,
        start: start,
        clock: () => start.add(const Duration(minutes: 1)),
        log: [
          for (final e in jsonDecode(saved) as List)
            Map<String, dynamic>.from(e as Map),
        ],
        onLog: (log) => saved = jsonEncode(log));

    final first = open(day);
    final form = Map<String, dynamic>.from(
        (await rpc(first, 'p-scouter', 'team_scouting_since', all)).first
            as Map);
    form.addAll({
      'ID': 'mine',
      'uniqueKey': 'mine',
      'scouterId': 'p-scouter',
      'notes': 'sent from the phone',
    });
    expect(await rpc(first, 'p-scouter', 'submit_scouting', {'p_row': form}),
        isTrue);
    await rpc(first, 'p-strategy1', 'pick_list_sync', {
      'p_competition': '2027iscmp',
      'p_since': null,
      'p_changes': [
        {'robot': 1690, 'taken': true},
      ],
    });

    final next = open(day.add(const Duration(days: 1)));
    final List forms = await rpc(next, 'p-leader', 'team_scouting_since', all);
    expect(forms.singleWhere((f) => f['ID'] == 'mine')['notes'],
        'sent from the phone');
    final picks = await rpc(next, 'p-strategy2', 'pick_list_sync',
        {'p_competition': '2027iscmp', 'p_since': null, 'p_changes': []});
    expect(
        picks['rows'].singleWhere((p) => p['robot'] == 1690)['taken'], isTrue);
    // The event begins again, so there is always a match to scout.
    final list = await matches(next);
    expect(list.where((m) => m['actual_time'] == null), isNotEmpty);
  });

  test('a wrong password or an unknown function is refused', () async {
    final server = PretendServer(data, firstStart: day, start: day);
    expect(
        await ask(server, '/rest/v1/rpc/app_login_any',
            {'p_name': 'Demo Leader', 'p_password': 'x'}),
        isEmpty);
    expect(
        await ask(server, '/rest/v1/rpc/app_login_any',
            {'p_name': 'demo leader', 'p_password': PretendServer.password}),
        hasLength(1));
    expect(
        (await rpc(server, 'p-leader', 'no_such_thing'))['code'], 'PGRST202');
  });

  test('a team chooses shared scouting, and an admin turns it on again',
      () async {
    final server =
        PretendServer(data, firstStart: day, start: day, clock: () => day);
    final at = {'p_competition': '2027iscmp', 'p_since': null};
    Future<Map> status(String who) async =>
        await rpc(server, who, 'network_status', at) as Map;
    Future<Object?> shared(String who) =>
        rpc(server, who, 'all_teams_scouting_since', at);

    expect(await status('p-leader'), containsPair('sharing', null));
    expect(
        await rpc(server, 'p-scouter', 'team_sharing_set', {'p_shared': true}),
        containsPair('code', '42501'));
    await rpc(server, 'p-leader', 'team_sharing_set', {'p_shared': true});
    final both = await shared('p-strategy1') as List;
    expect({for (final f in both) f['scoutingTeam']}, {1937, 1690});

    await rpc(server, 'p-leader', 'team_sharing_set', {'p_shared': false});
    expect(await status('p-scouter'), containsPair('sharing', false));
    expect(await shared('p-leader'), containsPair('code', '42501'));
    final others = await shared('o-s1') as List;
    expect({for (final f in others) f['scoutingTeam']}, {1690});

    expect(await rpc(server, 'p-leader', 'admin_private_teams'), [
      {'team_number': 1937, 'team_name': 'Elysium'},
    ]);
    expect(
        await rpc(server, 'p-leader', 'admin_team_sharing_on', {'p_team': 254}),
        containsPair('code', 'P0002'));
    await rpc(server, 'p-leader', 'admin_team_sharing_on', {'p_team': 1937});
    expect(await rpc(server, 'p-leader', 'admin_private_teams'), isEmpty);
    expect(await shared('p-leader'), hasLength(both.length));
  });

  test('pictures of robots, and English names', () async {
    final server =
        PretendServer(data, firstStart: day, start: day, clock: () => day);
    final at = {'p_competition': '2027iscmp', 'p_since': null};
    Future<List> pictures(String who) async => [
          for (final x
              in await rpc(server, who, 'robot_photos_since', at) as List)
            x['image'],
        ];
    Future<void> put(String who, String image) => rpc(
        server,
        who,
        'robot_photo_put',
        {...at, 'p_team': 254, 'p_image': image, 'p_mime': 'image/jpeg'});
    await put('p-scouter', 'AAAA');
    expect(await pictures('o-s1'), ['AAAA']);
    await rpc(server, 'p-leader', 'team_sharing_set', {'p_shared': false});
    await put('p-scouter', 'BBBB');
    expect(await pictures('o-s1'), isEmpty);
    expect(await pictures('p-strategy1'), ['AAAA', 'BBBB']);

    Future<Object?> names() async => (jsonDecode((await server.post(
            Uri.parse('https://demo.invalid/rest/v1/rpc/app_options'),
            body: 'null'))
        .body) as Map)['english_names'];
    expect(await names(), false);
    expect(await rpc(server, 'p-leader', 'admin_accounts'), hasLength(22));
    await rpc(server, 'p-leader', 'admin_english_names', {'p_on': true});
    expect(await names(), true);
  });

  test('V3.3: other teams\' forms come with first names after the new Yes',
      () async {
    final server =
        PretendServer(data, firstStart: day, start: day, clock: () => day);
    Future<Object?> forms(String kind) => rpc(
        server,
        'p-strategy1',
        'shared_forms_since',
        {'p_competition': '2027iscmp', 'p_kind': kind, 'p_since': null});
    Set<Object?> by(Object? rows) =>
        {for (final f in rows as List) f['scouterName']};

    // The Yes of V3.2: only match forms, and only the team of the scout.
    await rpc(server, 'p-leader', 'team_sharing_set', {'p_shared': true});
    expect(by(await forms('match')), {'Team 1937', 'Team 1690'});
    expect(await forms('super'), containsPair('code', '42501'));

    await rpc(server, 'p-leader', 'team_sharing_answer', {'p_shared': true});
    expect(by(await forms('match')), containsAll(['Demo, 1937', 'Noa, 1690']));
    expect(by(await forms('super')), containsAll(['Dana, 1690']));
    expect(by(await forms('pit')), containsAll(['Dana, 1690', 'Rotem, 5990']));
    final one = (await forms('pit') as List)
        .firstWhere((f) => f['scouterName'] == 'Dana, 1690') as Map;
    expect(one['scouterId'], 'team:1690');
  });

  test('V3.3: a coordinator makes one plan for the teams that share', () async {
    var saved = '[]';
    PretendServer open() => PretendServer(data,
        firstStart: day,
        start: day,
        clock: () => day,
        log: [
          for (final e in jsonDecode(saved) as List)
            Map<String, dynamic>.from(e as Map),
        ],
        onLog: (log) => saved = jsonEncode(log));
    final server = open();
    const event = {'p_competition': '2027iscmp'};
    Future<Map> plan(http.Client s, String who, [String ftc = '']) async =>
        await rpc(s, who, '${ftc}shared_plan_get',
            ftc == '' ? event : {'p_competition': '2627-ILCMP'}) as Map;

    await rpc(server, 'p-leader', 'team_sharing_answer', {'p_shared': true});
    expect((await plan(server, 'p-leader'))['coordinator'], isFalse);
    final List leaders = await rpc(server, 'p-leader', 'admin_coordinators',
        {...event, 'p_program': 'frc'});
    expect([for (final l in leaders) l['user_id']],
        ['p-leader', 'o-leader', 'q-leader']);
    await rpc(server, 'p-leader', 'admin_coordinator_set', {
      ...event,
      'p_program': 'frc',
      'p_member_id': 'p-leader',
      'p_on': true,
    });
    expect(
        await rpc(server, 'p-leader', 'leader_set_event_pool', {
          ...event,
          'p_user_ids': ['p-s1', 'p-s2'],
        }),
        2);
    final before = await plan(server, 'p-leader');
    expect(before['coordinators'], [
      {'name': 'Demo', 'team': 1937},
    ]);
    expect(before['mine'], ['p-s1', 'p-s2']);
    final people = before['pool'] as List;
    expect({for (final p in people) p['scout_team']}, {1937, 1690, 5990});
    final noa = people.singleWhere((p) => p['user_name'] == 'Noa') as Map;
    expect('${noa['user_id']}', isNot('o-s1'));
    final ourOwn = (before['busy'] as List)
        .firstWhere((b) => b['match_number'] == 40) as Map;
    Map row(Object? who, int robot) => {
          'assigned_to': who,
          'match_level': 'qm',
          'set_number': 1,
          'match_number': 40,
          'team_number': robot,
          'kind': 'scouting',
        };
    // Who scouts for the own team in that match stays there.
    expect(
        await rpc(server, 'p-leader', 'coordinator_save_shared_plan', {
          ...event,
          'p_clear': ['qm_1_40'],
          'p_rows': [
            row(noa['user_id'], 2231),
            row(ourOwn['assigned_to'], 1690),
          ],
        }),
        1);
    for (final s in [server, open()]) {
      expect(
          [for (final x in (await plan(s, 'o-leader'))['plan']) x['user_name']],
          ['Noa']);
      final List mine = await rpc(s, 'o-s1', 'my_match_assignments');
      expect([for (final x in mine) x['team_number']], [2231]);
    }
    expect((await plan(server, 'o-leader'))['pool'], isNull);

    // No: the plan does not use the team anymore.
    await rpc(server, 'o-leader', 'team_sharing_answer', {'p_shared': false});
    expect((await plan(server, 'p-leader'))['plan'], isEmpty);

    // FTC has a plan of its own.
    await rpc(
        server, 'f-leader', 'ftc_team_sharing_answer', {'p_shared': true});
    final ftc = await plan(open(), 'f-leader', 'ftc_');
    expect(ftc['plan'], isEmpty);
    await rpc(server, 'p-leader', 'admin_coordinator_set', {
      'p_competition': '2627-ILCMP',
      'p_program': 'ftc',
      'p_member_id': 'f-leader',
      'p_on': true,
    });
    final given = (await plan(server, 'f-leader', 'ftc_'))['pool'] as List;
    expect([for (final p in given) p['user_name']], ['Ido', 'Roni']);
  });

  test('V3.3: the FTC event goes on like the FRC one', () async {
    var now = day;
    final server =
        PretendServer(data, firstStart: day, start: day, clock: () => now);
    final login = await ask(server, '/rest/v1/rpc/app_login_any',
        {'p_name': 'FTC Leader', 'p_password': PretendServer.password}) as List;
    expect(login.single, containsPair('program', 'ftc'));
    expect(login.single, containsPair('team_number', 9662));
    Future<List> list(String kind) async => await ask(
        server,
        '/functions/v1/ftcscout-proxy',
        {'kind': kind, 'season': 2026, 'code': 'ILCMP'}) as List;
    Future<List> forms() async =>
        await rpc(server, 'f-leader', 'ftc_team_scouting_since', all) as List;

    final next = (await list('event_matches'))
        .singleWhere((m) => m['level'] == 'Quals' && m['id'] == 11) as Map;
    expect(DateTime.parse('${next['scheduled']}'),
        day.add(const Duration(minutes: 12)));
    expect(next['played'], isFalse);
    expect(await list('event_teams'), hasLength(30));
    final event =
        (await list('events')).singleWhere((e) => e['code'] == 'ILCMP') as Map;
    expect(event['start'], '2026-12-25');

    final before = (await forms()).length;
    now = day.add(const Duration(minutes: 40));
    expect((await forms()).length, greaterThan(before));
    // The two programs do not see each other's forms.
    expect(await rpc(server, 'f-leader', 'team_scouting_since', all),
        containsPair('code', '28000'));
  });
}
