import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import 'auth_service.dart';
import 'local_db_service.dart';
import 'team_rpc.dart';

/// Single source of truth for every screen.
///
/// Screens never talk to Supabase directly: this class keeps the local cache in
/// step with the server and notifies listeners, so every dashboard also works
/// offline with the last data it received.
///
/// V1.4.5: the first download on a phone (and one every 12 hours) takes
/// every form of the team; the ones after it only ask for the forms that
/// changed since, plus the ids of forms that were deleted. Where the
/// downloads got to is saved, so restarting the app does not start over.
/// This keeps the server's data allowance (free plan) safe at events.
///
/// The form tables are private: rows come from the team_* database functions,
/// which check the signed-in account and only return its own team's forms.
class DataRepository extends ChangeNotifier {
  static final DataRepository instance = DataRepository._internal();
  DataRepository._internal();

  static const Duration _timeout = Duration(seconds: 20);

  final LocalDbService _db = LocalDbService.instance;
  SupabaseClient get _client => Supabase.instance.client;

  List<ScoutingEntry> scouting = [];
  List<SuperScoutingEntry> superScouting = [];

  bool _pulling = false;
  bool _pullAgain = false;

  /// Server time of the newest change already downloaded, for the account
  /// in [_cursorUser]. Null: the next download takes everything.
  DateTime? _cursor;
  String? _cursorUser;
  DateTime? _lastFullPull;

  /// When [_cursor] last moved (this phone's clock), and whether a download
  /// has run [_overlap] after that, so nothing saved around the cursor can
  /// still be on its way and the overlap is no longer needed.
  DateTime _cursorMovedAt = DateTime.now();
  bool _cursorSettled = false;

  /// The server has no *_since functions yet: download everything, and look
  /// for them again every few minutes.
  bool _onlyFullPulls = false;
  DateTime? _lastSinceTry;
  static const Duration _sinceRetryEvery = Duration(minutes: 5);

  /// Right after the cursor moves, downloads ask again from a little before
  /// it, so a form saved at the same moment as that download is never
  /// missed.
  static const Duration _overlap = Duration(seconds: 30);
  static const Duration _fullPullEvery = Duration(hours: 12);

  static const String _prefsKey = 'forms_download_position_v1';
  bool _restored = false;

  Future<void> start() async {
    await reload();
    unawaited(pullRemote());
  }

