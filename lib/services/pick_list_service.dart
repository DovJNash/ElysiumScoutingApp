import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'blob_store.dart';
import 'ftc_data_service.dart';
import 'team_rpc.dart';

/// One team of the pick list.
@immutable
class PickRow {
  final int robot;

  /// Its place: lower is better. Between two teams is a number between
  /// theirs, so moving one team changes only that team.
  final double position;
  final bool doNotPick;

  /// Already in an alliance (during alliance selection).
  final bool taken;
  final String notes;
  final bool removed;

  /// Who changed it last.
  final String updatedName;

  const PickRow({
    required this.robot,
    this.position = 0,
    this.doNotPick = false,
    this.taken = false,
    this.notes = '',
    this.removed = false,
    this.updatedName = '',
  });

  /// The row with [change] on top: only the fields that are in it.
  PickRow withChange(Map<String, dynamic> change) => PickRow(
        robot: robot,
        position: (change['position'] as num?)?.toDouble() ?? position,
        doNotPick: change['do_not_pick'] as bool? ?? doNotPick,
        taken: change['taken'] as bool? ?? taken,
        notes: change['notes'] as String? ?? notes,
        removed: change['removed'] as bool? ?? removed,
        updatedName: change['updated_name'] as String? ?? updatedName,
      );

  Map<String, dynamic> toJson() => {
        'robot': robot,
        'position': position,
        'do_not_pick': doNotPick,
        'taken': taken,
        'notes': notes,
        'removed': removed,
        'updated_name': updatedName,
      };

  static PickRow? fromJson(Object? json) {
    if (json is! Map) return null;
    final robot = (json['robot'] as num?)?.toInt();
    if (robot == null) return null;
    return PickRow(robot: robot).withChange(Map<String, dynamic>.from(json));
  }
}

/// The pick list of the team at one event (V2.3), shared by its Strategy
/// members and Leaders. Every change shows at once, is kept on the device,
/// and goes to the server in a moment; the changes of the others come back
/// the same way while the list is open.
class PickListService extends ChangeNotifier {
  PickListService._();
  static final PickListService instance = PickListService._();

  String? _event;
  int _team = 0;

  /// The list as the server last sent it.
  final Map<int, PickRow> _saved = {};

  /// Changes that are on their way, and changes made since.
  Map<int, Map<String, dynamic>> _sending = {};
  Map<int, Map<String, dynamic>> _waiting = {};
  String? _since;

  Future<void>? _running;
  Timer? _timer;
  int _watchers = 0;
  DateTime _changedAt = DateTime(2000);

  /// The last answer of the server (null: none since the app started).
  DateTime? syncedAt;

  /// The server could not be reached the last time.
  bool offline = false;

  /// The saved list was read from the device.
  bool opened = false;

  /// Whether the team has a list is known: the server answered, now or
  /// before the app started again.
  bool get known => syncedAt != null || _since != null;

  bool get hasUnsent => _waiting.isNotEmpty || _sending.isNotEmpty;

  /// Answers instead of the server in tests.
  @visibleForTesting
  Future<Object?> Function(
          String event, String? since, List<Map<String, dynamic>> changes)?
      debugCall;

  static bool get allowed =>
      AuthService.instance.currentUser?.plansMatches ?? false;

  /// The list belongs to the team that is logged in now.
  /// Still the same team, in the same program: an FTC and an FRC team can
  /// have the same number.
  bool get _ours =>
      AuthService.instance.currentUser?.teamNumber == _team &&
      FtcDataService.isFtcEventKey(_event ?? '') == isFtcAccount;

  String get _key => 'pick_list_${_team}_$_event';

  /// The teams in their order, the ones not to pick included: also one that
  /// an older app removed from the list.
  List<PickRow> get rows {
    final robots = {..._saved.keys, ..._sending.keys, ..._waiting.keys};
    return [
      for (final robot in robots)
        if (of(robot) case final row? when !row.removed || row.doNotPick) row,
    ]..sort((a, b) {
        final by = a.position.compareTo(b.position);
        return by != 0 ? by : a.robot.compareTo(b.robot);
      });
  }

