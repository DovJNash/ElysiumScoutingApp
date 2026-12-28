import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/pit_scouting_entry.dart';
import 'auth_service.dart';
import 'local_db_service.dart';

class PitScoutingService extends ChangeNotifier {
  PitScoutingService._();
  static final instance = PitScoutingService._();

  static const _cacheKey = 'elysium_pit_scouting_cache';
  final List<PitScoutingEntry> entries = [];

  SupabaseClient get _client => Supabase.instance.client;

  Future<void> initialize() async {
    await reloadLocal();
  }

  Future<void> reloadLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    entries.clear();
    if (raw != null && raw.isNotEmpty) {
      try {
        final rows = (json.decode(raw) as List).cast<Map<String, dynamic>>();
        entries.addAll(
          rows.map((row) => PitScoutingEntry.fromMap(row)).toList(),
        );
      } catch (_) {}
    }
    notifyListeners();
  }

  /// Saves locally first (so nothing is lost offline), then uploads in the
  /// background (V1.4.7: Submit never waits for the internet).
  ///
  /// V3.1: when the device can't store the form it is sent at once instead,
  /// and [FormNotSaved] is thrown if that fails too.
  Future<void> submit(PitScoutingEntry entry) async {
    final before = List<PitScoutingEntry>.of(entries);
    if (await _save(entry.copyWith(isSynced: false))) {
      unawaited(syncPending());
      return;
    }
    await syncPending();
    if (entries.any((e) => e.id == entry.id && e.isSynced)) return;
    entries
      ..clear()
      ..addAll(before);
    notifyListeners();
    throw const FormNotSaved();
  }

  /// Uploads every pit form that is still waiting and refreshes the cache.
  /// Called after each submit and by SyncService whenever it syncs.
  /// Returns null on success, otherwise the error (e.g. offline).
  Future<Object?> syncPending() async {
    Object? error;
    var uploaded = 0;
    final account = await AuthService.instance.credentials();
    for (final entry in entries.where((e) => !e.isSynced).toList()) {
      // Another account's form on this device waits for that account.
      if (account == null || account.userId != entry.scouterId) continue;
      try {
        // uniqueKey is unique per scouter + team + competition, so a second
        // form for the same team REPLACES the first one (done by the
        // database function, which also checks the password).
        await _client.rpc(
          'submit_pit_scouting',
          params: {
            'p_user_id': account.userId,
            'p_password': account.password,
            'p_row': entry.copyWith(isSynced: true).toSupabaseMap(),
          },
        ).timeout(const Duration(seconds: 20));
        uploaded++;
        // Only mark it synced if the user did not replace it meanwhile.
        if (entries.any((e) => e.id == entry.id)) {
          await _save(entry.copyWith(isSynced: true));
        }
      } catch (e) {
        error ??= e;
      }
    }
    if (uploaded == 0) return error;
    return error ?? await pull();
  }

  /// Downloads the pit forms of the signed-in account's team.
  Future<Object?> pull() async {
    try {
      final account = await AuthService.instance.credentials();
      if (account == null) return null; // signed out: keep the cache
      final rows = await _client.rpc(
        'team_pit_scouting',
        params: {
          'p_user_id': account.userId,
          'p_password': account.password,
        },
      ).timeout(const Duration(seconds: 20));
      final remote = List<Map<String, dynamic>>.from(rows as List)
          .map((row) => PitScoutingEntry.fromMap(row, overrideSynced: true))
          .toList();
      final unsynced = entries.where((entry) => !entry.isSynced).toList();
      final unsyncedKeys = unsynced.map((e) => e.uniqueKey).toSet();
      final all = <String, PitScoutingEntry>{
        for (final entry in remote)
          if (!unsyncedKeys.contains(entry.uniqueKey)) entry.id: entry,
        for (final entry in unsynced) entry.id: entry,
      };
      await _writeCache(all.values.toList());
      return null;
    } catch (e) {
      return e;
    }
  }

  Future<bool> _save(PitScoutingEntry entry) async {
    // Same id, or same uniqueKey (= a newer form for the same team) replaces
    // the old row.
    final next = [
      for (final e in entries)
        if (e.id != entry.id && e.uniqueKey != entry.uniqueKey) e,
      entry,
    ];
    return _writeCache(next);
  }

  /// False when the device could not store the forms (Windows and Linux answer
  /// false, other platforms throw).
  Future<bool> _writeCache(List<PitScoutingEntry> value) async {
    // Copy first: callers may pass [entries] itself, and clear() would empty
    // it before addAll() ran (this used to wipe every pit form on save).
    final copy = List<PitScoutingEntry>.of(value);
    entries
      ..clear()
      ..addAll(copy);
    final text = json.encode(
      copy
          .map(
            (entry) => {...entry.toSupabaseMap(), 'isSynced': entry.isSynced},
          )
          .toList(),
    );
    var stored = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      stored = await prefs.setString(_cacheKey, text);
    } catch (_) {}
    notifyListeners();
    return stored;
  }

  Future<void> removeUserData(String userId) async {
    await _writeCache(
      entries.where((entry) => entry.scouterId != userId).toList(),
    );
  }
}

extension _PitCopy on PitScoutingEntry {
  PitScoutingEntry copyWith({bool? isSynced}) => PitScoutingEntry(
        id: id,
        uniqueKey: uniqueKey,
        competition: competition,
        scouterId: scouterId,
        scouterName: scouterName,
        teamNum: teamNum,
        autonomousTypes: autonomousTypes,
        strengths: strengths,
        difficulties: difficulties,
        defense: defense,
        otherNotes: otherNotes,
        v5Data: v5Data,
        form: form,
        durationSeconds: durationSeconds,
        createdAt: createdAt,
        isSynced: isSynced ?? this.isSynced,
      );
}
