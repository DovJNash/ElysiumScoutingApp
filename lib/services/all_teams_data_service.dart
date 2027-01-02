import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../models/pit_scouting_entry.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import 'auth_service.dart';
import 'blob_store.dart';

/// All teams' data is not open to this team yet: its scouts sent
/// [teamForms] of the [needed] match forms at the event.
class AllTeamsNotOpen implements Exception {
  final int teamForms;
  final int needed;
  const AllTeamsNotOpen(this.teamForms, this.needed);
}

/// The kinds of forms that teams share (V3.3; before, only match forms).
enum SharedForms {
  match('ID'),
  superScouting('ID', 'super'),
  pit('id');

  /// The column of a form's own id.
  final String id;
  final String? _name;
  const SharedForms(this.id, [this._name]);

  /// What the server calls it.
  String get kind => _name ?? name;
}

/// The forms of one kind of every team that shares, at one event.
class AllTeamsData {
  final List<Map<String, dynamic>> rows;

  /// When they were last downloaded.
  final DateTime? updatedAt;

  /// The server could not be reached: this is the copy saved on the device.
  final bool savedCopy;

  AllTeamsData(this.rows, {this.updatedAt, this.savedCopy = false});

  late final List<ScoutingEntry> entries = [
    for (final row in rows) ScoutingEntry.fromMap(row, overrideSynced: true),
  ];
  late final List<SuperScoutingEntry> superEntries = [
    for (final row in rows)
      SuperScoutingEntry.fromMap(row, overrideSynced: true),
  ];
  late final List<PitScoutingEntry> pitEntries = [
    for (final row in rows) PitScoutingEntry.fromMap(row, overrideSynced: true),
  ];
}

class _EventData {
  /// Server rows by form ID.
  final Map<String, Map<String, dynamic>> rows;

  /// The newest updated_at seen, as the server wrote it.
  String? cursor;
  DateTime? fullAt;
  DateTime? fetchedAt;

  /// The answers of the teams at the last download, as a mark of the server.
  String? state;

  _EventData(this.rows, {this.cursor, this.fullAt, this.fetchedAt, this.state});

  List<Map<String, dynamic>> get list =>
      [for (final row in rows.values) Map<String, dynamic>.from(row)];

  Map<String, dynamic> toJson() => {
        'rows': rows.values.toList(),
        'cursor': cursor,
        'fullAt': fullAt?.toIso8601String(),
        'fetchedAt': fetchedAt?.toIso8601String(),
        'state': state,
      };

  static _EventData fromJson(Map<String, dynamic> m, SharedForms kind) =>
      _EventData(
        {
          for (final r in (m['rows'] as List? ?? const []))
            if (r is Map) r[kind.id].toString(): Map<String, dynamic>.from(r),
        },
        cursor: m['cursor'] as String?,
        fullAt: DateTime.tryParse(m['fullAt']?.toString() ?? ''),
        fetchedAt: DateTime.tryParse(m['fetchedAt']?.toString() ?? ''),
        state: m['state'] as String?,
      );
}

/// The forms of every team that shares, at one event (the section "Shared").
///
/// They are saved on the device, so they stay at a venue with no signal, and
/// after the first download only the forms that changed are downloaded. The
/// server gives them only to teams that sent enough match forms at the event
/// ([AllTeamsNotOpen]).
class AllTeamsDataService {
  AllTeamsDataService._();
  static final instance = AllTeamsDataService._();

  /// Copies kept on the device: three events, each with three kinds.
  static const keep = 9;

  /// Every so often everything is downloaded again (deleted forms are only
  /// listed by the server for 3 days).
  static const fullEvery = Duration(hours: 12);

  /// Forms saved just before the newest one seen may still appear; this
  /// much is asked again each time.
  static const overlap = Duration(minutes: 2);

  final Map<String, _EventData> _events = {};

  SupabaseClient get _client => Supabase.instance.client;

  bool get _ftc => AuthService.instance.currentUser?.isFtc ?? false;
  String _fn(String name) => _ftc ? 'ftc_$name' : name;

