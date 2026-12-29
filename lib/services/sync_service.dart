import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../models/user_model.dart';
import 'auth_service.dart';
import 'data_repository.dart';
import 'form_library.dart';
import 'local_db_service.dart';
import 'network_gate.dart';
import 'pick_list_service.dart';
import 'pit_scouting_service.dart';
import 'robot_photo_service.dart';
import 'team_rpc.dart';

/// Offline-first sync engine.
///  * Every form is saved locally first (always works).
///  * It is uploaded as soon as the internet is available (connectivity
///    listener + 15 s retry timer).
///  * Deletions are queued the same way and are re-checked by role on the
///    server.
class SyncService extends ChangeNotifier {
  static final SyncService instance = SyncService._internal();
  SyncService._internal();

  static const Duration _timeout = Duration(seconds: 20);

  final LocalDbService _localDb = LocalDbService.instance;
  final DataRepository _repo = DataRepository.instance;
  SupabaseClient get _supabase => Supabase.instance.client;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _periodicTimer;

  bool _isOnline = true;
  bool _isSyncing = false;
  bool _runAgain = false;
  Completer<void>? _running;
  int _pendingCount = 0;
  String? _lastError;

  bool get isOnline => _isOnline;
  bool get isSyncing => _isSyncing;
  int get pendingCount => _pendingCount;

  /// Human readable reason of the last failed sync (null = all good).
  String? get lastError => _lastError;

