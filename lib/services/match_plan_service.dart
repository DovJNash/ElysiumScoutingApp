import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'blob_store.dart';
import 'ftc_data_service.dart';
import 'team_rpc.dart';

/// The plan of the team for one of its matches.
@immutable
class MatchPlan {
  /// The robot of the other alliance to defend against (null: nobody).
  final int? defend;

  /// The robot of our alliance that plays the defense (null: not decided).
  final int? defender;

  /// What to tell the drive team.
  final String text;

  /// The version on the server it was read from or made from (0: none).
  final int version;
  final String updatedName;
  final DateTime? updatedAt;

  const MatchPlan({
    this.defend,
    this.defender,
    this.text = '',
    this.version = 0,
    this.updatedName = '',
    this.updatedAt,
  });

  bool get isEmpty => defend == null && defender == null && text.trim().isEmpty;

  bool sameAs(MatchPlan other) =>
      defend == other.defend &&
      defender == other.defender &&
      text.trim() == other.text.trim();

  Map<String, dynamic> get body => {
        if (defend != null) 'defend': defend,
        if (defender != null) 'defender': defender,
        if (text.trim().isNotEmpty) 'text': text.trim(),
      };

  MatchPlan basedOn(int version) => MatchPlan(
        defend: defend,
        defender: defender,
        text: text,
        version: version,
        updatedName: updatedName,
        updatedAt: updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'plan': body,
        'version': version,
        'updated_name': updatedName,
        'updated_at': updatedAt?.toUtc().toIso8601String(),
      };

  static MatchPlan fromJson(Map<dynamic, dynamic> json) {
    final plan = json['plan'] is Map ? json['plan'] as Map : const {};
    return MatchPlan(
      defend: (plan['defend'] as num?)?.toInt(),
      defender: (plan['defender'] as num?)?.toInt(),
      text: '${plan['text'] ?? ''}',
      version: (json['version'] as num?)?.toInt() ?? 0,
      updatedName: '${json['updated_name'] ?? ''}',
      updatedAt: DateTime.tryParse('${json['updated_at']}'),
    );
  }
}

/// What happened to a plan that was saved.
enum PlanSave {
  saved,

  /// No connection: kept on the device, sent later.
  waiting,

  /// Somebody else changed the plan in the meantime.
  conflict,
}

/// The match plans of the team at one event (V2.3): written by Strategy
/// members and Leaders, read by everyone on the team, also without internet.
class MatchPlanService extends ChangeNotifier {
  MatchPlanService._();
  static final MatchPlanService instance = MatchPlanService._();

  String? _event;
  int _team = 0;
  final Map<String, MatchPlan> _plans = {};

  /// Written here and not on the server yet.
  final Map<String, MatchPlan> _waiting = {};

  /// Plans of others that came in the way of one that is waiting.
  final Map<String, MatchPlan> _theirs = {};
  DateTime? _readAt;
  Future<void>? _reading;

  /// The plans that are on their way, by event and match.
  final Map<String, Future<PlanSave>> _sending = {};

  /// Answers instead of the server in tests.
  @visibleForTesting
  Future<Object?> Function(String function, Map<String, dynamic> params)?
      debugCall;

  static bool get canWrite =>
      AuthService.instance.currentUser?.plansMatches ?? false;

  /// The plans belong to the team that is logged in now.
  /// Still the same team, in the same program: an FTC and an FRC team can
  /// have the same number.
  bool get _ours =>
      AuthService.instance.currentUser?.teamNumber == _team &&
      FtcDataService.isFtcEventKey(_event ?? '') == isFtcAccount;

  /// '2026isios_sf3m1' -> 'sf3m1', the name of a match on the server.
  static String keyOf(String matchKey) => matchKey.split('_').last;

  MatchPlan? of(String matchKey) {
    final key = keyOf(matchKey);
    return _waiting[key] ?? _plans[key];
  }

  /// Not on the server yet.
  bool isWaiting(String matchKey) => _waiting.containsKey(keyOf(matchKey));

  /// On its way to the server now.
  bool isSending(String matchKey) =>
      _sending.containsKey('$_event ${keyOf(matchKey)}');

  /// The plan somebody else saved while ours was waiting.
  MatchPlan? theirs(String matchKey) => _theirs[keyOf(matchKey)];

  String get _key => 'match_plans_${_team}_$_event';

  /// Reads the plans of [event]: the saved copy first, then the server
  /// (at most twice a minute, unless [refresh]).
  Future<void> open(String event, {bool refresh = false}) async {
    final user = AuthService.instance.currentUser;
    if (user == null) return;
    if (_event != event || _team != user.teamNumber) {
      _event = event;
      _team = user.teamNumber;
      _plans.clear();
      _waiting.clear();
      _theirs.clear();
      _readAt = null;
      try {
        final raw = await BlobStore.instance.read(_key);
        if (_event != event || _team != user.teamNumber) return;
        if (raw != null) {
          final map = json.decode(raw) as Map;
          (map['plans'] as Map? ?? const {}).forEach(
              (key, plan) => _plans['$key'] = MatchPlan.fromJson(plan as Map));
          (map['waiting'] as Map? ?? const {}).forEach((key, plan) =>
              _waiting['$key'] = MatchPlan.fromJson(plan as Map));
        }
      } catch (_) {}
      notifyListeners();
    }
    final read = _readAt;
    if (!refresh &&
        read != null &&
        DateTime.now().difference(read) < const Duration(seconds: 30)) {
      return;
    }
    await (_reading ??= _read(event).whenComplete(() => _reading = null));
  }