  String _key(int team, String competitionId, SharedForms kind) =>
      'all_teams_v2_${SupabaseConfig.projectRef}_${_ftc ? 'ftc' : 'frc'}'
      '${team}_${competitionId}_${kind.kind}';

  /// The name of V2.2.1, so the copies of older versions are removed too.
  String get _indexKey => 'all_teams_v1_${SupabaseConfig.projectRef}_index';

  /// The forms of every team for [competitionId]. Offline, the saved
  /// copy ([AllTeamsData.savedCopy]). Throws [AllTeamsNotOpen], or a
  /// [StateError] when nothing can be shown.
  Future<AllTeamsData> load(
    String competitionId, {
    SharedForms kind = SharedForms.match,
    bool refresh = false,
  }) async {
    final user = AuthService.instance.currentUser;
    final account = await AuthService.instance.teamCredentials();
    if (user == null || account == null) return AllTeamsData(const []);
    final key = _key(user.teamNumber, competitionId, kind);
    final data = _events[key] ??= await _readSaved(key, kind) ?? _EventData({});
    final fetched = data.fetchedAt;
    if (!refresh &&
        fetched != null &&
        DateTime.now().difference(fetched) < const Duration(minutes: 2)) {
      return AllTeamsData(data.list, updatedAt: fetched);
    }
    try {
      await _download(data, competitionId, kind, account);
      data.fetchedAt = DateTime.now();
      // The team stopped sharing meanwhile: nothing stays on the device.
      if (identical(_events[key], data)) await _save(key, data);
      return AllTeamsData(data.list, updatedAt: data.fetchedAt);
    } on PostgrestException catch (error) {
      if (error.code == '42501' && error.message.contains('match forms')) {
        final needed =
            int.tryParse(RegExp(r'\d+').firstMatch(error.message)?[0] ?? '') ??
                4;
        throw AllTeamsNotOpen(await _teamForms(competitionId, account), needed);
      }
      if (error.code == 'PGRST202' || error.code == '42883') {
        throw StateError(
          'The server needs an update for this version of the app. Ask your team Leader.',
        );
      }
      return _offline(data);
    } catch (_) {
      return _offline(data);
    }
  }

  AllTeamsData _offline(_EventData data) {
    if (data.rows.isEmpty && data.fetchedAt == null) {
      throw StateError(
        'Could not load the forms of all teams. Check your internet connection.',
      );
    }
    return AllTeamsData(data.list, updatedAt: data.fetchedAt, savedCopy: true);
  }