  PickRow? of(int robot) {
    final saved = _saved[robot];
    final sending = _sending[robot], waiting = _waiting[robot];
    if (saved == null && sending == null && waiting == null) return null;
    var row = saved ?? PickRow(robot: robot);
    if (sending != null) row = row.withChange(sending);
    if (waiting != null) row = row.withChange(waiting);
    return row;
  }

  /// Shows the list of [event], first as it was saved on the device.
  Future<void> open(String event) async {
    final team = AuthService.instance.currentUser?.teamNumber ?? 0;
    if (_event == event && _team == team) return;
    // An answer that is on its way belongs to the list before this one.
    while (_running != null) {
      await _running;
    }
    if (_event == event && _team == team) return;
    final before = _save();
    _event = event;
    _team = team;
    _saved.clear();
    _sending = {};
    _waiting = {};
    _since = null;
    syncedAt = null;
    offline = false;
    opened = false;
    try {
      await before;
      final raw = await BlobStore.instance.read(_key);
      if (_event != event || _team != team) return;
      if (raw != null) {
        final map = json.decode(raw) as Map;
        for (final row in map['rows'] as List) {
          if (PickRow.fromJson(row) case final r?) _saved[r.robot] = r;
        }
        _since = map['since'] as String?;
        (map['waiting'] as Map? ?? const {}).forEach((robot, change) {
          _waiting[int.parse('$robot')] = Map<String, dynamic>.from(change);
        });
      }
    } catch (_) {}
    opened = true;
    notifyListeners();
    await sync();
  }

  /// While a screen shows the list, it asks for changes every few seconds.
  void watch() {
    _watchers++;
    _schedule();
  }

  void unwatch() {
    if (--_watchers > 0) return;
    _watchers = 0;
    _timer?.cancel();
    _timer = null;
  }

  void _schedule() {
    _timer?.cancel();
    if (_watchers == 0) return;
    // Quick while somebody is changing it, slower when nothing happens.
    final busy =
        DateTime.now().difference(_changedAt) < const Duration(minutes: 2);
    _timer = Timer(Duration(seconds: busy ? 2 : 5), () async {
      await sync();
      if (_watchers > 0) _schedule();
    });
  }

  /// Changes fields of teams: 'position', 'do_not_pick', 'taken', 'notes',
  /// 'removed'.
  void change(Map<int, Map<String, dynamic>> changes) {
    if (changes.isEmpty || _event == null || !allowed || !_ours) return;
    changes.forEach((robot, fields) {
      _waiting[robot] = {...?_waiting[robot], ...fields};
    });
    _changedAt = DateTime.now();
    notifyListeners();
    unawaited(_save());
    unawaited(sync());
  }

  /// Adds [robots] at the end of our order (V3.2).
  void add(List<int> robots) {
    final last = rows.where((r) => !r.doNotPick).lastOrNull?.position ?? 0;
    change({
      for (final (i, robot) in robots.indexed)
        robot: {'position': last + 1 + i, 'removed': false},
    });
  }

  /// Takes [robots] out of our order again, if the list of [event] is still
  /// the open one.
  void takeOut(String event, List<int> robots) {
    if (_event != event) return;
    change({
      for (final robot in robots) robot: {'removed': true},
    });
  }

  /// Empties our order. The notes and "do not pick" stay, and those teams
  /// stay on the list, so the older apps show them too. They wait behind the
  /// teams that are added from now on.
  void startEmpty() => change({
        for (final (i, r) in rows.indexed)
          r.robot: r.doNotPick
              ? {'position': 1000.0 + i}
              : {'removed': true, 'taken': false},
      });

