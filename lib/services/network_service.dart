import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';

/// What the account can do in the shared scouting network at one event
/// (V2.2.1).
class NetworkStatus {
  final bool admin;

  /// Match forms the team's scouts sent at the event, and how many open
  /// all teams' data.
  final int teamForms;
  final int formsNeeded;
  final bool dataOpen;

  const NetworkStatus({
    this.admin = false,
    this.teamForms = 0,
    this.formsNeeded = 4,
    this.dataOpen = false,
  });

  factory NetworkStatus.fromJson(Map<String, dynamic> m) => NetworkStatus(
        admin: m['admin'] == true,
        teamForms: (m['team_forms'] as num?)?.toInt() ?? 0,
        formsNeeded: (m['forms_needed'] as num?)?.toInt() ?? 4,
        dataOpen: m['data_open'] == true,
      );

  Map<String, dynamic> toJson() => {
        'admin': admin,
        'team_forms': teamForms,
        'forms_needed': formsNeeded,
        'data_open': dataOpen,
      };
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

/// The shared scouting network (V2.2.1): all teams' data, admins, and new
/// teams.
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

  @visibleForTesting
  void debugSetAdmin(bool value) => _setAdmin(value);

  void _setAdmin(bool value) {
    if (value != _admin) {
      _admin = value;
      notifyListeners();
    }
  }

  /// Logging out: no longer an admin on this device.
  void forgetAdmin() => _setAdmin(false);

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
}
