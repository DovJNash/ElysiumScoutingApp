import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'all_teams_data_service.dart';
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

  /// The team takes part in shared scouting (V3.2). Null: no Leader chose.
  final bool? sharing;

  /// The server knows the choice (the database of V3.2).
  final bool canChoose;

  const NetworkStatus({
    this.admin = false,
    this.teamForms = 0,
    this.formsNeeded = 4,
    this.dataOpen = false,
    this.sharing,
    this.canChoose = false,
  });

  factory NetworkStatus.fromJson(Map<String, dynamic> m) => NetworkStatus(
        admin: m['admin'] == true,
        teamForms: (m['team_forms'] as num?)?.toInt() ?? 0,
        formsNeeded: (m['forms_needed'] as num?)?.toInt() ?? 4,
        dataOpen: m['data_open'] == true,
        sharing: m['sharing'] as bool?,
        canChoose: m.containsKey('sharing'),
      );

  Map<String, dynamic> toJson() => {
        'admin': admin,
        'team_forms': teamForms,
        'forms_needed': formsNeeded,
        'data_open': dataOpen,
        if (canChoose) 'sharing': sharing,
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

/// A team that said No to shared scouting.
typedef PrivateTeam = ({int number, String name});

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

  bool? _sharing;
  bool _canChoose = false;

  /// The team takes part in shared scouting. Only then the app has anything
  /// about it (V3.2).
  bool get shares => _sharing == true;

  /// The team said No: its forms and pictures are only its own.
  bool get isPrivate => _sharing == false;

  /// No Leader of the team chose yet.
  bool get asksSharing => _canChoose && _sharing == null;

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
      _apply(status);
      return status;
    } catch (e) {
      final saved = prefs.getString(_prefsKey(user.id, competition));
      if (saved != null) {
        final status = NetworkStatus.fromJson(
            Map<String, dynamic>.from(json.decode(saved) as Map));
        _apply(status);
        return status;
      }
      rethrow;
    }
  }

  /// Checks whether the account is an admin (for the account menu) and
  /// whether the team shares. The last answer counts until the new one is
  /// here.
  Future<void> refreshAdmin() async {
    final user = AuthService.instance.currentUser;
    if (user == null || user.isFtc) return;
    final asked = user.id;
    try {
      final saved = (await SharedPreferences.getInstance())
          .getString(_prefsKey(asked, ''));
      if (saved != null && AuthService.instance.currentUser?.id == asked) {
        _apply(NetworkStatus.fromJson(
            Map<String, dynamic>.from(json.decode(saved) as Map)));
      }
    } catch (_) {}
    try {
      await status('');
    } catch (_) {}
  }

  void _apply(NetworkStatus status) {
    _setAdmin(status.admin);
    _setSharing(status.sharing, status.canChoose);
  }

  void _setSharing(bool? sharing, bool canChoose) {
    if (sharing == _sharing && canChoose == _canChoose) return;
    _sharing = sharing;
    _canChoose = canChoose;
    notifyListeners();
    // The team does not share: no forms of other teams stay on the device.
    if (sharing == false) unawaited(AllTeamsDataService.instance.clear());
  }

  @visibleForTesting
  void debugSetSharing(bool? value, {bool canChoose = true}) =>
      _setSharing(value, canChoose);

  /// A Leader chooses for the whole team.
  Future<void> setSharing(bool value) async {
    await _rpc('team_sharing_set', {'p_shared': value});
    _setSharing(value, true);
    await refreshAdmin();
  }

  /// Admins: the teams that said No.
  Future<List<PrivateTeam>> privateTeams() async {
    final rows = await _rpc('admin_private_teams', {}) as List;
    return [
      for (final r in rows.cast<Map>())
        (
          number: (r['team_number'] as num).toInt(),
          name: r['team_name']?.toString() ?? '',
        ),
    ];
  }

  /// Admins: shared scouting is on again for [team].
  Future<void> turnSharingOn(int team) async {
    await _rpc('admin_team_sharing_on', {'p_team': team});
    // It can be the admin's own team.
    await refreshAdmin();
  }

  @visibleForTesting
  void debugSetAdmin(bool value) => _setAdmin(value);

  void _setAdmin(bool value) {
    if (value != _admin) {
      _admin = value;
      notifyListeners();
    }
  }

  /// Logging out: nothing of this account and its team stays.
  void forgetAdmin() => _apply(const NetworkStatus());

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