  Future<void> initialize() async {
    try {
      final results = await Connectivity()
          .checkConnectivity()
          .timeout(const Duration(seconds: 3));
      _isOnline = _online(results);
    } catch (_) {
      _isOnline = true; // let the real requests decide
    }
    NetworkGate.setNetworkAvailable(_isOnline);
    try {
      await _refreshPendingCount();
    } catch (_) {}

    _connectivitySub =
        Connectivity().onConnectivityChanged.listen((results) async {
      final nowOnline = _online(results);
      _isOnline = nowOnline;
      NetworkGate.setNetworkAvailable(nowOnline);
      notifyListeners();
      if (nowOnline) await syncAll();
    });

    // V3.1.2: the Wi-Fi had no internet and now it does.
    NetworkGate.offline.addListener(() {
      if (!NetworkGate.offline.value) syncAll();
    });

    // Safety net (also covers "connected to Wi-Fi but no internet").
    _periodicTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (_isOnline) syncAll();
    });

    if (_isOnline) unawaited(syncAll());
  }

  bool _online(List<ConnectivityResult> r) =>
      r.isNotEmpty && !r.contains(ConnectivityResult.none);

  Future<void> _refreshPendingCount() async {
    final s1 = await _localDb.getUnsyncedScouting();
    final s2 = await _localDb.getUnsyncedSuperScouting();
    final d = await _localDb.getPendingDeletions();
    _pendingCount = s1.length + s2.length + d.length;
    notifyListeners();
  }

  /// Saves locally first (always works), then tries once, briefly, to
  /// upload this form. Returns true if the form is already on the server.
  ///
  /// V1.4.7: Submit no longer waits for the whole sync (other forms and the
  /// download of the team's forms), which could take minutes on a bad
  /// connection. The rest of the sync runs in the background.
  ///
  /// V3.1: throws [FormNotSaved] when the device could not store the form and
  /// it did not reach the server either.
  Future<bool> submitScouting(ScoutingEntry entry) async {
    final saved = await _saveLocally(
        () => _localDb.upsertScouting(entry.copyWith(isSynced: false)));
    final synced = await _uploadNow(
      entry.scouterId,
      'submit_scouting',
      entry.toSupabaseMap(),
      () => _localDb.markScoutingSynced(entry.id),
    );
    if (!saved && !synced) throw const FormNotSaved();
    unawaited(syncAll());
    return synced;
  }

  Future<bool> submitSuperScouting(SuperScoutingEntry entry) async {
    final saved = await _saveLocally(
        () => _localDb.upsertSuperScouting(entry.copyWith(isSynced: false)));
    final synced = await _uploadNow(
      entry.scouterId,
      'submit_super_scouting',
      entry.toSupabaseMap(),
      () => _localDb.markSuperScoutingSynced(entry.id),
    );
    if (!saved && !synced) throw const FormNotSaved();
    unawaited(syncAll());
    return synced;
  }

  Future<bool> _saveLocally(Future<void> Function() save) async {
    try {
      await save();
    } catch (_) {
      return false;
    }
    await _afterLocalSave();
    return true;
  }

  Future<void> _afterLocalSave() async {
    try {
      await _repo.reload();
      await _refreshPendingCount();
    } catch (_) {}
  }

  /// One quick upload of a form that was just saved. False when offline,
  /// slow or refused: the form waits on the device for the next sync.
  Future<bool> _uploadNow(
    String scouterId,
    String function,
    Map<String, dynamic> row,
    Future<void> Function() markSynced,
  ) async {
    if (!_isOnline || NetworkGate.isOffline) return false;
    try {
      final account = await AuthService.instance.teamCredentials();
      if (account == null || account.userId != scouterId) return false;
      await _submit(function, row, account)
          .timeout(const Duration(seconds: 10));
      await markSynced();
      await _afterLocalSave();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Scouter: own Scouting forms only. Leader: any form.
  Future<void> deleteScoutingRecord({
    required ScoutingEntry entry,
    required UserModel requester,
  }) async {
    final isLeader = requester.role == UserRole.leader;
    final isOwner = entry.scouterId == requester.id;
    if (!isLeader && !isOwner) {
      throw Exception(
          'Access denied: you can only delete forms you submitted.');
    }
    await _localDb.deleteScoutingLocal(entry.id);
    await _localDb.queueDeletion(
      recordId: entry.id,
      tableName: 'Scouting',
      requesterId: requester.id,
    );
    await _repo.reload();
    await _refreshPendingCount();
    if (_isOnline) unawaited(syncAll());
  }

  /// Strategy: own Super Scouting forms only. Leader: any form.
  Future<void> deleteSuperScoutingRecord({
    required SuperScoutingEntry entry,
    required UserModel requester,
  }) async {
    final isLeader = requester.role == UserRole.leader;
    final isOwner = entry.scouterId == requester.id;
    if (!isLeader && !isOwner) {
      throw Exception('Access denied: you can only delete your own reports.');
    }
    await _localDb.deleteSuperScoutingLocal(entry.id);
    await _localDb.queueDeletion(
      recordId: entry.id,
      tableName: 'SuperScouting',
      requesterId: requester.id,
    );
    await _repo.reload();
    await _refreshPendingCount();
    if (_isOnline) unawaited(syncAll());
  }

  // --------------------------------------------------------------- helpers
  bool _isPermanentError(Object e) =>
      e is PostgrestException && e.code == '42501';

  String _describe(Object e) {
    if (e is PostgrestException) {
      final code = e.code ?? '';
      if (code == '42P01' || code == 'PGRST205' || code == 'PGRST202') {
        return 'The server needs an update for this version of the app. Ask your team Leader.';
      }
      if (code == '42501' || code == '28000') {
        return 'The server refused this account. Log out and log in again.';
      }
      return e.message;
    }
    final t = e.toString();
    if (e is TimeoutException) return 'The server did not answer in time.';
    if (t.contains('SocketException') ||
        t.contains('ClientException') ||
        t.contains('Failed host lookup') ||
        t.contains('XMLHttpRequest')) {
      return 'No connection to the server.';
    }
    return t.replaceFirst('Exception: ', '');
  }

  bool _noConnection = false;
  Timer? _retry;

  /// Decides if the bar shows a problem. The first time the server cannot be
  /// reached (the phone just woke up, or changed networks) it says nothing
  /// and tries again after a few seconds; it warns when that fails too
  /// (V3.1.4).
  void _finish(Object? error) {
    final before = _noConnection;
    _noConnection = error != null && NetworkGate.isNetworkError(error);
    _retry?.cancel();
    if (_noConnection && !before) {
      _lastError = null;
      _retry = Timer(const Duration(seconds: 5), () {
        if (_isOnline) unawaited(NetworkGate.tryNow(syncAll));
      });
      return;
    }
    _lastError = switch (error) {
      null => null,
      final String text => text,
      _ => _describe(error),
    };
  }

  @visibleForTesting
  void debugFinish(Object? error) => _finish(error);

  /// Uploads pending deletions + unsynced forms, then pulls fresh server data.
  /// Calling it while a sync is already running waits for that run (and makes
  /// sure it goes round once more), so callers always see the final state.
  Future<void> syncAll() async {
    final running = _running;
    if (running != null) {
      _runAgain = true;
      return running.future;
    }
    final c = _running = Completer<void>();
    _isSyncing = true;
    notifyListeners();

    try {
      do {
        _runAgain = false;
        await _syncOnce();
      } while (_runAgain);
    } catch (e) {
      _finish(e);
    } finally {
      _isSyncing = false;
      _running = null;
      try {
        await _refreshPendingCount();
      } catch (_) {}
      c.complete();
    }
  }

  Future<void> _syncOnce() async {
    /// The first thing that went wrong: an exception, or a text.
    Object? error;

    // Every database call is checked against the signed-in account. Forms
    // and deletions of another account on this device wait until it signs
    // in again.
    final account = await AuthService.instance.teamCredentials();

    // 1. Deletions (the role is enforced again by the database function).
    for (final del in await _localDb.getPendingDeletions()) {
      final recordId = del['recordId'] as String;
      final tableName = del['tableName'] as String;
      final requesterId = del['requesterId'] as String;
      if (account == null || account.userId != requesterId) continue;
      try {
        final allowed = await _supabase.rpc(
          teamFunction(tableName == 'Scouting'
              ? 'delete_scouting_record'
              : 'delete_super_scouting_record'),
          params: {
            'p_record_id': recordId,
            'p_requester_id': requesterId,
            'p_password': account.password,
          },
        ).timeout(_timeout);
        await _localDb.removePendingDeletion(recordId);
        if (allowed == false) {
          // The database refused (not your form / not your team). The next
          // download puts the form back, so tell the user why.
          error ??= 'The server did not allow deleting a form '
              '(it belongs to another account or team).';
        }
      } catch (e) {
        // Permission problem -> drop it (the next pull restores the record).
        // Network problem -> keep it and retry later.
        if (_isPermanentError(e)) {
          await _localDb.removePendingDeletion(recordId);
        }
        error ??= e;
      }
    }

    // 2. Upload forms one by one so a single failure never blocks the rest.
    for (final item in await _localDb.getUnsyncedScouting()) {
      if (account == null || account.userId != item.scouterId) continue;
      try {
        await _submit('submit_scouting', item.toSupabaseMap(), account);
        await _localDb.markScoutingSynced(item.id);
      } catch (e) {
        error ??= e;
      }
    }
    for (final item in await _localDb.getUnsyncedSuperScouting()) {
      if (account == null || account.userId != item.scouterId) continue;
      try {
        await _submit('submit_super_scouting', item.toSupabaseMap(), account);
        await _localDb.markSuperScoutingSynced(item.id);
      } catch (e) {
        error ??= e;
      }
    }

    // 2b. Pit scouting forms that are still waiting for upload.
    final pitError = await PitScoutingService.instance.syncPending();
    error ??= pitError;

    // The pictures of robots taken without internet (V3).
    await RobotPhotoService.instance.sendWaiting();

    // 2c. Changes of the pick list and the match plans (V2.3).
    await PickListService.instance.sendWaiting();

    // 2d. New questions reach a phone that is never closed (V2.3).
    unawaited(
        FormLibrary.instance.refresh(olderThan: const Duration(minutes: 5)));

    // 3. Refresh the local cache from the server.
    final pullError = await _repo.pullRemote();
    error ??= pullError;

    _finish(error);
  }

  /// Saves one of the signed-in account's forms through the database
  /// function, which checks the password, replaces that account's earlier
  /// form for the same team/match and ignores a form that already arrived.
  Future<void> _submit(
    String function,
    Map<String, dynamic> row,
    ({String userId, String password}) account,
  ) =>
      _supabase.rpc(
        teamFunction(function),
        params: {
          'p_user_id': account.userId,
          'p_password': account.password,
          'p_row': row,
        },
      ).timeout(_timeout);

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _periodicTimer?.cancel();
    super.dispose();
  }
}
