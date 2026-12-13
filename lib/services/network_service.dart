import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';

/// What the account can do in the shared scouting network at one event
/// (V2.2.1 beta).
class NetworkStatus {
  final bool admin;
  final bool coordinator;

  /// Match forms the team's scouts sent at the event, and how many open
  /// all teams' data.
  final int teamForms;
  final int formsNeeded;
  final bool dataOpen;

  /// Scouts the event asks of each team for the shared plan.
  final int scoutsPerTeam;

  /// The team's scouts in the shared plan (account ids).
  final Set<String> pool;

  /// The event's coordinators: (name, team).
  final List<(String, int)> coordinators;

  const NetworkStatus({
    this.admin = false,
    this.coordinator = false,
    this.teamForms = 0,
    this.formsNeeded = 10,
    this.dataOpen = false,
    this.scoutsPerTeam = 2,
    this.pool = const {},
    this.coordinators = const [],
  });

  factory NetworkStatus.fromJson(Map<String, dynamic> m) => NetworkStatus(
        admin: m['admin'] == true,
        coordinator: m['coordinator'] == true,
        teamForms: (m['team_forms'] as num?)?.toInt() ?? 0,
        formsNeeded: (m['forms_needed'] as num?)?.toInt() ?? 10,
        dataOpen: m['data_open'] == true,
        scoutsPerTeam: (m['scouts_per_team'] as num?)?.toInt() ?? 2,
        pool: {
          for (final id in (m['pool'] as List? ?? const [])) id.toString()
        },
        coordinators: [
          for (final c in (m['coordinators'] as List? ?? const []))
            if (c is Map)
              (c['name'].toString(), (c['team'] as num?)?.toInt() ?? 0),
        ],
      );

  Map<String, dynamic> toJson() => {
        'admin': admin,
        'coordinator': coordinator,
        'team_forms': teamForms,
        'forms_needed': formsNeeded,
        'data_open': dataOpen,
        'scouts_per_team': scoutsPerTeam,
        'pool': pool.toList(),
        'coordinators': [
          for (final (name, team) in coordinators) {'name': name, 'team': team},
        ],
      };
}

/// A scout a team gave to an event's shared plan.
class PoolScout {
  final String id;
  final String name;
  final int team;
  const PoolScout(this.id, this.name, this.team);
}

/// A new team waiting for an admin.
class TeamRequest {
  final int id;
  final int teamNumber;
  final String teamName;
  final String contactName;
  final DateTime? createdAt;
  const TeamRequest(this.id, this.teamNumber, this.teamName, this.contactName,
      this.createdAt);
}

/// The shared scouting network (V2.2.1 beta): coordinators and their shared
/// plan, the scouts each team gives, admins, and new teams.
class NetworkService extends ChangeNotifier {
  NetworkService._();
  static final instance = NetworkService._();

  SupabaseClient get _client => Supabase.instance.client;

  bool _admin = false;

  /// The account is an admin (from the last answer of the server; kept on
  /// the device).
  bool get isAdmin => _admin;

  String _prefsKey(String userId, String competition) =>
      'network_status_${userId}_$competition';

  Future<({String userId, String password})> _account() async {
    final account = await AuthService.instance.credentials();
    if (account == null) throw StateError('Log in again.');
    return account;
  }

  static String messageOf(Object error) {
    if (error is PostgrestException) {
      if (error.code == 'PGRST202' || error.code == '42883') {
        return 'The server needs an update for this version of the app.';
      }
      return error.message;
    }
    if (error is StateError) return error.message;
    return 'Could not reach the server. Check your internet connection.';
  }

  Future<Object?> _rpc(String function, Map<String, dynamic> params) async {
    final account = await _account();
    return _client.rpc(function, params: {
      'p_user_id': account.userId,
      'p_password': account.password,
      ...params,
    }).timeout(const Duration(seconds: 20));
  }

