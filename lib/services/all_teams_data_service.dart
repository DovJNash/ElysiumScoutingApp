import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/scouting_entry.dart';
import 'auth_service.dart';

/// Match forms of every team at one event (the "All teams" data view). They
/// are read from the server when the view opens and kept in memory only;
/// the forms of other teams are never stored on this device.
class AllTeamsDataService {
  AllTeamsDataService._();
  static final instance = AllTeamsDataService._();

  final Map<String, ({DateTime at, List<ScoutingEntry> entries})> _cache = {};

  /// The match forms of every team for [competitionId]. Throws when the
  /// server cannot be reached and nothing was loaded before.
  Future<List<ScoutingEntry>> load(
    String competitionId, {
    bool refresh = false,
  }) async {
    final cached = _cache[competitionId];
    if (!refresh &&
        cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 2)) {
      return cached.entries;
    }
    final account = await AuthService.instance.credentials();
    if (account == null) return const [];
    try {
      final entries = <ScoutingEntry>[];
      const page = 1000;
      var from = 0;
      while (true) {
        final rows = await Supabase.instance.client
            .rpc(
              'all_teams_scouting',
              params: {
                'p_user_id': account.userId,
                'p_password': account.password,
                'p_competition': competitionId,
              },
            )
            .range(from, from + page - 1)
            .timeout(const Duration(seconds: 25));
        final list = rows as List;
        for (final row in list) {
          if (row is Map) {
            entries.add(
              ScoutingEntry.fromMap(
                Map<String, dynamic>.from(row),
                overrideSynced: true,
              ),
            );
          }
        }
        if (list.length < page) break;
        from += page;
      }
      _cache[competitionId] = (at: DateTime.now(), entries: entries);
      return entries;
    } on PostgrestException catch (error) {
      if (cached != null) return cached.entries;
      if (error.code == 'PGRST202' || error.message.contains('all_teams')) {
        throw StateError(
          'The server needs an update for this version of the app. Ask your team Leader.',
        );
      }
      rethrow;
    } catch (_) {
      if (cached != null) return cached.entries;
      throw StateError(
        'Could not load the forms of all teams. Check your internet connection.',
      );
    }
  }

  void clear() => _cache.clear();
}
