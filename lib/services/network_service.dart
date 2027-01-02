import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'all_teams_data_service.dart';
import 'auth_service.dart';
import 'shared_plan_service.dart';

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

  /// What the team said Yes to (V3.3). 1: match forms and robot pictures,
  /// without names (the question of V3.2, or an admin). 2: everything.
  final int level;

  /// The server knows the question of V3.3.
  final bool canChoose;

  const NetworkStatus({
    this.admin = false,
    this.teamForms = 0,
    this.formsNeeded = 4,
    this.dataOpen = false,
    this.sharing,
    this.level = 0,
    this.canChoose = false,
  });

  factory NetworkStatus.fromJson(Map<String, dynamic> m) => NetworkStatus(
        admin: m['admin'] == true,
        teamForms: (m['team_forms'] as num?)?.toInt() ?? 0,
        formsNeeded: (m['forms_needed'] as num?)?.toInt() ?? 4,
        dataOpen: m['data_open'] == true,
        sharing: m['sharing'] as bool?,
        level: (m['sharing_level'] as num?)?.toInt() ?? 0,
        canChoose: m.containsKey('sharing_level'),
      );

  Map<String, dynamic> toJson() => {
        'admin': admin,
        'team_forms': teamForms,
        'forms_needed': formsNeeded,
        'data_open': dataOpen,
        'sharing': sharing,
        if (canChoose) 'sharing_level': level,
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

/// A Leader of a team that shares, and whether they make the shared plan of
/// the event (V3.3).
typedef Coordinator = ({String id, String name, int team, bool on});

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
  int _level = 0;
  bool _canChoose = false;

  /// The team takes part in shared scouting. Only then the app has anything
  /// about it (V3.2).
  bool get shares => _sharing == true;

  /// The team said No: its forms and pictures are only its own.
  bool get isPrivate => _sharing == false;

  /// The team shares everything there is since V3.3: also the first names,
  /// Super and Pit forms, and the assignments.
  bool get sharesAll => shares && _level >= 2;

  /// No Leader of the team answered the question of V3.3 yet. A No of V3.2
  /// stays a No.
  bool get asksSharing => _canChoose && !isPrivate && !sharesAll;

  String _prefsKey(String userId, String competition) =>
      'network_status_${userId}_$competition';

  Future<({String userId, String password})> _account() async {
    final account = await AuthService.instance.teamCredentials();
    if (account == null) throw StateError('Log in again.');
    return account;
  }

  /// An FTC account uses FTC's copy of each function (V3.3).
  static String _own(String name) =>
      (AuthService.instance.currentUser?.isFtc ?? false) ? 'ftc_$name' : name;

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
    if (user == null) return const NetworkStatus();
    final prefs = await SharedPreferences.getInstance();
    try {
      final result =
          await _rpc(_own('network_status'), {'p_competition': competition});
      final map = Map<String, dynamic>.from(
          (result is String ? json.decode(result) : result) as Map);
      final status = NetworkStatus.fromJson(map);
      // Somebody else signed in meanwhile.
      if (AuthService.instance.currentUser?.id != user.id) return status;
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
    if (user == null) return;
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
    _setSharing(status.sharing, status.level, status.canChoose);
  }

  void _setSharing(bool? sharing, int level, bool canChoose) {
    if (sharing == _sharing && level == _level && canChoose == _canChoose) {
      return;
    }
    final less = level < _level;
    _sharing = sharing;
    _level = level;
    _canChoose = canChoose;
    notifyListeners();
    // The team does not share, or less than before: no forms and plans of
    // other teams stay on the device.
    if (sharing == false || less) {
      unawaited(AllTeamsDataService.instance.clear());
      unawaited(SharedPlanService.instance.clear());
    }
  }

  @visibleForTesting
  void debugSetSharing(bool? value, {int? level, bool canChoose = true}) =>
      _setSharing(value, level ?? (value == true ? 2 : 0), canChoose);

  /// A Leader chooses for the whole team.
  Future<void> setSharing(bool value) async {
    await _rpc(_own('team_sharing_answer'), {'p_shared': value});
    _setSharing(value, value ? 2 : 0, true);
    await refreshAdmin();
  }

  /// Admins: the Leaders who can make the shared plan of an event (V3.3).
  Future<List<Coordinator>> coordinators(String event,
      {required bool ftc}) async {
    final rows = await _rpc('admin_coordinators', {
      'p_program': ftc ? 'ftc' : 'frc',
      'p_competition': event,
    }) as List;
    return [
      for (final r in rows.cast<Map>())
        (
          id: r['user_id'].toString(),
          name: r['user_name'].toString(),
          team: (r['team_number'] as num).toInt(),
          on: r['coordinator'] == true,
        ),
    ];
  }

  Future<void> setCoordinator(String event, String id, bool on,
          {required bool ftc}) =>
      _rpc('admin_coordinator_set', {
        'p_program': ftc ? 'ftc' : 'frc',
        'p_competition': event,
        'p_member_id': id,
        'p_on': on,
      });

  /// Admins: the teams that said No.
  Future<List<PrivateTeam>> privateTeams({bool ftc = false}) async {
    final rows =
        await _rpc(ftc ? 'admin_ftc_private_teams' : 'admin_private_teams', {})
            as List;
    return [
      for (final r in rows.cast<Map>())
        (
          number: (r['team_number'] as num).toInt(),
          name: r['team_name']?.toString() ?? '',
        ),
    ];
  }

  /// Admins: shared scouting is on again for [team].
  Future<void> turnSharingOn(int team, {bool ftc = false}) async {
    await _rpc(ftc ? 'admin_ftc_sharing_on' : 'admin_team_sharing_on',
        {'p_team': team});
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