  /// The account's status at [competition] ('' = only whether it is an
  /// admin). Offline, the last saved answer.
  Future<NetworkStatus> status(String competition) async {
    final user = AuthService.instance.currentUser;
    if (user == null || user.isFtc) return const NetworkStatus();
    final prefs = await SharedPreferences.getInstance();
    try {
      final result =
          await _rpc('network_status', {'p_competition': competition});
      final map = Map<String, dynamic>.from(
          (result is String ? json.decode(result) : result) as Map);
      final status = NetworkStatus.fromJson(map);
      await prefs.setString(
          _prefsKey(user.id, competition), json.encode(status.toJson()));
      _setAdmin(status.admin);
      return status;
    } catch (e) {
      final saved = prefs.getString(_prefsKey(user.id, competition));
      if (saved != null) {
        final status = NetworkStatus.fromJson(
            Map<String, dynamic>.from(json.decode(saved) as Map));
        _setAdmin(status.admin);
        return status;
      }
      rethrow;
    }
  }

  /// Checks whether the account is an admin (for the account menu).
  Future<void> refreshAdmin() async {
    try {
      await status('');
    } catch (_) {}
  }

  void _setAdmin(bool value) {
    if (value != _admin) {
      _admin = value;
      notifyListeners();
    }
  }

  /// Logging out: no longer an admin on this device.
  void forgetAdmin() => _setAdmin(false);

  /// Leader: the team's scouts for the event's shared plan.
  Future<void> setPool(String competition, Set<String> userIds) async {
    await _rpc('leader_set_event_pool', {
      'p_competition': competition,
      'p_user_ids': userIds.toList()..sort(),
    });
  }

  /// Coordinator: every team's scouts for the event.
  Future<List<PoolScout>> coordinatorPool(String competition) async {
    final rows = await _rpc('coordinator_event_pool', {
      'p_competition': competition,
    }) as List;
    return [
      for (final r in rows.cast<Map>())
        PoolScout(r['user_id'].toString(), r['user_name'].toString(),
            (r['team_number'] as num).toInt()),
    ];
  }

  Future<void> setScoutsPerTeam(String competition, int count) async {
    await _rpc('coordinator_set_scouts_per_team', {
      'p_competition': competition,
      'p_count': count,
    });
  }

  /// Coordinator: saves the shared plan. [clear]: the matches ("qm_1_12")
  /// whose earlier shared assignments are replaced.
  Future<int> saveSharedPlan(
    String competition, {
    required List<String> clear,
    required List<Map<String, dynamic>> rows,
  }) async {
    final result = await _rpc('coordinator_save_shared_plan', {
      'p_competition': competition,
      'p_clear': clear,
      'p_rows': rows,
    });
    return (result as num?)?.toInt() ?? 0;
  }

  /// Anyone (no account needed): ask to add a team.
  Future<void> requestTeam({
    required int teamNumber,
    required String teamName,
    required String contactName,
    required String leaderCode,
    required String strategyCode,
    required String scouterCode,
  }) async {
    await _client.rpc('request_team_signup', params: {
      'p_team_number': teamNumber,
      'p_team_name': teamName,
      'p_contact_name': contactName,
      'p_leader_code': leaderCode,
      'p_strategy_code': strategyCode,
      'p_scouter_code': scouterCode,
    }).timeout(const Duration(seconds: 20));
  }

  Future<List<TeamRequest>> teamRequests() async {
    final rows = await _rpc('admin_team_requests', {}) as List;
    return [
      for (final r in rows.cast<Map>())
        TeamRequest(
          (r['id'] as num).toInt(),
          (r['team_number'] as num).toInt(),
          r['team_name'].toString(),
          r['contact_name'].toString(),
          DateTime.tryParse(r['created_at']?.toString() ?? ''),
        ),
    ];
  }

  Future<void> decideTeamRequest(int id, {required bool approve}) async {
    await _rpc('admin_decide_team_request', {'p_id': id, 'p_approve': approve});
  }

  Future<List<PoolScout>> coordinators(String competition) async {
    final rows = await _rpc('admin_event_coordinators', {
      'p_competition': competition,
    }) as List;
    return [
      for (final r in rows.cast<Map>())
        PoolScout(r['user_id'].toString(), r['user_name'].toString(),
            (r['team_number'] as num).toInt()),
    ];
  }

  Future<void> setCoordinator(String competition, String name,
      {required bool add}) async {
    await _rpc('admin_set_coordinator', {
      'p_competition': competition,
      'p_name': name,
      'p_add': add,
    });
  }
}