  /// Picks up where the downloads got to before the app was closed, if the
  /// forms are still on this phone.
  Future<void> _restorePosition() async {
    if (_restored) return;
    _restored = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final cursor = DateTime.tryParse('${m['cursor'] ?? ''}');
      final lastFull = DateTime.tryParse('${m['lastFullPull'] ?? ''}');
      final user = m['user'] as String?;
      if (cursor == null || lastFull == null || user == null) return;
      if (scouting.isEmpty && superScouting.isEmpty) return; // start over
      _cursor = cursor;
      _cursorUser = user;
      _lastFullPull = lastFull;
      _cursorMovedAt = DateTime.now(); // the first download overlaps a bit
      _cursorSettled = false;
    } catch (_) {
      // Unreadable: the next download takes everything.
    }
  }

  Future<void> _savePosition() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cursor = _cursor;
      final lastFull = _lastFullPull;
      if (cursor == null || lastFull == null || _cursorUser == null) {
        await prefs.remove(_prefsKey);
        return;
      }
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'user': _cursorUser,
          'cursor': cursor.toUtc().toIso8601String(),
          'lastFullPull': lastFull.toUtc().toIso8601String(),
        }),
      );
    } catch (_) {}
  }

  /// Every row a *_since function returns, ordered by (updated_at, ID). Each
  /// page starts after the last row of the one before, so a form saved or
  /// deleted while a big download runs never shifts a form out of it. The
  /// server's own time text is sent back as it came, so no precision is
  /// lost (the web keeps only milliseconds).
  Future<List<Map<String, dynamic>>> _selectChanges(
    String function,
    ({String userId, String password}) account,
    String? since,
  ) async {
    const page = 1000;
    final all = <Map<String, dynamic>>[];
    Object? afterAt;
    Object? afterId;
    while (true) {
      final rows = List<Map<String, dynamic>>.from(
        await _client
            .rpc(
              teamFunction(function),
              params: {
                'p_user_id': account.userId,
                'p_password': account.password,
                'p_since': since,
                'p_after_at': afterAt,
                'p_after_id': afterId,
              },
            )
            .order('updated_at', ascending: true)
            .order('ID', ascending: true)
            .limit(page)
            .timeout(_timeout) as List,
      );
      all.addAll(rows);
      if (rows.length < page) break;
      afterAt = rows.last['updated_at'];
      afterId = rows.last['ID'];
    }
    return all;
  }

  /// Every row a team_* function returns, in pages so the 1000-row API limit
  /// can never truncate it.
  Future<List<Map<String, dynamic>>> _selectAll(
    String function,
    ({String userId, String password}) account, {
    Map<String, dynamic> extra = const {},
    String orderBy = 'ID',
  }) async {
    const page = 1000;
    final all = <Map<String, dynamic>>[];
    var from = 0;
    while (true) {
      final rows = await _client
          .rpc(
            teamFunction(function),
            params: {
              'p_user_id': account.userId,
              'p_password': account.password,
              ...extra,
            },
          )
          .order(orderBy, ascending: true)
          .range(from, from + page - 1)
          .timeout(_timeout);
      all.addAll(List<Map<String, dynamic>>.from(rows as List));
      if (rows.length < page) break;
      from += page;
    }
    return all;
  }

  /// Downloads the server state into the local cache.
  /// Returns null on success, otherwise the error (e.g. offline).
  Future<Object?> pullRemote() async {
    if (_pulling) {
      _pullAgain = true; // something changed while we were downloading
      return null;
    }
    _pulling = true;
    Object? error;
    try {
      do {
        _pullAgain = false;
        await _pullOnce();
      } while (_pullAgain);
    } catch (e) {
      error = e; // No connection - keep showing cached data.
    } finally {
      _pulling = false;
    }
    return error;
  }

  Future<void> _pullOnce() async {
    final account = await AuthService.instance.teamCredentials();
    if (account == null) return; // signed out: keep the cached data
    await _restorePosition();
    if (_cursorUser != account.userId) {
      _cursor = null; // another account: start from a full download
      _cursorUser = account.userId;
    }
    final now = DateTime.now();
    final due = _lastFullPull == null ||
        now.difference(_lastFullPull!) >= _fullPullEvery;
    if (_cursor == null || due || _onlyFullPulls) {
      await _fullPull(account);
    } else {
      await _changesPull(account, _cursor!);
    }
  }

  /// Newest change time among [rows] (server time), or [current].
  static DateTime? newestChange(
    Iterable<Map<String, dynamic>> rows,
    String column,
    DateTime? current,
  ) {
    var newest = current;
    for (final r in rows) {
      final t = DateTime.tryParse('${r[column] ?? ''}');
      if (t != null && (newest == null || t.isAfter(newest))) newest = t;
    }
    return newest;
  }

  /// Ids of [deletions] of one kind of form that are still gone. Sending a
  /// form again deletes the old copy and saves it again (often with the same
  /// id), so a deletion older than a save of the same id in [changed] is
  /// left out.
  static Set<String> deletedIds(
    List<Map<String, dynamic>> deletions,
    List<Map<String, dynamic>> changed, {
    required bool superForms,
  }) {
    final savedAt = <String, DateTime>{};
    for (final r in changed) {
      final t = DateTime.tryParse('${r['updated_at'] ?? ''}');
      if (t != null) savedAt['${r['ID']}'] = t;
    }
    final ids = <String>{};
    for (final d in deletions) {
      if ((d['kind'] == 'super') != superForms) continue;
      final id = '${d['record_id']}';
      final deletedAt = DateTime.tryParse('${d['deleted_at'] ?? ''}');
      final saved = savedAt[id];
      if (saved != null && deletedAt != null && !deletedAt.isAfter(saved)) {
        continue; // saved again after it was deleted
      }
      ids.add(id);
    }
    return ids;
  }

  static bool _missingFunction(Object e) =>
      e is PostgrestException && (e.code == 'PGRST202' || e.code == '42883');

  Future<void> _fullPull(({String userId, String password}) account) async {
    var useSince = !_onlyFullPulls ||
        _lastSinceTry == null ||
        DateTime.now().difference(_lastSinceTry!) >= _sinceRetryEvery;
    if (useSince) _lastSinceTry = DateTime.now();
    for (var attempt = 0; attempt < 3; attempt++) {
      final version = _db.writeVersion;
      List<Map<String, dynamic>> s;
      List<Map<String, dynamic>> ss;
      if (useSince) {
        try {
          s = await _selectChanges('team_scouting_since', account, null);
          ss = await _selectChanges('team_super_scouting_since', account, null);
          _onlyFullPulls = false;
        } catch (e) {
          if (!_missingFunction(e)) rethrow;
          _onlyFullPulls = true; // older server: the full download it is
          useSince = false;
          continue;
        }
      } else {
        s = await _selectAll('team_scouting', account);
        ss = await _selectAll('team_super_scouting', account);
      }
      final a = await _db.replaceSyncedScouting(s, version);
      final b = await _db.replaceSyncedSuperScouting(ss, version);
      if (a && b) {
        _lastFullPull = DateTime.now();
        _cursorMovedAt = DateTime.now();
        _cursorSettled = false;
        // An empty team still gets a cursor: everything after it is new.
        _cursor = useSince
            ? newestChange(
                  ss,
                  'updated_at',
                  newestChange(s, 'updated_at', null),
                ) ??
                DateTime.utc(2000)
            : null;
        await _savePosition();
        break;
      }
      // otherwise a local write happened: download again
    }
    await reload();
  }

  Future<void> _changesPull(
    ({String userId, String password}) account,
    DateTime cursor,
  ) async {
    final startedAt = DateTime.now();
    // Settled: start just after the cursor (the web keeps only milliseconds,
    // so starting at it would fetch the newest form again every time).
    final from = _cursorSettled
        ? cursor.add(const Duration(milliseconds: 1))
        : cursor.subtract(_overlap);
    final since = from.toUtc().toIso8601String();
    for (var attempt = 0; attempt < 3; attempt++) {
      final version = _db.writeVersion;
      final s = await _selectChanges('team_scouting_since', account, since);
      final ss =
          await _selectChanges('team_super_scouting_since', account, since);
      // Deletions are only ever added (old ones leave days later), so
      // plain pages in time order are stable.
      final gone = await _selectAll(
        'team_deleted_forms_since',
        account,
        extra: {'p_since': since},
        orderBy: 'deleted_at',
      );
      if (s.isEmpty && ss.isEmpty && gone.isEmpty) {
        _settleCursor(startedAt);
        return; // nothing new
      }
      final goneScouting = deletedIds(gone, s, superForms: false);
      final goneSuper = deletedIds(gone, ss, superForms: true);
      final a = await _db.mergeSyncedScouting(s, goneScouting, version);
      final b = await _db.mergeSyncedSuperScouting(ss, goneSuper, version);
      if (a && b) {
        final newest = newestChange(
          gone,
          'deleted_at',
          newestChange(ss, 'updated_at', newestChange(s, 'updated_at', cursor)),
        )!;
        if (newest.isAfter(cursor)) {
          _cursor = newest;
          _cursorMovedAt = DateTime.now();
          _cursorSettled = false;
          await _savePosition();
        } else {
          _settleCursor(startedAt);
        }
        break;
      }
    }
    await reload();
  }

  /// A download that started [_overlap] after the cursor moved saw
  /// everything up to the cursor: later ones can start right at it.
  void _settleCursor(DateTime startedAt) {
    if (startedAt.difference(_cursorMovedAt) >= _overlap) {
      _cursorSettled = true;
    }
  }

  Future<void> reload() async {
    final pending = (await _db.getPendingDeletions())
        .map((e) => e['recordId'] as String)
        .toSet();

    final s = (await _db.getAllScouting())
        .where((e) => !pending.contains(e.id))
        .toList()
      ..sort((a, b) => b.createdAtTime.compareTo(a.createdAtTime));
    final ss = (await _db.getAllSuperScouting())
        .where((e) => !pending.contains(e.id))
        .toList()
      ..sort((a, b) => b.createdAtTime.compareTo(a.createdAtTime));

    scouting = s;
    superScouting = ss;
    notifyListeners();
  }
}