  /// Sends the plans written without internet, also when no plan is open.
  Future<void> sendWaiting() async {
    final event = _event;
    // Somebody of another team logged in: these wait for their own team.
    if (event == null || !canWrite || !_ours) return;
    for (final key in [..._waiting.keys]) {
      await _send(event, key);
    }
  }

  Future<void> _read(String event) async {
    // What was written without internet goes first.
    await sendWaiting();
    try {
      final result = await _call('match_plans_get', {'p_competition': event});
      final list = (result is String ? json.decode(result) : result) as List;
      if (_event != event) return;
      _plans.clear();
      for (final row in list) {
        _plans['${(row as Map)['match']}'] = MatchPlan.fromJson(row);
      }
      _readAt = DateTime.now();
      await _save();
      notifyListeners();
    } catch (_) {
      // Offline: the saved copy stays.
    }
  }

  /// Saves the plan of a match. With [overTheirs] it replaces the plan
  /// somebody else saved in the meantime.
  Future<PlanSave> save(
    String matchKey,
    MatchPlan plan, {
    bool overTheirs = false,
  }) async {
    final event = _event;
    if (event == null || !_ours) return PlanSave.waiting;
    final key = keyOf(matchKey);
    final other = _theirs[key];
    if (overTheirs && other != null) {
      plan = plan.basedOn(other.version);
      _theirs.remove(key);
    }
    _waiting[key] = plan;
    await _save();
    notifyListeners();
    return _send(event, key);
  }

  /// Takes the plan of the other person instead of ours.
  Future<void> takeTheirs(String matchKey) async {
    final key = keyOf(matchKey);
    final other = _theirs.remove(key);
    _waiting.remove(key);
    if (other != null) _plans[key] = other;
    await _save();
    notifyListeners();
  }

  /// Sends the plan that waits for a match, one at a time: what is written
  /// while one is on its way goes after it, on top of the version it made.
  /// Otherwise our own last save would look like somebody else's.
  Future<PlanSave> _send(String event, String key) async {
    final id = '$event $key';
    if (_sending[id] case final running?) return running;
    if (_event != event || !_waiting.containsKey(key)) return PlanSave.saved;
    if (_theirs.containsKey(key)) return PlanSave.conflict;
    return _sending[id] = _sendNewest(event, key, id);
  }

  Future<PlanSave> _sendNewest(String event, String key, String id) async {
    try {
      while (true) {
        final plan = _waiting[key];
        if (_event != event || plan == null) return PlanSave.saved;
        final outcome = await _sendOne(event, key, plan);
        if (outcome != PlanSave.saved) return outcome;
      }
    } finally {
      _sending.remove(id);
      notifyListeners();
    }
  }

  Future<PlanSave> _sendOne(String event, String key, MatchPlan plan) async {
    final Map<dynamic, dynamic> row;
    try {
      final result = await _call('match_plan_save', {
        'p_competition': event,
        'p_match': key,
        'p_body': plan.body,
        'p_base': plan.version,
      });
      row = (result is String ? json.decode(result) : result) as Map;
    } catch (_) {
      return PlanSave.waiting;
    }
    if (_event != event) return PlanSave.saved;
    final now = MatchPlan.fromJson(row);
    var outcome = PlanSave.saved;
    if (row['conflict'] == true && !now.sameAs(plan)) {
      _theirs[key] = now;
      outcome = PlanSave.conflict;
    } else {
      _plans[key] = now;
      // Only when it was not changed again in the meantime.
      final waiting = _waiting[key];
      if (waiting != null && waiting.sameAs(plan)) {
        _waiting.remove(key);
      } else if (waiting != null) {
        _waiting[key] = waiting.basedOn(now.version);
      }
    }
    await _save();
    notifyListeners();
    return outcome;
  }

  Future<Object?> _call(String function, Map<String, dynamic> params) async {
    if (debugCall case final call?) return call(function, params);
    final account = await AuthService.instance.teamCredentials();
    if (account == null) throw StateError('Log in again.');
    return Supabase.instance.client.rpc(teamFunction(function), params: {
      'p_user_id': account.userId,
      'p_password': account.password,
      ...params,
    }).timeout(const Duration(seconds: 15));
  }

  Future<void> _save() async {
    if (_event == null) return;
    final text = json.encode({
      'plans': {for (final e in _plans.entries) e.key: e.value.toJson()},
      'waiting': {for (final e in _waiting.entries) e.key: e.value.toJson()},
    });
    try {
      await BlobStore.instance.write(_key, text);
    } catch (_) {}
  }

  @visibleForTesting
  void debugReset() {
    _event = null;
    _team = 0;
    _plans.clear();
    _waiting.clear();
    _theirs.clear();
    _sending.clear();
    _readAt = null;
    _reading = null;
    debugCall = null;
  }
}
