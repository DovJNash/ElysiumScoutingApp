import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'pretend_data.dart';
import 'pretend_more.dart';

/// The pretend data with what V3.3 adds to it.
Map<String, dynamic> pretendData() {
  final data = jsonDecode(pretendDataJson) as Map<String, dynamic>;
  final more = jsonDecode(pretendMoreJson) as Map<String, dynamic>;
  final names = more.remove('names') as Map;
  for (final p in data['people'] as List) {
    p['name'] = names[p['id']] ?? p['name'];
  }
  return {
    ...data,
    for (final e in more.entries)
      e.key: data[e.key] is List
          ? [...data[e.key] as List, ...e.value as List]
          : e.value,
  };
}

/// Answers the app like the server does, from pretend data in memory. Only
/// for the test app (lib/demo/main.dart): nothing here uses the internet.
///
/// Everything that is sent goes into a [log], which [onLog] keeps on the
/// phone. The next start plays it again, so nothing sent is lost.
class PretendServer extends http.BaseClient {
  PretendServer(
    Map<String, dynamic> data, {
    required this.firstStart,
    required this.start,
    List<Map<String, dynamic>> log = const [],
    this.onLog,
    DateTime Function()? clock,
  })  : _data = data,
        _clock = clock ?? DateTime.now {
    _seed();
    for (final entry in log) {
      _log.add(entry);
      _replaying = DateTime.parse(entry['at'] as String);
      try {
        if (entry['fn'] == _arrived) {
          _arrive(entry['args'] as int);
        } else if (entry['fn'] == 'ftc_$_arrived') {
          _ftc?._arrive(entry['args'] as int);
        } else {
          _call(entry['fn'] as String, _map(entry['args']));
        }
      } on _Refused {
        // Refused then, refused now.
      }
    }
    _replaying = null;
  }

  static const password = 'demo';
  static const _arrived = '#arrived';
  static const _nextInMinutes = 12;

  /// The functions that change something.
  static const _writes = {
    'submit_scouting',
    'submit_super_scouting',
    'submit_pit_scouting',
    'delete_scouting_record',
    'delete_super_scouting_record',
    'leader_edit_form',
    'leader_set_match_assignment',
    'leader_set_match_assignments',
    'leader_clear_match_assignments',
    'leader_save_form_settings',
    'create_competition',
    'leader_update_competition',
    'leader_delete_competition',
    'leader_save_quals',
    'pick_list_sync',
    'match_plan_save',
    'scouting_form_publish',
    'form_image_put',
    'send_pit_alert',
    'claim_pit_alert',
    'team_sharing_set',
    'team_sharing_answer',
    'admin_team_sharing_on',
    'admin_ftc_sharing_on',
    'admin_coordinator_set',
    'leader_set_event_pool',
    'coordinator_save_shared_plan',
    'admin_english_names',
    'robot_photo_put',
  };

  /// When the test app was opened for the first time, and when the event's
  /// clock began: our next match is 12 minutes after that.
  final DateTime firstStart;
  final DateTime start;
  final void Function(List<Map<String, dynamic>> log)? onLog;
  final Map<String, dynamic> _data;
  final DateTime Function() _clock;
  final List<Map<String, dynamic>> _log = [];
  DateTime? _replaying;

  /// FTC has its own people, forms and event: the same server once more, for
  /// the functions that begin with "ftc_".
  late final PretendServer? _ftc = _data['ftc'] == null
      ? null
      : PretendServer(_map(_data['ftc']),
          firstStart: firstStart, start: start, clock: () => _now);

  late final String _event = _data['event'] as String;
  late final List<Map<String, dynamic>> _people = _rows(_data['people']);
  final _forms = <String, List<Map<String, dynamic>>>{};
  final _came = <int>{};
  final _deleted = <Map<String, dynamic>>[];
  final _assignments = <Map<String, dynamic>>[];
  final _picks = <String, Map<String, dynamic>>{};
  final _plans = <String, Map<String, dynamic>>{};
  final _published = <Map<String, dynamic>>[];
  final _images = <String, String>{};
  final _alerts = <Map<String, dynamic>>[];
  final _competitions = <Map<String, dynamic>>[];
  final _schedules = <Map<String, dynamic>>[];
  List<dynamic> _hidden = [];

  /// The answers to "Does your team want shared scouting?": 0 is No, 1 the
  /// Yes of V3.2, 2 the Yes of V3.3.
  final _sharing = <Object?, int>{};

  /// For the plan that teams make together: "event person".
  final _coordinators = <String>{};
  final _pool = <String>{};
  final _photos = <Map<String, dynamic>>[];
  bool _englishNames = false;

  DateTime get _now => (_replaying ?? _clock()).toUtc();
  String get _stamp => _now.toIso8601String();

  static Map<String, dynamic> _map(Object? value) =>
      Map<String, dynamic>.from(value as Map? ?? const {});
  static List<Map<String, dynamic>> _rows(Object? value) =>
      [for (final row in value as List? ?? const []) _map(row)];
  static int _int(Object? value, [int other = 0]) =>
      value is num ? value.toInt() : int.tryParse('${value ?? ''}') ?? other;

  // --- The pretend data, moved in time ----------------------------------------
  Duration _shiftFrom(DateTime start) => Duration(
        seconds: start.millisecondsSinceEpoch ~/ 1000 +
            _nextInMinutes * 60 -
            _int(_data['nextAt']),
      );

