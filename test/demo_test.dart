import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/demo/pretend_data.dart';
import 'package:frc_scouting_app/demo/pretend_server.dart';
import 'package:http/http.dart' as http;

/// The pretend server of the test app (lib/demo). tool/demo/compare.dart
/// compares its answers with the real database functions.
void main() {
  final data = jsonDecode(pretendDataJson) as Map<String, dynamic>;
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
        (await rpc(server, 'p-leader', 'ftc_team_logos'))['code'], 'PGRST202');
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
        await rpc(
            server, 'p-leader', 'admin_team_sharing_on', {'p_team': 1690}),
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
    expect(await rpc(server, 'p-leader', 'admin_accounts'), hasLength(17));
    await rpc(server, 'p-leader', 'admin_english_names', {'p_on': true});
    expect(await names(), true);
  });
}
