import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../models/scouting_entry.dart';
import 'auth_service.dart';
import 'blob_store.dart';

/// All teams' data is not open to this team yet: its scouts sent
/// [teamForms] of the [needed] match forms at the event.
class AllTeamsNotOpen implements Exception {
  final int teamForms;
  final int needed;
  const AllTeamsNotOpen(this.teamForms, this.needed);
}

/// The match forms of every team at one event.
class AllTeamsData {
  final List<ScoutingEntry> entries;

  /// When they were last downloaded.
  final DateTime? updatedAt;

  /// The server could not be reached: this is the copy saved on the device.
  final bool savedCopy;

  const AllTeamsData(this.entries, {this.updatedAt, this.savedCopy = false});
}

class _EventData {
  /// Server rows by form ID.
  final Map<String, Map<String, dynamic>> rows;

  /// The newest updated_at seen, as the server wrote it.
  String? cursor;
  DateTime? fullAt;
  DateTime? fetchedAt;

  _EventData(this.rows, {this.cursor, this.fullAt, this.fetchedAt});

  List<ScoutingEntry> get entries => [
        for (final row in rows.values)
          ScoutingEntry.fromMap(Map<String, dynamic>.from(row),
              overrideSynced: true),
      ];

  Map<String, dynamic> toJson() => {
        'rows': rows.values.toList(),
        'cursor': cursor,
        'fullAt': fullAt?.toIso8601String(),
        'fetchedAt': fetchedAt?.toIso8601String(),
      };

  static _EventData fromJson(Map<String, dynamic> m) => _EventData(
        {
          for (final r in (m['rows'] as List? ?? const []))
            if (r is Map) r['ID'].toString(): Map<String, dynamic>.from(r),
        },
        cursor: m['cursor'] as String?,
        fullAt: DateTime.tryParse(m['fullAt']?.toString() ?? ''),
        fetchedAt: DateTime.tryParse(m['fetchedAt']?.toString() ?? ''),
      );
}

/// Match forms of every team at one event (the "All teams" data view).
///
/// V2.2.1: they are saved on the device (without scouter names), so they
/// stay at a venue with no signal, and after the first download only the
/// forms that changed are downloaded. The server gives them only to teams
/// that sent enough match forms at the event ([AllTeamsNotOpen]).
class AllTeamsDataService {
  AllTeamsDataService._();
  static final instance = AllTeamsDataService._();

  /// Events kept on the device.
  static const keepEvents = 3;

  /// Every so often everything is downloaded again (deleted forms are only
  /// listed by the server for 3 days).
  static const fullEvery = Duration(hours: 12);

  /// Forms saved just before the newest one seen may still appear; this
  /// much is asked again each time.
  static const overlap = Duration(minutes: 2);

  final Map<String, _EventData> _events = {};

  SupabaseClient get _client => Supabase.instance.client;

  String _key(int team, String competitionId) =>
      'all_teams_v1_${SupabaseConfig.projectRef}_${team}_$competitionId';
  String get _indexKey => 'all_teams_v1_${SupabaseConfig.projectRef}_index';

  /// The match forms of every team for [competitionId]. Offline, the saved
  /// copy ([AllTeamsData.savedCopy]). Throws [AllTeamsNotOpen], or a
  /// [StateError] when nothing can be shown.
  Future<AllTeamsData> load(
    String competitionId, {
    bool refresh = false,
  }) async {
    final user = AuthService.instance.currentUser;
    final account = await AuthService.instance.credentials();
    if (user == null || account == null) return const AllTeamsData([]);
    final key = _key(user.teamNumber, competitionId);
    final data = _events[key] ??= await _readSaved(key) ?? _EventData({});
    final fetched = data.fetchedAt;
    if (!refresh &&
        fetched != null &&
        DateTime.now().difference(fetched) < const Duration(minutes: 2)) {
      return AllTeamsData(data.entries, updatedAt: fetched);
    }
    try {
      await _download(data, competitionId, account);
      data.fetchedAt = DateTime.now();
      await _save(key, data);
      return AllTeamsData(data.entries, updatedAt: data.fetchedAt);
    } on PostgrestException catch (error) {
      if (error.code == '42501' && error.message.contains('match forms')) {
        final needed =
            int.tryParse(RegExp(r'\d+').firstMatch(error.message)?[0] ?? '') ??
                10;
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
    return AllTeamsData(data.entries,
        updatedAt: data.fetchedAt, savedCopy: true);
  }

  Future<int> _teamForms(
    String competitionId,
    ({String userId, String password}) account,
  ) async {
    try {
      final result = await _client.rpc('network_status', params: {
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
    ({String userId, String password}) account,
  ) async {
    final full = data.cursor == null ||
        data.fullAt == null ||
        DateTime.now().difference(data.fullAt!) >= fullEvery;
    String? since;
    if (!full) {
      final cursor = DateTime.tryParse(data.cursor!);
      since = cursor?.subtract(overlap).toUtc().toIso8601String();
    }
    final rows = await _changes(competitionId, account, since);
    final gone = since == null
        ? const <String>{}
        : await _deleted(competitionId, account, since);
    final next = full ? <String, Map<String, dynamic>>{} : data.rows;
    applyChanges(next, rows, gone);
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
    Set<String> gone,
  ) {
    for (final row in rows) {
      final id = row['ID'].toString();
      final unique = row['uniqueKey'];
      if (unique != null) {
        into.removeWhere((k, r) => k != id && r['uniqueKey'] == unique);
      }
      into[id] = row;
    }
    for (final id in gone) {
      into.remove(id);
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

  Future<List<Map<String, dynamic>>> _changes(
    String competitionId,
    ({String userId, String password}) account,
    String? since,
  ) async {
    const page = 1000;
    final all = <Map<String, dynamic>>[];
    Object? afterAt;
    Object? afterId;
    while (true) {
      final rows = await _client.rpc('all_teams_scouting_since', params: {
        'p_user_id': account.userId,
        'p_password': account.password,
        'p_competition': competitionId,
        'p_since': since,
        'p_after_at': afterAt,
        'p_after_id': afterId,
        'p_limit': page,
      }).timeout(const Duration(seconds: 30)) as List;
      for (final row in rows) {
        if (row is Map) all.add(Map<String, dynamic>.from(row));
      }
      if (rows.length < page || all.isEmpty) break;
      afterAt = all.last['updated_at'];
      afterId = all.last['ID'];
    }
    return all;
  }

  Future<Set<String>> _deleted(
    String competitionId,
    ({String userId, String password}) account,
    String since,
  ) async {
    final rows = await _client.rpc('all_teams_deleted_since', params: {
      'p_user_id': account.userId,
      'p_password': account.password,
      'p_competition': competitionId,
      'p_since': since,
    }).timeout(const Duration(seconds: 20)) as List;
    return {for (final r in rows.cast<Map>()) r['record_id'].toString()};
  }

  Future<_EventData?> _readSaved(String key) async {
    try {
      final text = await BlobStore.instance.read(key);
      if (text == null) return null;
      return _EventData.fromJson(
          Map<String, dynamic>.from(json.decode(text) as Map));
    } catch (_) {
      return null;
    }
  }

  /// Saves the event and keeps only the [keepEvents] newest events.
  Future<void> _save(String key, _EventData data) async {
    final store = BlobStore.instance;
    try {
      await store.write(key, json.encode(data.toJson()));
      final index = await _index();
      index.remove(key);
      index.insert(0, key);
      while (index.length > keepEvents) {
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