  void _seed() {
    final shift = _shiftFrom(firstStart);
    Map<String, dynamic> moved(Map<String, dynamic> row) => {
          for (final e in row.entries)
            e.key: const {'createdAt', 'updated_at'}.contains(e.key) &&
                    e.value != null
                ? DateTime.parse('${e.value}')
                    .add(shift)
                    .toUtc()
                    .toIso8601String()
                : e.value,
        };
    for (final kind in const ['scouting', 'superScouting', 'pit']) {
      _forms[kind] = _rows(_data[kind]).map(moved).toList();
    }
    _assignments.addAll([
      for (final a in _rows(_data['assignments']))
        {...a, 'competition_id': _event},
    ]);
    for (final p in _rows(_data['pickList'])) {
      _picks['1937 $_event ${p['robot']}'] = moved(p);
    }
    for (final p in _rows(_data['plans'])) {
      _plans['1937 $_event ${p['match']}'] = moved(p);
    }
    for (final team in _data['sharing'] as List? ?? const []) {
      _sharing[team] = 2;
    }
    for (final id in _data['pool'] as List? ?? const []) {
      _pool.add('$_event $id');
    }
  }

  /// The raw qualification matches are timed for the recording's day: from
  /// there to [start].
  late final List<Map<String, dynamic>> _matches = _data['scout'] == null
      ? _rows((_data['pages'] as Map)['/event/$_event/matches/simple'])
      : [
          for (final m in _rows((_data['scout'] as Map)['matches']))
            {
              'comp_level': m['level'] == 'Quals' ? 'qm' : 'f',
              'match_number': m['id'],
              'time': _seconds(m['scheduled']),
              'actual_time': _seconds(m['started']),
            },
        ];
  static int? _seconds(Object? time) => time == null
      ? null
      : DateTime.parse('$time').millisecondsSinceEpoch ~/ 1000;
  late final int _matchShift = () {
    final next = _matches.firstWhere(
        (m) => m['comp_level'] == 'qm' && m['match_number'] == _data['next']);
    return start.millisecondsSinceEpoch ~/ 1000 +
        _nextInMinutes * 60 -
        _int(next['time']);
  }();
  int? _move(Object? time) => _int(time) == 0 ? null : _int(time) + _matchShift;

  bool _isOver(Map<String, dynamic> m) {
    final at = m['comp_level'] == 'qm' ? m['time'] : m['actual_time'];
    return _int(at ?? m['time']) + _matchShift + 180 <
        _now.millisecondsSinceEpoch ~/ 1000;
  }

  /// The matches as the site would show them at this moment.
  List<Map<String, dynamic>> _matchesNow() {
    bool isQual(Map<String, dynamic> m) => m['comp_level'] == 'qm';
    final qualsOver = _matches.every((m) => !isQual(m) || _isOver(m));
    return [
      for (final m in _matches)
        if (isQual(m) || qualsOver)
          {
            ...m,
            'time': _move(m['time']),
            'predicted_time': _move(m['time']),
            'actual_time': _isOver(m) ? _move(m['actual_time']) : null,
            if (!_isOver(m)) ...{
              'winning_alliance': '',
              'alliances': {
                for (final e in _map(m['alliances']).entries)
                  e.key: {..._map(e.value), 'score': -1},
              },
            },
          },
    ];
  }

  /// The answers of FTCScout about the FTC event. For the rest the app uses
  /// what it has with it.
  Object? _scout(Map<String, dynamic> ask) {
    final scout = _map(_data['scout']);
    if (ask['kind'] == 'events') {
      final day = start.toIso8601String().substring(0, 10);
      return [
        for (final e in _rows(scout['events']))
          '2627-${e['code']}' == _event ? {...e, 'start': day, 'end': day} : e,
      ];
    }
    if ('2627-${ask['code']}' == _event) {
      if (ask['kind'] == 'event_teams') return scout['teams'];
      if (ask['kind'] == 'event_matches') {
        String? moved(Object? time) => time == null
            ? null
            : DateTime.parse('$time')
                .add(Duration(seconds: _matchShift))
                .toIso8601String();
        final qualsOver =
            _matches.every((m) => m['comp_level'] != 'qm' || _isOver(m));
        return [
          for (final (i, m) in _rows(scout['matches']).indexed)
            if (m['level'] == 'Quals' || qualsOver)
              {
                ...m,
                'scheduled': moved(m['scheduled']),
                'started': _isOver(_matches[i]) ? moved(m['started']) : null,
                if (!_isOver(_matches[i])) ...{
                  'played': false,
                  'red': null,
                  'blue': null,
                },
              },
        ];
      }
    }
    throw const _Refused('404', 'Not in the test app', 404);
  }

  /// The forms of other scouts come in when their match is over.
  void _others() {
    var any = false;
    for (final (mark, server) in [
      (_arrived, this),
      if (_ftc case final ftc?) ('ftc_$_arrived', ftc),
    ]) {
      for (final i in server._ready()) {
        _log.add({'fn': mark, 'args': i, 'at': _stamp});
        server._arrive(i);
        any = true;
      }
    }
    if (any) onLog?.call(_log);
  }