  Future<int> _teamForms(
    String competitionId,
    ({String userId, String password}) account,
  ) async {
    try {
      final result = await _client.rpc(_fn('network_status'), params: {
        'p_user_id': account.userId,
        'p_password': account.password,
        'p_competition': competitionId,
      }).timeout(const Duration(seconds: 15));
      final map = (result is String ? json.decode(result) : result) as Map;
      return (map['team_forms'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _download(
    _EventData data,
    String competitionId,
    SharedForms kind,
    ({String userId, String password}) account,
  ) async {
    final cursor = DateTime.tryParse(data.cursor ?? '');
    final since = cursor?.subtract(overlap).toUtc().toIso8601String();
    final changes = Map<String, dynamic>.from(await _ask(
        'shared_forms_changes',
        {
          'p_competition': competitionId,
          'p_since': since,
        },
        account) as Map);
    final state = changes['state']?.toString();
    final full = since == null ||
        data.fullAt == null ||
        // A team said Yes or No: other forms, and names come or go.
        state != data.state ||
        DateTime.now().difference(data.fullAt!) >= fullEvery;
    final rows =
        await _changes(competitionId, kind, account, full ? null : since);
    final gone = full
        ? const <String>{}
        : {
            for (final id in changes[kind.kind] as List? ?? const [])
              id.toString(),
          };
    final next = full ? <String, Map<String, dynamic>>{} : data.rows;
    applyChanges(next, rows, gone, id: kind.id);
    data.state = state;
    if (full) {
      data.rows
        ..clear()
        ..addAll(next);
      data.fullAt = DateTime.now();
    }
    final newest = newestUpdate(rows);
    if (newest != null &&
        (data.cursor == null ||
            DateTime.parse(newest).isAfter(DateTime.parse(data.cursor!)))) {
      data.cursor = newest;
    }
    data.cursor ??= DateTime.utc(2000).toIso8601String();
  }

  /// Adds the downloaded [rows] to [into] (a newer form of the same robot
  /// and match by the same scout replaces the older one) and removes the
  /// [gone] forms.
  static void applyChanges(
    Map<String, Map<String, dynamic>> into,
    List<Map<String, dynamic>> rows,
    Set<String> gone, {
    String id = 'ID',
  }) {
    for (final row in rows) {
      final key = row[id].toString();
      final unique = row['uniqueKey'];
      if (unique != null) {
        into.removeWhere((k, r) => k != key && r['uniqueKey'] == unique);
      }
      into[key] = row;
    }
    for (final key in gone) {
      into.remove(key);
    }
  }

  /// The newest updated_at of [rows], as the server wrote it.
  static String? newestUpdate(List<Map<String, dynamic>> rows) {
    String? newest;
    DateTime? newestAt;
    for (final row in rows) {
      final text = row['updated_at']?.toString();
      final at = text == null ? null : DateTime.tryParse(text);
      if (at != null && (newestAt == null || at.isAfter(newestAt))) {
        newest = text;
        newestAt = at;
      }
    }
    return newest;
  }

  Future<Object?> _ask(
    String function,
    Map<String, dynamic> params,
    ({String userId, String password}) account,
  ) =>
      _client.rpc(_fn(function), params: {
        'p_user_id': account.userId,
        'p_password': account.password,
        ...params,
      }).timeout(const Duration(seconds: 30));

  Future<List<Map<String, dynamic>>> _changes(
    String competitionId,
    SharedForms kind,
    ({String userId, String password}) account,
    String? since,
  ) async {
    const page = 1000;
    final all = <Map<String, dynamic>>[];
    Object? afterAt;
    Object? afterId;
    while (true) {
      final rows = await _ask(
          'shared_forms_since',
          {
            'p_competition': competitionId,
            'p_kind': kind.kind,
            'p_since': since,
            'p_after_at': afterAt,
            'p_after_id': afterId,
            'p_limit': page,
          },
          account) as List;
      for (final row in rows) {
        if (row is Map) all.add(Map<String, dynamic>.from(row));
      }
      if (rows.length < page || all.isEmpty) break;
      afterAt = all.last['updated_at'];
      afterId = all.last[kind.id];
    }
    return all;
  }

  Future<_EventData?> _readSaved(String key, SharedForms kind) async {
    try {
      final text = await BlobStore.instance.read(key);
      if (text == null) return null;
      return _EventData.fromJson(
          Map<String, dynamic>.from(json.decode(text) as Map), kind);
    } catch (_) {
      return null;
    }
  }

  /// Saves the copy and keeps only the [keep] newest ones.
  Future<void> _save(String key, _EventData data) async {
    final store = BlobStore.instance;
    try {
      await store.write(key, json.encode(data.toJson()));
      final index = await _index();
      index.remove(key);
      index.insert(0, key);
      while (index.length > keep) {
        await store.delete(index.removeLast());
      }
      await store.write(_indexKey, json.encode(index));
    } catch (_) {
      // Not saved: still shown now, just not offline later.
    }
  }

  Future<List<String>> _index() async {
    try {
      final text = await BlobStore.instance.read(_indexKey);
      return text == null
          ? <String>[]
          : [for (final k in json.decode(text) as List) k.toString()];
    } catch (_) {
      return <String>[];
    }
  }

  /// Forgets everything, on the device too (when logging out).
  Future<void> clear() async {
    _events.clear();
    final store = BlobStore.instance;
    for (final key in await _index()) {
      await store.delete(key);
    }
    await store.delete(_indexKey);
  }
}