  /// Puts [robot] at [index] among [others], the teams it is moved between.
  void move(int robot, List<PickRow> others, int index) {
    final before = index > 0 ? others[index - 1].position : null;
    final after = index < others.length ? others[index].position : null;
    final position = before == null
        ? (after == null ? 1.0 : after - 1)
        : after == null
            ? before + 1
            : (before + after) / 2;
    final room = (before == null || position - before > 1e-6) &&
        (after == null || after - position > 1e-6);
    if (room) {
      change({
        robot: {'position': position},
      });
      return;
    }
    // No number fits between them any more: number the list again.
    final order = [for (final r in others) r.robot]..insert(index, robot);
    change({
      for (final (i, r) in order.indexed) r: {'position': i + 1.0},
    });
  }

  /// Changes made without internet go out with the rest of the app, also
  /// when no screen with the list is open.
  Future<void> sendWaiting() async {
    if (hasUnsent) await sync();
  }

  /// Sends what changed here and gets what others changed.
  Future<void> sync() async {
    if (_running != null) return _running;
    final run = _running = _sync();
    await run;
    _running = null;
    // Something was changed while the last changes were on their way.
    if (_waiting.isNotEmpty && !offline && allowed && _ours) unawaited(sync());
  }

  Future<void> _sync() async {
    final event = _event;
    // Somebody of another team logged in: this waits for its own team.
    if (event == null || !allowed || !_ours) return;
    _sending = _waiting;
    _waiting = {};
    try {
      final result = await _call(event, _since, [
        for (final e in _sending.entries) {'robot': e.key, ...e.value},
      ]);
      final map = (result is String ? json.decode(result) : result) as Map;
      var changed = _sending.isNotEmpty || offline || syncedAt == null;
      for (final row in map['rows'] as List? ?? const []) {
        if (PickRow.fromJson(row) case final r?) {
          if (json.encode(_saved[r.robot]?.toJson()) !=
              json.encode(r.toJson())) {
            changed = true;
            _changedAt = DateTime.now();
          }
          _saved[r.robot] = r;
        }
      }
      _since = map['now'] as String? ?? _since;
      _sending = {};
      offline = false;
      syncedAt = DateTime.now();
      if (changed) {
        await _save();
        notifyListeners();
      }
    } catch (_) {
      // Kept for the next time; what was changed since then wins.
      _sending.forEach((robot, fields) {
        _waiting[robot] = {...fields, ...?_waiting[robot]};
      });
      _sending = {};
      if (!offline) {
        offline = true;
        notifyListeners();
      }
    }
  }

  Future<Object?> _call(
    String event,
    String? since,
    List<Map<String, dynamic>> changes,
  ) async {
    if (debugCall case final call?) return call(event, since, changes);
    final account = await AuthService.instance.teamCredentials();
    if (account == null) throw StateError('Log in again.');
    return Supabase.instance.client
        .rpc(teamFunction('pick_list_sync'), params: {
      'p_user_id': account.userId,
      'p_password': account.password,
      'p_competition': event,
      'p_since': since,
      'p_changes': changes,
    }).timeout(const Duration(seconds: 15));
  }

  Future<void> _save() async {
    if (_event == null) return;
    final waiting = {
      for (final robot in {..._sending.keys, ..._waiting.keys})
        '$robot': {...?_sending[robot], ...?_waiting[robot]},
    };
    final text = json.encode({
      'since': _since,
      'rows': [for (final r in _saved.values) r.toJson()],
      'waiting': waiting,
    });
    try {
      await BlobStore.instance.write(_key, text);
    } catch (_) {}
  }

  @visibleForTesting
  void debugReset() {
    _timer?.cancel();
    _timer = null;
    _watchers = 0;
    _event = null;
    _team = 0;
    _saved.clear();
    _sending = {};
    _waiting = {};
    _since = null;
    _running = null;
    syncedAt = null;
    offline = false;
    opened = false;
    debugCall = null;
  }
}
