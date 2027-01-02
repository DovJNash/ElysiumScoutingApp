import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'all_teams_data_service.dart';
import 'shared_plan_service.dart';
import 'network_service.dart';
import '../config/supabase_config.dart';
import '../models/user_model.dart';
import 'data_repository.dart';
import 'english_only.dart';
import 'local_db_service.dart';
import 'network_gate.dart';
import 'locale_service.dart';
import 'pit_scouting_service.dart';
import 'sync_service.dart';

/// What is filled in for a sign-up with Google (V3), except the access code.
class GoogleSignUp {
  final String program;
  final String role;
  final String name;
  final int teamNumber;
  final String teamName;

  const GoogleSignUp({
    required this.program,
    required this.role,
    required this.name,
    required this.teamNumber,
    required this.teamName,
  });

  factory GoogleSignUp.fromMap(Map<String, dynamic> m) => GoogleSignUp(
        program: Program.normalize(m['program']),
        role: UserRole.normalize('${m['role'] ?? ''}'),
        name: '${m['name'] ?? ''}',
        teamNumber: (m['teamNumber'] as num?)?.toInt() ?? 0,
        teamName: '${m['teamName'] ?? ''}',
      );

  Map<String, dynamic> toMap() => {
        'program': program,
        'role': role,
        'name': name,
        'teamNumber': teamNumber,
        'teamName': teamName,
      };
}

class AuthService extends ChangeNotifier {
  static final AuthService instance = AuthService._internal();
  AuthService._internal();

  /// Per project: a login saved for another Supabase project is never reused.
  static String get _prefsKey =>
      'current_frc_user_v3_${SupabaseConfig.projectRef}';
  UserModel? _currentUser;

  UserModel? get currentUser => _currentUser;
  bool get isAuthenticated => _currentUser != null;