  List<int> _ready() {
    final over = {
      for (final m in _matches)
        if (m['comp_level'] == 'qm' && _isOver(m)) _int(m['match_number']),
    };
    return [
      for (final (i, f) in _rows(_data['later']).indexed)
        if (!_came.contains(i) && over.contains(f['match'])) i,
    ];
  }

  void _arrive(int i) {
    _came.add(i);
    final f = _map((_data['later'] as List)[i]);
    _keep(f['kind'] == 'super' ? 'superScouting' : 'scouting', {
      ..._map(f['row']),
      'createdAt': _stamp,
    });
  }

  // --- The requests -------------------------------------------------------------
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final text = utf8.decode(await request.finalize().toBytes());
    // The answers may come a little later than at once, as from a real server.
    await Future<void>.delayed(const Duration(milliseconds: 40));
    var status = 200;
    Object? body;
    try {
      final path = request.url.path;
      final given = text.isEmpty ? <String, dynamic>{} : _map(jsonDecode(text));
      if (path.startsWith('/rest/v1/rpc/')) {
        final fn = path.substring('/rest/v1/rpc/'.length);
        _others();
        body = _call(fn, given);
        final plain = fn.startsWith('ftc_') ? fn.substring(4) : fn;
        if (_writes.contains(plain) && !_onlyReads(plain, given)) {
          _log.add({'fn': fn, 'args': given, 'at': _stamp});
          onLog?.call(_log);
        }
      } else if (path == '/functions/v1/tba-proxy') {
        body = _page('${given['path']}');
      } else if (path == '/functions/v1/ftcscout-proxy' && _ftc != null) {
        body = _ftc._scout(given);
      } else if (path == '/rest/v1/competitions') {
        body = _competitions;
      } else if (path == '/rest/v1/match_schedules') {
        final id = request.url.queryParameters['competition_id'];
        body = [
          for (final m in _schedules)
            if ('eq.${m['competition_id']}' == id) m,
        ];
      } else {
        throw const _Refused('PGRST202', 'Not in the test app', 404);
      }
    } on _Refused catch (e) {
      status = e.status;
      body = {
        'code': e.code,
        'message': e.message,
        'details': null,
        'hint': null,
      };
    }
    final bytes = utf8.encode(jsonEncode(body));
    return http.StreamedResponse(
      Stream.value(bytes),
      status,
      contentLength: bytes.length,
      request: request,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  bool _onlyReads(String fn, Map<String, dynamic> a) =>
      fn == 'pick_list_sync' && (a['p_changes'] as List? ?? const []).isEmpty;

  /// Public match data of The Blue Alliance.
  Object? _page(String path) {
    final pages = _map(_data['pages']);
    if (path == '/event/$_event/matches/simple') return _matchesNow();
    if (path == '/event/$_event/alliances' &&
        _matches.any((m) => m['comp_level'] == 'qm' && !_isOver(m))) {
      return const [];
    }
    if (path == '/event/$_event/matches/practice/simple') {
      return [
        for (final m in _rows(pages[path]))
          {
            ...m,
            for (final k in const ['time', 'predicted_time', 'actual_time'])
              k: _move(m[k]),
          },
      ];
    }
    final page = pages[path];
    if (page is List && path.contains('/events')) {
      final days = Duration(days: (_matchShift / 86400).round());
      String day(Object? date) => DateTime.parse('${date}T00:00:00Z')
          .add(days)
          .toIso8601String()
          .substring(0, 10);
      return [
        for (final e in _rows(page))
          e['key'] == _event
              ? {
                  ...e,
                  'start_date': day(e['start_date']),
                  'end_date': day(e['end_date']),
                }
              : e,
      ];
    }
    if (page != null) return page;
    if (path.endsWith('/rankings')) return const {'rankings': []};
    if (path.startsWith('/event/')) return const [];
    final team = RegExp(r'^/team/(frc\d+)/simple$').firstMatch(path)?.group(1);
    for (final list in pages.values.whereType<List>()) {
      for (final t in list.whereType<Map>()) {
        if (team != null && t['key'] == team) return t;
      }
    }
    throw const _Refused('404', 'Not in the test app', 404);
  }

  // --- The database functions -----------------------------------------------------
  Map<String, dynamic> _person(Object? id) => _people.firstWhere(
        (p) => p['id'] == id,
        orElse: () => throw const _Refused(
            '28000', 'Your sign-in has expired. Log out and log in again', 403),
      );
  Map<String, dynamic> _team(Map<String, dynamic> p) => {
        'user_id': p['id'],
        'user_name': p['name'],
        'user_role': p['role'],
        'team_number': p['team'],
        'team_name': _teamName(p['team']),
      };
  String _teamName(Object? team) => '${_map(_data['teams'])['$team'] ?? ''}';

  static String _firstName(Object? name) => '$name'.trim().split(' ').first;

  /// A person as other teams get it: without the id of the account.
  static String _mark(Object? person) => 'person-$person';
  bool _sharesAll(Object? team) => _sharing[team] == 2;
  bool _makesPlan(Map<String, dynamic> p, String competition) =>
      p['role'] == 'Leader' &&
      _sharesAll(p['team']) &&
      _coordinators.contains('$competition ${p['id']}');

  /// The scouts of all teams for the shared plan.
  List<Map<String, dynamic>> _given(String competition) => [
        for (final p in _people)
          if (_pool.contains('$competition ${p['id']}') &&
              _sharesAll(p['team']))
            p,
      ];

  /// Who is not given anymore leaves the plan.
  void _tidyPlan() => _assignments.removeWhere((x) =>
      x['shared'] == true &&
      !_pool.contains('${x['competition_id']} ${x['assigned_to']}'));

  Object? _call(String fn, Map<String, dynamic> a) {
    if (fn == 'app_login_any' || fn == 'app_login') {
      final name = '${a['p_name']}'.trim().toLowerCase();
      return [
        for (final p in _people)
          if ('${p['name']}'.toLowerCase() == name &&
              a['p_password'] == password)
            {'program': 'frc', ..._team(p)},
        if (fn == 'app_login_any' && _ftc != null)
          for (final p in _ftc._people)
            if ('${p['name']}'.toLowerCase() == name &&
                a['p_password'] == password)
              {'program': 'ftc', ..._ftc._team(p)},
      ];
    }
    if (fn.startsWith('ftc_')) {
      if (_ftc case final ftc?) return ftc._call(fn.substring(4), a);
    }
    if (fn == 'app_options') return {'english_names': _englishNames};
    final me = _person(a['p_user_id'] ?? a['p_requester_id']);
    if (a['p_password'] != password) {
      throw const _Refused(
          '28000', 'Your sign-in has expired. Log out and log in again', 403);
    }
    final team = me['team'];
    final leader = me['role'] == 'Leader';
    final strategy = leader || me['role'] == 'Strategy';
    final competition = '${a['p_competition'] ?? a['p_competition_id'] ?? ''}';
    bool ours(Map<String, dynamic> row) =>
        _person(row['scouterId'] ?? row['assigned_to'])['team'] == team;
    void need(bool allowed, String why) {
      if (!allowed) throw _Refused('42501', why, 401);
    }

    // A team that said No gives nothing and gets nothing.
    bool private(Object? team) => _sharing[team] == 0;
    bool open(Map<String, dynamic> row) =>
        !private(_person(row['scouterId'] ?? row['assigned_to'])['team']);
    void needSharing() =>
        need(!private(team), 'Your team does not take part in shared scouting');

    switch (fn) {
      case 'network_status':
        return {
          'admin': leader && _ftc != null,
          'team_forms': _forms['scouting']!
              .where((f) => f['competition'] == competition && ours(f))
              .length,
          'forms_needed': 4,
          'data_open': competition.isNotEmpty && !private(team),
          'sharing': _sharing[team] == null ? null : !private(team),
          'sharing_level': _sharing[team],
        };
      case 'team_sharing_set' || 'team_sharing_answer':
        need(leader, 'Only a Leader can do this.');
        final yes = a['p_shared'] == true;
        _sharing[team] = !yes
            ? 0
            : fn == 'team_sharing_answer' || _sharesAll(team)
                ? 2
                : 1;
        if (!yes) {
          _pool.removeWhere((x) => _person(x.split(' ').last)['team'] == team);
          _tidyPlan();
        }
        return yes;
      case 'admin_ftc_private_teams':
        need(leader, 'Only an admin can do this');
        return _ftc!._call('admin_private_teams', {
          ...a,
          'p_user_id': _ftc._people.first['id'],
        });
      case 'admin_ftc_sharing_on':
        need(leader, 'Only an admin can do this');
        return _ftc!._call('admin_team_sharing_on', {
          ...a,
          'p_user_id': _ftc._people.first['id'],
        });
      case 'admin_coordinators':
        need(leader, 'Only an admin can do this');
        final there = a['p_program'] == 'ftc' ? _ftc! : this;
        return [
          for (final p in there._people)
            if (p['role'] == 'Leader' && there._sharesAll(p['team']))
              {
                'user_id': p['id'],
                'user_name': p['name'],
                'team_number': p['team'],
                'coordinator':
                    there._coordinators.contains('$competition ${p['id']}'),
              },
        ];
      case 'admin_coordinator_set':
        need(leader, 'Only an admin can do this');
        final there = a['p_program'] == 'ftc' ? _ftc! : this;
        final member = there._person(a['p_member_id']);
        final who = '$competition ${member['id']}';
        if (a['p_on'] != true) {
          there._coordinators.remove(who);
          return false;
        }
        need(member['role'] == 'Leader' && there._sharesAll(member['team']),
            'Only a Leader of a team that shares can be a coordinator');
        there._coordinators.add(who);
        return true;

      // The forms of all the teams that share.
      case 'shared_forms_since':
        needSharing();
        final match = a['p_kind'] == 'match';
        final all = _sharesAll(team);
        need(match || all, 'Your team does not share these forms');
        final forms = _forms[switch (a['p_kind']) {
          'match' => 'scouting',
          'super' => 'superScouting',
          _ => 'pit',
        }]!;
        bool takesPart(Map<String, dynamic> f) =>
            f['competition'] == competition &&
            (match ? open(f) : _sharesAll(_person(f['scouterId'])['team']));
        return [
          for (final f in _since([
            for (final f in forms.where(takesPart))
              {...f, 'updated_at': f['updated_at'] ?? f['createdAt']},
          ], a))
            if (_person(f['scouterId']) case final p)
              {
                for (final e in f.entries)
                  if (e.key != 'extraRef' && e.key != 'extraAnswers')
                    e.key: e.value,
                'scouterId': 'team:${p['team']}',
                'scouterName': all && _sharesAll(p['team'])
                    ? '${_firstName(p['name'])}, ${p['team']}'
                    : 'Team ${p['team']}',
                'scoutingTeam': p['team'],
                'uniqueKey': p['team'] == team
                    ? f['uniqueKey']
                    : 'mark-${f['uniqueKey']}',
              },
        ];
      case 'shared_forms_changes':
        needSharing();
        List<Object?> gone(String kind) => [
              for (final d in _deleted)
                if (d['kind'] == kind &&
                    a['p_since'] != null &&
                    _after(d['deleted_at'], a['p_since']))
                  d['record_id'],
            ];
        return {
          'state': '$_sharing',
          'match': gone('scouting'),
          'super': gone('super'),
        };

      // The plan that teams make together.
      case 'shared_plan_get':
        need(leader, 'Only a Leader can do this.');
        need(_sharesAll(team),
            'Your team does not take part in shared scouting');
        final makes = _makesPlan(me, competition);
        Map<String, dynamic> match(Map<String, dynamic> x) => {
              'match_level': x['match_level'],
              'set_number': x['set_number'],
              'match_number': x['match_number'],
            };
        final given = _given(competition);
        return {
          'coordinator': makes,
          'coordinators': [
            for (final p in _people)
              if (_makesPlan(p, competition))
                {'name': _firstName(p['name']), 'team': p['team']},
          ],
          'mine': [
            for (final p in _people)
              if (p['team'] == team &&
                  _pool.contains('$competition ${p['id']}'))
                p['id'],
          ],
          'plan': [
            for (final x in _assignments)
              if (x['shared'] == true &&
                  x['competition_id'] == competition &&
                  _sharesAll(x['scout_team']))
                {
                  ...match(x),
                  'assigned_to': _mark(x['assigned_to']),
                  'user_name': _firstName(x['user_name']),
                  'scout_team': x['scout_team'],
                  'team_number': x['team_number'],
                  'kind': x['kind'],
                },
          ],
          'pool': !makes
              ? null
              : [
                  for (final p in given)
                    {
                      'user_id': _mark(p['id']),
                      'user_name': _firstName(p['name']),
                      'scout_team': p['team'],
                      'user_role': p['role'],
                    },
                ],
          'busy': !makes
              ? null
              : [
                  for (final x in _assignments)
                    if (x['shared'] != true &&
                        x['competition_id'] == competition &&
                        given.any((p) => p['id'] == x['assigned_to']))
                      {...match(x), 'assigned_to': _mark(x['assigned_to'])},
                ],
        };
      case 'leader_set_event_pool':
        need(leader, 'Only a Leader can choose the team\'s scouts');
        need(_sharesAll(team),
            'Your team does not take part in shared scouting');
        final ids = a['p_user_ids'] as List;
        need(ids.every((id) => _person(id)['team'] == team),
            'Choose someone from your team');
        _pool
          ..removeWhere((x) =>
              x.startsWith('$competition ') &&
              _person(x.split(' ').last)['team'] == team)
          ..addAll([for (final id in ids) '$competition $id']);
        _tidyPlan();
        return ids.length;
      case 'coordinator_save_shared_plan':
        need(_makesPlan(me, competition),
            'Only a coordinator of this event can do this');
        final given = {
          for (final p in _given(competition))
            for (final id in [p['id'], _mark(p['id'])]) id: p['id'],
        };
        final rows = _rows(a['p_rows']);
        need(rows.every((r) => given.containsKey(r['assigned_to'])),
            'Everyone in the plan must be one of the scouts the teams gave');
        final clear = a['p_clear'] as List;
        _assignments.removeWhere((x) =>
            x['shared'] == true &&
            x['competition_id'] == competition &&
            clear.contains(_match(x)));
        var saved = 0;
        for (final r in rows) {
          final row = {...r, 'assigned_to': given[r['assigned_to']]};
          // What the own team assigned stays.
          final own = _assignments.any((x) =>
              x['shared'] != true &&
              _slot(x, competition) ==
                  _slot({...row, 'competition_id': competition}, competition));
          if (own) continue;
          _assign(competition, row, shared: true);
          saved++;
        }
        return saved;
      case 'admin_private_teams':
        need(leader, 'Only an admin can do this');
        return [
          for (final e in _sharing.entries)
            if (e.value == 0)
              {
                'team_number': e.key,
                'team_name': _teamName(e.key),
              },
        ];
      case 'admin_team_sharing_on':
        need(leader, 'Only an admin can do this');
        if (!_sharing.containsKey(a['p_team'])) {
          throw const _Refused('P0002', 'This team did not choose yet.', 500);
        }
        if (_sharing[a['p_team']] == 0) _sharing[a['p_team']] = 1;
        return true;

      // Names.
      case 'account_name':
        return me['name'];
      case 'admin_accounts':
        need(leader, 'Only an admin can do this');
        return [
          for (final p in _people)
            {'program': 'frc', ..._team(p)}..remove('team_name'),
        ];
      case 'admin_english_names':
        need(leader, 'Only an admin can do this');
        return _englishNames = a['p_on'] == true;

      // Pictures of the robots: of a private team only for itself.
      case 'robot_photo_put':
        final own = private(team) ? team : null;
        _photos
          ..removeWhere((x) =>
              x['competition'] == competition &&
              x['team_number'] == a['p_team'] &&
              x['owner'] == own)
          ..add({
            'competition': competition,
            'team_number': a['p_team'],
            'image': a['p_image'],
            'mime': a['p_mime'],
            'updated_at': _stamp,
            'by': team,
            'owner': own,
          });
        return _stamp;
      case 'robot_photos_since':
        return [
          for (final x in _photos)
            if (x['competition'] == competition &&
                _after(x['updated_at'], a['p_since']) &&
                (x['by'] == team ||
                    x['owner'] == null && !private(team) && !private(x['by'])))
              {
                for (final k in const [
                  'team_number',
                  'image',
                  'mime',
                  'updated_at',
                ])
                  k: x[k],
              },
        ];
      case 'team_form_settings_get':
        return _hidden;
      case 'leader_save_form_settings':
        need(leader, 'Only a Leader can change the team forms');
        _hidden = a['p_hidden'] as List;
        return null;

      // Forms.
      case 'team_scouting' || 'team_scouting_since':
        return _since(_forms['scouting']!.where(ours), a);
      case 'team_super_scouting' || 'team_super_scouting_since':
        return _since(_forms['superScouting']!.where(ours), a);
      case 'team_pit_scouting':
        return _forms['pit']!.where(ours).toList();
      case 'all_teams_scouting_since':
        needSharing();
        return [
          for (final f in _since(
              _forms['scouting']!
                  .where((f) => f['competition'] == competition && open(f)),
              a))
            {
              for (final e in f.entries)
                if (e.key != 'extraRef' && e.key != 'extraAnswers')
                  e.key: e.value,
              'scouterId': 'team:${_person(f['scouterId'])['team']}',
              'scouterName': 'Team ${_person(f['scouterId'])['team']}',
              'scoutingTeam': _person(f['scouterId'])['team'],
            },
        ];
      case 'all_teams_deleted_since':
        needSharing();
        return [
          for (final d in _deleted)
            if (d['kind'] == 'scouting' &&
                _after(d['deleted_at'], a['p_since']))
              {'record_id': d['record_id'], 'deleted_at': d['deleted_at']},
        ];
      case 'team_deleted_forms_since':
        return [
          for (final d in _deleted)
            if (_after(d['deleted_at'], a['p_since'])) d,
        ];
      case 'submit_scouting' ||
            'submit_super_scouting' ||
            'submit_pit_scouting':
        final row = _map(a['p_row']);
        need(
            row['scouterId'] == me['id'], 'You can only submit your own forms');
        _keep(_table(fn), row);
        return true;
      case 'leader_edit_form':
        need(leader, 'Only a Leader can edit forms');
        final table = switch (a['p_kind']) {
          'match' => 'scouting',
          'super' => 'superScouting',
          _ => 'pit',
        };
        final row = _map(a['p_row']);
        final old = _forms[table]!.where((f) => _id(f) == _id(row)).firstOrNull;
        if (old == null) {
          throw const _Refused('P0002', 'The form was not found', 500);
        }
        need(ours(old), 'You can only edit forms of your own team');
        _keep(table, {
          ...old,
          ...row,
          'scouterId': old['scouterId'],
          'scouterName': old['scouterName'],
          'uniqueKey': old['uniqueKey'],
          'createdAt': old['createdAt'],
        });
        return true;
      case 'delete_scouting_record' || 'delete_super_scouting_record':
        final kind = fn == 'delete_scouting_record' ? 'scouting' : 'super';
        final table = _forms[_table(fn)]!;
        final old = table.where((f) => _id(f) == a['p_record_id']).firstOrNull;
        if (old == null) return true;
        if (old['scouterId'] != me['id'] && !(leader && ours(old))) {
          return false;
        }
        table.remove(old);
        _deleted.add({
          'kind': kind,
          'record_id': a['p_record_id'],
          'deleted_at': _stamp,
        });
        return true;

      // Assignments.
      case 'my_match_assignments':
        return [
          for (final x in _assignments)
            if (x['assigned_to'] == me['id']) _mine(x),
        ];
      case 'leader_member_match_assignments':
        return [
          for (final x in _assignments)
            if (x['assigned_to'] == a['p_assigned_to']) _mine(x),
        ];
      case 'leader_event_assignments':
        need(leader, 'Only a Leader can view team assignments');
        return [
          for (final x in _assignments)
            if (x['competition_id'] == competition &&
                (ours(x) || !private(team) && open(x)))
              {
                ..._mine(x)..remove('competition_id'),
                'assigned_to': ours(x) ? x['assigned_to'] : null,
                'own_team': ours(x),
              },
        ];
      case 'team_assignment_overview':
        return [
          for (final x in _assignments)
            if (x['competition_id'] == competition && ours(x))
              {...x}..remove('competition_id'),
        ];
      case 'leader_team_members':
        need(leader, 'Only a Leader can view the team');
        return [
          for (final p in _people)
            if (p['team'] == team)
              {
                'user_id': p['id'],
                'user_name': p['name'],
                'user_role': p['role'],
              },
        ];
      case 'leader_set_match_assignment':
        need(leader, 'Only a Leader can assign matches');
        final row = {
          for (final k in const [
            'assigned_to',
            'match_level',
            'set_number',
            'match_number',
            'team_number',
            'kind',
          ])
            k: a['p_$k'],
        };
        if (a['p_assigned'] == false) {
          _assignments.removeWhere((x) =>
              _slot(x, competition) ==
              _slot({...row, 'competition_id': competition}, competition));
        } else {
          _assign(competition, row);
        }
        return true;
      case 'leader_set_match_assignments':
        need(leader, 'Only a Leader can assign matches');
        final rows = _rows(a['p_rows']);
        for (final row in rows) {
          _assign(competition, row);
        }
        return rows.length;
      case 'leader_clear_match_assignments':
        need(leader, 'Only a Leader can assign matches');
        final matches = {for (final m in _rows(a['p_matches'])) _match(m)};
        final members = a['p_member_ids'] as List?;
        final before = _assignments.length;
        _assignments.removeWhere((x) =>
            x['competition_id'] == competition &&
            matches.contains(_match(x)) &&
            ours(x) &&
            (members == null || members.contains(x['assigned_to'])));
        return before - _assignments.length;

      case 'admin_team_requests':
        return const [];

      // Events of our own.
      case 'create_competition' || 'leader_update_competition':
        need(leader, 'Only a Leader can create a competition');
        final id = '${a['p_id']}'.trim();
        final old = _competitions.where((c) => c['id'] == id).firstOrNull;
        if (fn == 'create_competition' && old != null) {
          throw const _Refused('23505', 'duplicate key value', 409);
        }
        _competitions
          ..remove(old)
          ..add({
            'id': id,
            'name': '${a['p_name']}'.trim(),
            'team_numbers': ({
              for (final n in a['p_team_numbers'] as List) _int(n),
            }.toList()
              ..sort()),
            'team_names': _map(a['p_team_names']),
            'created_by': old?['created_by'] ?? me['id'],
          });
        return true;
      case 'leader_delete_competition':
        need(leader, 'Only a Leader can delete a competition');
        _competitions.removeWhere((c) => c['id'] == a['p_id']);
        _schedules.removeWhere((m) => m['competition_id'] == a['p_id']);
        _assignments.removeWhere((x) => x['competition_id'] == a['p_id']);
        return true;
      case 'leader_save_quals':
        need(leader, 'Only a Leader can generate qualification matches');
        final matches = _rows(a['p_matches']);
        _schedules.removeWhere((m) => m['competition_id'] == competition);
        _assignments.removeWhere((x) =>
            x['competition_id'] == competition && x['match_level'] == 'qm');
        for (final m in matches) {
          _schedules.add({
            'id': '${competition}_qm${m['match_number']}',
            'competition_id': competition,
            'match_level': 'qm',
            'set_number': 1,
            'match_number': m['match_number'],
            'red_team_numbers': m['red'],
            'blue_team_numbers': m['blue'],
            'surrogate_team_numbers': m['surrogates'] ?? const [],
            'scheduled_at': m['scheduled_at'],
            'red_score': null,
            'blue_score': null,
          });
        }
        return matches.length;

      // Strategy.
      case 'pick_list_sync':
        need(strategy, 'Only Strategy members and Leaders see the pick list');
        for (final c in _rows(a['p_changes'])) {
          final key = '$team $competition ${c['robot']}';
          final old = _picks[key];
          _picks[key] = {
            'robot': _int(c['robot']),
            for (final (k, other) in const [
              ('position', 0),
              ('do_not_pick', false),
              ('taken', false),
              ('notes', ''),
              ('removed', false),
            ])
              k: c[k] ?? old?[k] ?? other,
            'updated_name': me['name'],
            'updated_at': _stamp,
          };
        }
        final since = DateTime.tryParse('${a['p_since'] ?? ''}')
            ?.subtract(const Duration(seconds: 5))
            .toIso8601String();
        return {
          'now': _stamp,
          'rows': [
            for (final e in _picks.entries)
              if (e.key.startsWith('$team $competition ') &&
                  _after(e.value['updated_at'], since))
                e.value,
          ]..sort(
              (x, y) => (x['position'] as num).compareTo(y['position'] as num)),
        };
      case 'match_plans_get':
        return [
          for (final e in _plans.entries)
            if (e.key.startsWith('$team $competition ')) e.value,
        ];
      case 'match_plan_save':
        need(
            strategy, 'Only Strategy members and Leaders write the match plan');
        final key = '$team $competition ${a['p_match']}';
        final old = _plans[key];
        if (old != null && old['version'] != _int(a['p_base'])) {
          return {...old, 'conflict': true};
        }
        return _plans[key] = {
          'match': a['p_match'],
          'plan': a['p_body'],
          'version': _int(old?['version']) + 1,
          'updated_name': me['name'],
          'updated_at': _stamp,
        };

      // The form files.
      case 'scouting_forms_get':
        return [
          for (final f in _published)
            if (_int(f['id']) > _int(a['p_after']) &&
                (f['team'] == 0 || f['team'] == team))
              f,
        ];
      case 'scouting_form_publish':
        need(leader, 'Only a Leader can change the team\'s questions');
        final body = _map(a['p_body']);
        final base = _int(a['p_base']);
        final owner = a['p_own_team'] == true ? team : 0;
        final latest = _published.where((f) =>
            f['team'] == owner &&
            f['kind'] == body['kind'] &&
            f['season'] == body['season'] &&
            f['program'] == (body['program'] ?? 'frc'));
        final version = latest.isEmpty
            ? (base > 1 ? 1 : base)
            : _int(latest.last['version']);
        if (base != version) {
          throw const _Refused('PT409', 'A newer version was published', 409);
        }
        final form = {
          ...body,
          'id': _published.length + 1,
          'program': body['program'] ?? 'frc',
          'team': owner,
          'version': base + 1,
          'publishedBy': me['name'],
          'publishedAt': _stamp,
        };
        _published.add(form);
        return form;
      case 'form_image_put':
        final id = 'picture-${_images.length + 1}';
        _images[id] = '${a['p_data']}';
        return id;
      case 'form_image_get':
        return _images[a['p_id']];

      // "Send to Pit Scouting".
      case 'send_pit_alert':
        final id = '00000000-0000-4000-8000-'
            '${(_alerts.length + 1).toString().padLeft(12, '0')}';
        _alerts.add({
          'id': id,
          'team_number': team,
          'team_name': 'Elysium',
          'competition_id': competition,
          for (final k in const [
            'match_level',
            'set_number',
            'match_number',
            'reported_team',
          ])
            k: a['p_$k'],
          'reporter_id': me['id'],
          'reporter_name': me['name'],
          'created_at': _stamp,
          'claimed_by': null,
          'claimed_by_name': null,
        });
        return id;
      case 'team_pit_alerts':
        final recent = _now.subtract(const Duration(hours: 3));
        return [
          if (strategy)
            for (final x in _alerts)
              if (_after(x['created_at'], recent.toIso8601String())) x,
        ];
      case 'claim_pit_alert':
        final alert =
            _alerts.where((x) => x['id'] == a['p_alert_id']).firstOrNull;
        final free = alert != null && alert['claimed_by'] == null;
        if (free) {
          alert['claimed_by'] = me['id'];
          alert['claimed_by_name'] = me['name'];
        }
        return [
          {
            'claimed': free || alert?['claimed_by'] == me['id'],
            'claimed_by_name': alert?['claimed_by_name'],
          },
        ];
    }
    throw _Refused('PGRST202', 'Not in the test app: $fn', 404);
  }

  static bool _after(Object? time, Object? since) =>
      since == null ||
      DateTime.parse('$time').isAfter(DateTime.parse('$since'));

  /// The rows changed after p_since, oldest first; after p_after_at (and the
  /// row p_after_id) for the next page.
  List<Map<String, dynamic>> _since(
      Iterable<Map<String, dynamic>> rows, Map<String, dynamic> a) {
    int order(Map<String, dynamic> x, Object? at, Object? id) {
      final byTime =
          DateTime.parse('${x['updated_at']}').compareTo(DateTime.parse('$at'));
      return byTime != 0 ? byTime : '${_id(x)}'.compareTo('${id ?? ''}');
    }

    final found = [
      for (final row in rows)
        if (_after(row['updated_at'], a['p_since']) &&
            (a['p_after_at'] == null ||
                order(row, a['p_after_at'], a['p_after_id']) > 0))
          row,
    ]..sort((x, y) => order(x, y['updated_at'], _id(y)));
    return found.take(_int(a['p_limit'], 1000)).toList();
  }

  static Object? _id(Map<String, dynamic> form) => form['ID'] ?? form['id'];
  static String _table(String fn) => fn.contains('super')
      ? 'superScouting'
      : fn.contains('pit')
          ? 'pit'
          : 'scouting';

  void _keep(String table, Map<String, dynamic> row) {
    _forms[table]!
      ..removeWhere((f) =>
          f['scouterId'] == row['scouterId'] &&
          (_id(f) == _id(row) || f['uniqueKey'] == row['uniqueKey']))
      ..add({...row, 'updated_at': _stamp});
  }

  static String _match(Map<String, dynamic> x) =>
      '${x['match_level']}_${x['set_number']}_${x['match_number']}';
  static String _slot(Map<String, dynamic> x, String competition) =>
      x['competition_id'] == competition
          ? '${x['assigned_to']} ${_match(x)}'
          : '';
  static Map<String, dynamic> _mine(Map<String, dynamic> x) => {
        for (final k in const [
          'competition_id',
          'match_level',
          'set_number',
          'match_number',
          'team_number',
          'kind',
        ])
          k: x[k],
      };

  void _assign(String competition, Map<String, dynamic> row,
      {bool shared = false}) {
    final person = _person(row['assigned_to']);
    final x = {
      'assigned_to': person['id'],
      'user_name': person['name'],
      'scout_team': person['team'],
      'competition_id': competition,
      'match_level': row['match_level'] ?? 'qm',
      'set_number': _int(row['set_number'], 1),
      'match_number': _int(row['match_number']),
      'team_number': _int(row['team_number']),
      'kind': row['kind'] ?? 'scouting',
      'shared': shared,
    };
    _assignments
      ..removeWhere((y) => _slot(y, competition) == _slot(x, competition))
      ..add(x);
  }
}

class _Refused implements Exception {
  const _Refused(this.code, this.message, this.status);
  final String code;
  final String message;
  final int status;
}
