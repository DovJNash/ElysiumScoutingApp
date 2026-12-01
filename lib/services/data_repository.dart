import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import 'auth_service.dart';
import 'local_db_service.dart';

/// Single source of truth for every screen.
///
/// Screens never talk to Supabase directly: this class keeps the local cache in
/// step with the server (paged download on every sync) and notifies
/// listeners, so every dashboard also works offline with the last data it
/// received.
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

  Future<void> start() async {
    await reload();
    unawaited(pullRemote());
  }

  /// Every row a team_* function returns, in pages so the 1000-row API limit
  /// can never truncate it.
  Future<List<Map<String, dynamic>>> _selectAll(
    String function,
    ({String userId, String password}) account,
  ) async {
    const page = 1000;
    final all = <Map<String, dynamic>>[];
    var from = 0;
    while (true) {
      final rows = await _client
          .rpc(
            function,
            params: {
              'p_user_id': account.userId,
              'p_password': account.password,
            },
          )
          .order('ID', ascending: true)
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
    final account = await AuthService.instance.credentials();
    if (account == null) return; // signed out: keep the cached data
    for (var attempt = 0; attempt < 3; attempt++) {
      final version = _db.writeVersion;
      final s = await _selectAll('team_scouting', account);
      final ss = await _selectAll('team_super_scouting', account);
      final a = await _db.replaceSyncedScouting(s, version);
      final b = await _db.replaceSyncedSuperScouting(ss, version);
      if (a && b) break; // otherwise a local write happened: download again
    }
    await reload();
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
