import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
import 'blob_store.dart';
import 'local_db_service.dart';

/// JSON-backed offline store. Used on web, Windows and Linux. Same behaviour
/// as the SQLite version.
///
/// With [blobs] (the website, V2.2.1) the forms are kept in IndexedDB:
/// localStorage holds only about 5 MB for the whole site. A copy left in
/// shared_preferences by an older version is moved over once.
class PrefsLocalDb extends LocalDbService {
  PrefsLocalDb({this.blobs});

  final BlobStore? blobs;

  final Map<LocalTable, Map<String, Map<String, dynamic>>> _rows = {
    LocalTable.scouting: {},
    LocalTable.superScouting: {},
  };
  final Map<String, Map<String, dynamic>> _deletions = {};

  SharedPreferences? _prefs;
  Future<bool> _saving = Future<bool>.value(true);

  String get _key => 'frc_local_db_v2_${SupabaseConfig.projectRef}';

  @override
  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = await blobs?.read(_key) ?? _prefs!.getString(_key);
    if (raw == null || raw.isEmpty) return;
    try {
      final m = json.decode(raw) as Map<String, dynamic>;
      void load(LocalTable t, String name) {
        final list = (m[name] as List<dynamic>? ?? const []);
        for (final r in list) {
          final row = Map<String, dynamic>.from(r as Map);
          _rows[t]![row['ID'].toString()] = row;
        }
      }

      load(LocalTable.scouting, 'scouting');
      load(LocalTable.superScouting, 'superScouting');
      for (final d in (m['deletions'] as List<dynamic>? ?? const [])) {
        final row = Map<String, dynamic>.from(d as Map);
        _deletions[row['recordId'].toString()] = row;
      }
    } catch (_) {
      // Corrupted cache: start empty, the next sync downloads everything.
    }
  }

  /// Writes everything. False when the device could not store it: on Windows
  /// and Linux shared_preferences does not throw then, it answers false.
  Future<bool> _persist() {
    final prefs = _prefs;
    if (prefs == null) return Future<bool>.value(false);
    return _saving = _saving.then((_) async {
      final text = json.encode({
        'scouting': _rows[LocalTable.scouting]!.values.toList(),
        'superScouting': _rows[LocalTable.superScouting]!.values.toList(),
        'deletions': _deletions.values.toList(),
      });
      final store = blobs;
      if (store != null) {
        try {
          await store.write(_key, text);
          if (prefs.containsKey(_key)) await prefs.remove(_key);
          return true;
        } catch (_) {
          // IndexedDB failed: keep the old place as the fallback.
        }
      }
      try {
        return await prefs.setString(_key, text);
      } catch (_) {
        return false;
      }
    });
  }

  void _removeByUniqueKey(LocalTable t, String uniqueKey, String exceptId) {
    _rows[t]!.removeWhere(
      (id, r) => id != exceptId && r['uniqueKey'] == uniqueKey,
    );
  }

  @override
  Future<void> putRow(LocalTable table, Map<String, dynamic> row) async {
    final id = row['ID'].toString();
    final rows = _rows[table]!;
    final key = row['uniqueKey'].toString();
    final replaced = {
      for (final e in rows.entries)
        if (e.key == id || e.value['uniqueKey'] == key) e.key: e.value,
    };
    _removeByUniqueKey(table, key, id);
    final added = rows[id] = Map<String, dynamic>.from(row);
    if (await _persist()) return;
    // Not stored: the lists go back to what the device really has.
    if (identical(rows[id], added)) {
      rows.remove(id);
      rows.addAll(replaced);
    }
    throw const FormNotSaved();
  }

  @override
  Future<List<Map<String, dynamic>>> getRows(
    LocalTable table, {
    bool unsyncedOnly = false,
  }) async {
    return _rows[table]!
        .values
        .where((r) => !unsyncedOnly || (r['isSynced'] ?? 1) == 0)
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
  }

  @override
  Future<void> setSynced(LocalTable table, String id) async {
    final r = _rows[table]![id];
    if (r == null) return;
    r['isSynced'] = 1;
    await _persist();
  }

  @override
  Future<void> removeRow(LocalTable table, String id) async {
    _rows[table]!.remove(id);
    await _persist();
  }

  @override
  Future<void> removeUserRecords(String userId) async {
    recordLocalWrite();
    _rows[LocalTable.scouting]!.removeWhere(
      (_, row) => row['scouterId'] == userId,
    );
    _rows[LocalTable.superScouting]!.removeWhere(
      (_, row) => row['scouterId'] == userId,
    );
    _deletions.removeWhere((_, row) => row['requesterId'] == userId);
    await _persist();
  }

  @override
  Future<bool> replaceSyncedRows(
    LocalTable table,
    List<Map<String, dynamic>> serverRows,
    int expectedVersion,
  ) async {
    if (writeVersion != expectedVersion) return false;
    final rows = _rows[table]!;

    final unsyncedKeys = rows.values
        .where((r) => (r['isSynced'] ?? 1) == 0)
        .map((r) => r['uniqueKey'].toString())
        .toSet();
    final remoteIds = serverRows.map((r) => r['ID'].toString()).toSet();

    rows.removeWhere(
      (id, r) => (r['isSynced'] ?? 1) == 1 && !remoteIds.contains(id),
    );

    for (final r in serverRows) {
      final id = r['ID'].toString();
      if (id.isEmpty || _deletions.containsKey(id)) continue;
      if (unsyncedKeys.contains(r['uniqueKey'].toString())) continue;
      _removeByUniqueKey(table, r['uniqueKey'].toString(), id);
      rows[id] = Map<String, dynamic>.from(r);
    }
    await _persist();
    return true;
  }

  @override
  Future<void> putDeletion({
    required String recordId,
    required String tableName,
    required String requesterId,
  }) async {
    _deletions[recordId] = {
      'recordId': recordId,
      'tableName': tableName,
      'requesterId': requesterId,
    };
    await _persist();
  }

  @override
  Future<List<Map<String, dynamic>>> getDeletions() async =>
      _deletions.values.map((d) => Map<String, dynamic>.from(d)).toList();

  @override
  Future<void> dropDeletion(String recordId) async {
    _deletions.remove(recordId);
    await _persist();
  }
}