  SupabaseClient get _supabase => Supabase.instance.client;

  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        _currentUser = UserModel.fromMap(
          json.decode(raw) as Map<String, dynamic>,
        );
        if (_currentUser!.id.isEmpty) _currentUser = null;
      } catch (_) {
        _currentUser = null;
      }
      notifyListeners();
    }
  }

  Future<void> _saveSession(UserModel user) async {
    _currentUser = user;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, json.encode(user.toMap()));
    // Signed in: a Google sign-up that was left open is not needed any more.
    await prefs.remove(_googlePendingKey);
    notifyListeners();
  }

  static const _credentialsKey = 'elysium_offline_credentials';
  static const _profilesKey = 'elysium_offline_profiles';

  Map<String, dynamic> _readMap(SharedPreferences prefs, String key) {
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      return Map<String, dynamic>.from(json.decode(raw) as Map);
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  /// Remembers the password AND the profile of every account that logged in
  /// on this device, so that account can log in again without internet.
  Future<void> _saveCredential({
    required String name,
    required String password,
    required UserModel user,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final id = name.trim().toLowerCase();
    final credentials = _readMap(prefs, _credentialsKey)..[id] = password;
    final profiles = _readMap(prefs, _profilesKey)..[id] = user.toMap();
    await prefs.setString(_credentialsKey, json.encode(credentials));
    await prefs.setString(_profilesKey, json.encode(profiles));
  }

  Future<void> _removeCredential(String name) async {
    final prefs = await SharedPreferences.getInstance();
    final id = name.trim().toLowerCase();
    final credentials = _readMap(prefs, _credentialsKey)..remove(id);
    final profiles = _readMap(prefs, _profilesKey)..remove(id);
    await prefs.setString(_credentialsKey, json.encode(credentials));
    await prefs.setString(_profilesKey, json.encode(profiles));
  }

  /// The account got another name (V3.2): what is saved here under the old
  /// one (sign-in, Google, fingerprint / face) goes to the new one.
  Future<void> _moveSignIn({
    required String from,
    required UserModel user,
    required String password,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final old = from.trim().toLowerCase();
    final id = user.name.trim().toLowerCase();
    final credentials = _readMap(prefs, _credentialsKey);
    final profiles = _readMap(prefs, _profilesKey);
    // Somebody else may have this name by now.
    final owner = profiles[old];
    if (owner is! Map || owner['id'] == user.id) {
      credentials.remove(old);
      profiles.remove(old);
      if (prefs.getString(_biometricKey) == old) {
        await prefs.setString(_biometricKey, id);
      }
      if (_googleNames.remove(old)) {
        _googleNames.add(id);
        await prefs.setStringList(_googleAccountsKey, _googleNames.toList());
      }
    }
    credentials[id] = password;
    profiles[id] = user.toMap();
    await prefs.setString(_credentialsKey, json.encode(credentials));
    await prefs.setString(_profilesKey, json.encode(profiles));
  }

  /// The signed-in account's id and password, for the database functions
  /// that only show or accept data of that account's team. Null when signed
  /// out (or the password is not saved on this device).
  ///
  /// Always null for an FTC account (V2.0): FRC data functions never get an
  /// FTC account's credentials, so FRC services stay idle for it.
  Future<({String userId, String password})?> credentials() async {
    final user = _currentUser;
    if (user == null || user.isFtc) return null;
    final password = await currentPassword();
    if (password == null) return null;
    return (userId: user.id, password: password);
  }

  /// The signed-in account's id and password in either program (V2.1), for
  /// functions that have an FTC copy (assignments, team members, codes).
  Future<({String userId, String password})?> teamCredentials() async {
    final user = _currentUser;
    if (user == null) return null;
    final password = await currentPassword();
    if (password == null) return null;
    return (userId: user.id, password: password);
  }

  Future<String?> currentPassword() async {
    final user = _currentUser;
    if (user == null) return null;
    final prefs = await SharedPreferences.getInstance();
    return _readMap(
      prefs,
      _credentialsKey,
    )[user.name.trim().toLowerCase()]
        ?.toString();
  }

  /// Why [password] is not allowed (null = fine): at least 5 characters and
  /// no spaces. The server checks the same rules.
  static String? passwordProblem(String password) {
    if (password.length < 5) {
      return 'The password must be at least 5 characters.';
    }
    if (RegExp(r'\s').hasMatch(password)) {
      return 'The password cannot contain spaces.';
    }
    return null;
  }

  /// Why [name] can't be a new name (null = fine): names are in English
  /// letters since V3.2.
  static String? nameProblem(String name) {
    if (name.trim().isEmpty) return 'Name cannot be empty.';
    return isEnglish(name) ? null : 'Write the name in English letters.';
  }

  /// Changes only the name, with the sign-in saved on this device.
  Future<void> renameMe(String name) async {
    final password = await currentPassword();
    if (password == null) {
      throw StateError('Your sign-in has expired. Log out and log in again.');
    }
    final problem = nameProblem(name);
    if (problem != null) throw StateError(problem);
    await updateProfile(currentPassword: password, name: name);
  }

  /// The name an admin gave this account, until the person was told.
  final ValueNotifier<String?> newName = ValueNotifier(null);

  Future<String> _nameOnServer(UserModel user, String password) async {
    final name = await _supabase.rpc(
      user.isFtc ? 'ftc_account_name' : 'account_name',
      params: {'p_user_id': user.id, 'p_password': password},
    ).timeout(const Duration(seconds: 15));
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException('No name');
    }
    return name;
  }

  static UserModel _named(UserModel user, String name) =>
      UserModel.fromMap({...user.toMap(), 'name': name});

  /// Asks for the name of the signed-in account: an admin may have changed
  /// it. The sign-in goes on under the new one.
  Future<void> refreshName() async {
    final user = _currentUser;
    final password = await currentPassword();
    if (user == null || password == null) return;
    final String name;
    try {
      name = await _nameOnServer(user, password);
    } catch (_) {
      return; // No internet, or an older server: asked again next time.
    }
    final now = _currentUser;
    if (name == user.name || now?.id != user.id || now?.name != user.name) {
      return;
    }
    final renamed = _named(user, name);
    await _moveSignIn(from: user.name, user: renamed, password: password);
    _currentUser = renamed;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, json.encode(renamed.toMap()));
    newName.value = name;
    notifyListeners();
  }

  /// The new name of an account that was signed in on this device as [name],
  /// or null.
  Future<String?> _renamedSince(String name, String password) async {
    final prefs = await SharedPreferences.getInstance();
    final id = name.trim().toLowerCase();
    final profile = _readMap(prefs, _profilesKey)[id];
    if (profile is! Map || _readMap(prefs, _credentialsKey)[id] != password) {
      return null;
    }
    try {
      final now = await _nameOnServer(
          UserModel.fromMap(Map<String, dynamic>.from(profile)), password);
      return now.trim().toLowerCase() == id ? null : now;
    } catch (_) {
      return null;
    }
  }

  /// Whether an admin turned "English names only" on.
  Future<bool> englishNamesOnly() async {
    final options =
        await _supabase.rpc('app_options').timeout(const Duration(seconds: 15));
    return options is Map && options['english_names'] == true;
  }

  Future<UserModel> updateProfile({
    required String currentPassword,
    required String name,
    String? newPassword,
  }) async {
    final user = _currentUser;
    if (user == null) {
      throw StateError('Your sign-in has expired. Log out and log in again.');
    }
    if (name.trim().isEmpty) throw ArgumentError('Name cannot be empty.');
    // A Hebrew name from before stays as long as it is not changed.
    if (name.trim() != user.name.trim() && !isEnglish(name)) {
      throw Exception('Write the name in English letters.');
    }
    if (newPassword?.isNotEmpty == true) {
      final problem = passwordProblem(newPassword!);
      if (problem != null) throw ArgumentError(problem);
    }
    final result = await _supabase.rpc(
      user.isFtc ? 'ftc_profile_update' : 'profile_update',
      params: {
        'p_user_id': user.id,
        'p_current_password': currentPassword,
        'p_new_name': name.trim(),
        'p_new_password':
            newPassword?.isNotEmpty == true ? newPassword : currentPassword,
      },
    ).timeout(const Duration(seconds: 20));
    final rows = List<Map<String, dynamic>>.from(result as List);
    if (rows.isEmpty) throw StateError('The profile update returned no user.');
    final updated = UserModel.fromRpc(rows.first, program: user.program);
    await _moveSignIn(
      from: user.name,
      user: updated,
      password:
          newPassword?.isNotEmpty == true ? newPassword! : currentPassword,
    );
    await _saveSession(updated);
    return updated;
  }

  /// Sends the forms of this account that still wait on this device, and
  /// returns how many could not be sent. Asked before the account is deleted
  /// (V3.1): its forms stay with the team, but a form that was never sent
  /// would be lost.
  Future<int> sendWaitingForms() async {
    final id = _currentUser?.id;
    if (id == null) return 0;
    await SyncService.instance.syncAll();
    await PitScoutingService.instance.syncPending();
    final db = LocalDbService.instance;
    final match = await db.getUnsyncedScouting();
    final superForms = await db.getUnsyncedSuperScouting();
    return match.where((e) => e.scouterId == id).length +
        superForms.where((e) => e.scouterId == id).length +
        PitScoutingService.instance.entries
            .where((e) => !e.isSynced && e.scouterId == id)
            .length;
  }

  Future<void> deleteAccount({required String password}) async {
    final user = _currentUser;
    if (user == null) {
      throw StateError('Your sign-in has expired. Log out and log in again.');
    }
    final deleted = await _supabase.rpc(
      user.isFtc ? 'ftc_delete_account' : 'profile_delete_account',
      params: {'p_user_id': user.id, 'p_password': password},
    ).timeout(const Duration(seconds: 20));
    if (deleted != true) throw StateError('The account was not deleted.');
    await LocalDbService.instance.removeUserRecords(user.id);
    await PitScoutingService.instance.removeUserData(user.id);
    await _removeCredential(user.name);
    _currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    await DataRepository.instance.reload();
    notifyListeners();
  }

  /// Offline login. It returns the profile of the account that was typed in
  /// (it used to return whichever account was saved as the current session -
  /// and nothing at all after a log out, so it never worked).
  Future<UserModel?> _offlineLogin({
    required String name,
    required String password,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final id = name.trim().toLowerCase();
    final expected = _readMap(prefs, _credentialsKey)[id];
    if (expected == null || expected != password) return null;

    final profile = _readMap(prefs, _profilesKey)[id];
    if (profile is Map) {
      final user = UserModel.fromMap(Map<String, dynamic>.from(profile));
      return user.id.isEmpty ? null : user;
    }
    // Accounts saved by an older version: use the saved session if it is the
    // same account.
    final sessionRaw = prefs.getString(_prefsKey);
    if (sessionRaw == null) return null;
    try {
      final user = UserModel.fromMap(
        Map<String, dynamic>.from(json.decode(sessionRaw) as Map),
      );
      return user.id.isNotEmpty && user.name.trim().toLowerCase() == id
          ? user
          : null;
    } catch (_) {
      return null;
    }
  }

  /// True only for "no connection" problems. A wrong password or a missing
  /// account must NOT fall back to the offline login.
  bool _isNetworkError(Object e) {
    if (e is PostgrestException) return false;
    return NetworkGate.isNetworkError(e) || e.toString().contains('Connection');
  }

  String _friendly(Object e) {
    if (e is PostgrestException) {
      final code = e.code ?? '';
      if (code == 'PGRST202' ||
          code == '42883' ||
          e.message.contains('schema cache')) {
        return 'The server needs an update for this version of the app. Ask your team Leader.';
      }
      if (code == '42P01' || code == 'PGRST205') {
        return 'The server needs an update for this version of the app. Ask your team Leader.';
      }
      if (e.message == 'Invalid team-specific role access code') {
        return 'The access code is not the right one for this team and role.';
      }
      return e.message;
    }
    final text = e.toString();
    if (text.contains('SocketException') ||
        text.contains('ClientException') ||
        text.contains('Failed host lookup') ||
        text.contains('XMLHttpRequest') ||
        e is TimeoutException) {
      return 'No internet connection. Logging in / signing up needs internet.';
    }
    return text.replaceFirst('Exception: ', '');
  }

  Future<UserModel> login({
    required String name,
    required String password,
  }) async {
    if (name.trim().isEmpty || password.isEmpty) {
      throw Exception('Please enter both name and password.');
    }
    try {
      // Tried even if a request failed a moment ago; without a network it
      // falls back to the login saved on this device at once.
      final res = await NetworkGate.tryNow(() => _loginRows(name, password));
      var rows = List<Map<String, dynamic>>.from(res as List);
      final renamed = rows.isEmpty ? await _renamedSince(name, password) : null;
      if (renamed != null) {
        rows = List<Map<String, dynamic>>.from(
            await _loginRows(renamed, password) as List);
      }
      if (rows.isEmpty) throw Exception(await _loginProblem(name));
      final user = UserModel.fromRpc(rows.first);
      if (renamed != null) {
        await _moveSignIn(from: name, user: user, password: password);
        newName.value = user.name;
      } else {
        await _saveCredential(name: name, password: password, user: user);
      }
      await _saveSession(user);
      return user;
    } catch (e) {
      if (_isNetworkError(e)) {
        final offline = await _offlineLogin(name: name, password: password);
        if (offline != null) {
          await _saveSession(offline);
          return offline;
        }
      }
      throw Exception(_friendly(e));
    }
  }

  /// Once names are English only, a Hebrew one can't be right any more.
  Future<String> _loginProblem(String name) async {
    try {
      if (!isEnglish(name) && await englishNamesOnly()) {
        return 'Names are in English letters now. Ask an admin for your new '
            'name.';
      }
    } catch (_) {}
    return 'Invalid name or password.';
  }

  /// FRC and FTC accounts (V2.0), or FRC only on a server from before it.
  Future<Object?> _loginRows(String name, String password) async {
    final params = {'p_name': name.trim(), 'p_password': password};
    try {
      return await _supabase
          .rpc('app_login_any', params: params)
          .timeout(const Duration(seconds: 15));
    } on PostgrestException catch (e) {
      if (e.code != 'PGRST202') rethrow;
      return await _supabase
          .rpc('app_login', params: params)
          .timeout(const Duration(seconds: 15));
    }
  }

  Future<UserModel> signUp({
    required String name,
    required String password,
    required String role,
    String roleAccessCode = '',
    int teamNumber = 0,
    String teamName = '',
    String program = Program.frc,
  }) async {
    if (name.trim().isEmpty || password.isEmpty) {
      throw Exception('Name and password cannot be empty.');
    }
    final problem = nameProblem(name) ?? passwordProblem(password);
    if (problem != null) throw Exception(problem);
    if (roleAccessCode.trim().isEmpty) {
      throw Exception('Enter the access code your team Leader gave you.');
    }
    try {
      final res = await NetworkGate.tryNow(() async => await _supabase.rpc(
            program == Program.ftc ? 'ftc_signup' : 'app_signup',
            params: {
              'p_id': const Uuid().v4(),
              'p_name': name.trim(),
              'p_password': password, // plain text, per your specification
              'p_role': UserRole.normalize(role),
              'p_code': roleAccessCode.trim(),
              'p_team_number': teamNumber,
              'p_team_name': teamName.trim(),
            },
          ).timeout(const Duration(seconds: 20)));
      final rows = List<Map<String, dynamic>>.from(res as List);
      if (rows.isEmpty) throw Exception('Sign up failed. Please try again.');
      final user = UserModel.fromRpc(rows.first, program: program);
      await _saveCredential(name: name, password: password, user: user);
      _offerQuickSignIn = true;
      await _saveSession(user);
      return user;
    } catch (e) {
      throw Exception(_friendly(e));
    }
  }

  bool _offerQuickSignIn = false;

  /// True once right after a new account was created (then false).
  bool consumeQuickSignInOffer() {
    final offer = _offerQuickSignIn;
    _offerQuickSignIn = false;
    return offer;
  }

  Future<void> logout() async {
    final user = _currentUser;
    if (user != null && isGoogleAccount) {
      // End the Google session token, unless fingerprint / face sign-in
      // still needs it.
      final biometric = await biometricAccount();
      final token = await currentPassword();
      if (biometric != user.name.trim().toLowerCase() && token != null) {
        try {
          await _supabase.rpc(
            user.isFtc ? 'ftc_end_session' : 'app_end_session',
            params: {'p_user_id': user.id, 'p_token': token},
          ).timeout(const Duration(seconds: 10));
        } catch (_) {}
      }
    }
    try {
      await _supabase.auth.signOut();
    } catch (_) {}
    _currentUser = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    // Other teams' forms are not left on a shared device (V2.2.1).
    try {
      await AllTeamsDataService.instance.clear();
      await SharedPlanService.instance.clear();
    } catch (_) {}
    NetworkService.instance.forgetAdmin();
    newName.value = null;
    notifyListeners();
  }

  // ------------------------------------------------------------ Google
  static const _googlePendingKey = 'elysium_google_pending';
  static const _googleAccountsKey = 'elysium_google_accounts';
  static const _googleRedirect = 'elysium1937://login-callback';

  /// Google sign-in works on the website and on Android.
  static bool get googleSignInAvailable =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  /// Result of the last Google step (shown on the sign-in / profile screen).
  final ValueNotifier<String?> googleMessage = ValueNotifier(null);

  /// What was filled in for a Google sign-up that did not succeed, without
  /// the access code: on the website the app starts again on the way back.
  GoogleSignUp? _failedSignUp;

  /// The sign-up to open again, once (then null).
  GoogleSignUp? takeFailedGoogleSignUp() {
    final form = _failedSignUp;
    _failedSignUp = null;
    return form;
  }

  Set<String> _googleNames = {};
  StreamSubscription<AuthState>? _authSub;

  /// Whether the signed-in account uses Google (it has no password to type).
  bool get isGoogleAccount =>
      _currentUser != null &&
      _googleNames.contains(_currentUser!.name.trim().toLowerCase());

  /// Call once at start-up (after [restoreSession]): finishes a Google
  /// sign-in when the browser comes back to the app.
  Future<void> startGoogleListener() async {
    final prefs = await SharedPreferences.getInstance();
    _googleNames =
        (prefs.getStringList(_googleAccountsKey) ?? const []).toSet();
    // Left at Google and never came back: do not keep the access code.
    final left = _readMap(prefs, _googlePendingKey);
    if (left.isNotEmpty && _tooOld(left)) await prefs.remove(_googlePendingKey);
    _authSub ??= _supabase.auth.onAuthStateChange.listen(
      (state) {
        if (state.session != null &&
            (state.event == AuthChangeEvent.signedIn ||
                state.event == AuthChangeEvent.initialSession)) {
          unawaited(_completeGoogle());
        }
      },
      onError: (Object e) {
        // Cancelled at Google, or Google refused. Not: no internet.
        if (e is AuthException && e is! AuthRetryableFetchException) {
          unawaited(_googleStopped());
        }
      },
    );
    if (_supabase.auth.currentSession != null) {
      unawaited(_completeGoogle());
    } else if (kIsWeb) {
      // The website is back from Google (or never got there) without a
      // sign-in.
      await _googleStopped();
    }
  }

  Future<void> _googleStopped() async {
    final prefs = await SharedPreferences.getInstance();
    final pending = _readMap(prefs, _googlePendingKey);
    if (pending.isEmpty) return;
    await prefs.remove(_googlePendingKey);
    if (pending['action'] == 'signup') {
      _failedSignUp = GoogleSignUp.fromMap(pending);
    }
    googleMessage.value = 'Google sign-in was not finished. Try again.';
  }

  /// A sign-up that was left open at Google for longer than this is dropped.
  static const _googleTime = Duration(minutes: 15);

  static bool _tooOld(Map<String, dynamic> pending) {
    final at = DateTime.tryParse('${pending['at']}');
    return at != null && DateTime.now().difference(at).abs() > _googleTime;
  }

  /// Opens Google. [pending] says what to do when it comes back:
  /// `{'action': 'login'}`, `{'action': 'link'}`, or 'signup' with what was
  /// filled in ([GoogleSignUp]) and the access code.
  Future<void> _startGoogle(Map<String, dynamic> pending) async {
    googleMessage.value = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _googlePendingKey,
      json.encode({...pending, 'at': DateTime.now().toIso8601String()}),
    );
    try {
      await _supabase.auth.signInWithOAuth(
        OAuthProvider.google,
        redirectTo: kIsWeb ? Uri.base.origin : _googleRedirect,
        authScreenLaunchMode: kIsWeb
            ? LaunchMode.platformDefault
            : LaunchMode.externalApplication,
      );
    } catch (e) {
      await prefs.remove(_googlePendingKey);
      throw Exception(_friendly(e));
    }
  }

  Future<void> loginWithGoogle() => _startGoogle({'action': 'login'});

  Future<void> linkGoogle() => _startGoogle({'action': 'link'});

  /// A new account without a password (V3): checked and made by the server
  /// when Google comes back.
  Future<void> signUpWithGoogle(GoogleSignUp form, String accessCode) async {
    final problem = nameProblem(form.name);
    if (problem != null) throw Exception(problem);
    if (accessCode.trim().isEmpty) {
      throw Exception('Enter the access code your team Leader gave you.');
    }
    await _startGoogle({
      ...form.toMap(),
      'action': 'signup',
      'code': accessCode.trim(),
    });
  }

  bool _completing = false;

  Future<void> _completeGoogle() async {
    if (_completing) return;
    _completing = true;
    Map<String, dynamic> pending = const {};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_googlePendingKey);
      if (raw == null) return; // not a sign-in this app started
      await prefs.remove(_googlePendingKey);
      pending = Map<String, dynamic>.from(json.decode(raw) as Map);
      switch (pending['action']) {
        case 'login':
          var rows = List<Map<String, dynamic>>.from(
            await _supabase.rpc('app_google_login') as List,
          );
          if (rows.isEmpty) {
            // An FTC account (V2.0)? Servers before it have no
            // ftc_google_login: then none.
            try {
              rows = [
                for (final row
                    in await _supabase.rpc('ftc_google_login') as List)
                  {...Map<String, dynamic>.from(row as Map), 'program': 'ftc'},
              ];
            } on PostgrestException catch (e) {
              if (e.code != 'PGRST202') rethrow;
            }
          }
          if (rows.isEmpty) {
            await _supabase.auth.signOut();
            googleMessage.value =
                'No account is linked to this Google account yet. Create an '
                'account first: you can do that with Google too.';
            return;
          }
          await _googleSignedIn(rows.first);
        case 'signup':
          if (_tooOld(pending)) {
            throw Exception('Google sign-in was not finished. Try again.');
          }
          final form = GoogleSignUp.fromMap(pending);
          final result = await _supabase.rpc(
            form.program == Program.ftc
                ? 'ftc_google_signup'
                : 'app_google_signup',
            params: {
              'p_name': form.name.trim(),
              'p_role': UserRole.normalize(form.role),
              'p_team_number': form.teamNumber,
              'p_team_name': form.teamName.trim(),
              'p_code': '${pending['code'] ?? ''}',
            },
          ).timeout(const Duration(seconds: 20));
          final rows = List<Map<String, dynamic>>.from(result as List);
          if (rows.isEmpty) {
            throw Exception('Sign up failed. Please try again.');
          }
          await _googleSignedIn({...rows.first, 'program': form.program});
        case 'link':
          final user = _currentUser;
          final password = await currentPassword();
          if (user == null || password == null) {
            throw Exception('Log in first.');
          }
          await _supabase.rpc(
            user.isFtc ? 'ftc_link_google' : 'app_link_google',
            params: {'p_user_id': user.id, 'p_password': password},
          );
          googleMessage.value = 'Google account linked. You can now log in '
              'with Google.';
      }
    } catch (e) {
      if (pending['action'] == 'signup' && _currentUser == null) {
        _failedSignUp = GoogleSignUp.fromMap(pending);
      }
      googleMessage.value = _friendly(e);
      try {
        if (_currentUser == null) await _supabase.auth.signOut();
      } catch (_) {}
    } finally {
      _completing = false;
    }
  }

  Future<void> _googleSignedIn(Map<String, dynamic> row) async {
    final user = UserModel.fromRpc(row);
    final token = row['session_token'].toString();
    final prefs = await SharedPreferences.getInstance();
    _googleNames.add(user.name.trim().toLowerCase());
    await prefs.setStringList(_googleAccountsKey, _googleNames.toList());
    await _saveCredential(name: user.name, password: token, user: user);
    await _saveSession(user);
  }

  // ------------------------------------------------- fingerprint / face
  static const _biometricKey = 'elysium_biometric_account';
  final LocalAuthentication _localAuth = LocalAuthentication();

  /// Android, iPhone and Windows Hello; not the website.
  Future<bool> biometricSupported() async {
    if (kIsWeb) return false;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.windows) {
      return false;
    }
    try {
      return await _localAuth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// The account (lower-case name) that signs in with fingerprint / face.
  Future<String?> biometricAccount() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_biometricKey);
    if (name == null) return null;
    // Only while that account's sign-in is still saved on this device.
    return _readMap(prefs, _credentialsKey).containsKey(name) ? name : null;
  }

  /// Display name of [biometricAccount] (null when off).
  Future<String?> biometricAccountName() async {
    final id = await biometricAccount();
    if (id == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final profile = _readMap(prefs, _profilesKey)[id];
    return profile is Map ? (profile['name'] ?? id).toString() : id;
  }

  /// Turns fingerprint / face sign-in on (for the signed-in account, after
  /// checking the fingerprint / face once) or off.
  Future<bool> setBiometric(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    if (!enabled) {
      await prefs.remove(_biometricKey);
      return true;
    }
    final user = _currentUser;
    if (user == null) return false;
    final ok = await _localAuth.authenticate(
      localizedReason: LocaleService.instance
          .text('Confirm it is you to turn on quick sign-in'),
    );
    if (!ok) return false;
    await prefs.setString(_biometricKey, user.name.trim().toLowerCase());
    return true;
  }

  /// Signs in the [biometricAccount] after checking the fingerprint / face.
  Future<UserModel?> loginWithBiometric() async {
    final id = await biometricAccount();
    if (id == null) return null;
    final ok = await _localAuth.authenticate(
      localizedReason:
          LocaleService.instance.text('Sign in to Elysium Scouting'),
    );
    if (!ok) return null;
    final prefs = await SharedPreferences.getInstance();
    final secret = _readMap(prefs, _credentialsKey)[id]?.toString();
    final profile = _readMap(prefs, _profilesKey)[id];
    if (secret == null) return null;
    final name = profile is Map ? (profile['name'] ?? id).toString() : id;
    return login(name: name, password: secret);
  }
}
