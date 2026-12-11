import 'dart:convert';
import 'dart:ui';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'nexus_service.dart';

/// One box of a Nexus pit map: a pit, an area (Pit admin, Inspection...), a
/// text label or a wall. [rect] is in map units (Nexus does not say which;
/// the map is simply drawn to fit the screen).
class PitMapBox {
  final String id;
  final Rect rect;

  /// The team in the pit (null: an empty pit, or not a pit).
  final int? team;

  /// The text of an area or a label ('' for pits and walls).
  final String label;

  const PitMapBox({
    required this.id,
    required this.rect,
    this.team,
    this.label = '',
  });

  static Rect? _rect(Object? raw) {
    if (raw is! Map) return null;
    final position = raw['position'];
    final size = raw['size'];
    if (position is! Map || size is! Map) return null;
    double n(Map m, String k) => (m[k] as num?)?.toDouble() ?? 0;
    final w = n(size, 'x');
    final h = n(size, 'y');
    if (w <= 0 || h <= 0) return null;
    return Rect.fromLTWH(n(position, 'x'), n(position, 'y'), w, h);
  }

  /// The boxes of one group of the map ("pits", "areas"...). [teamAt]:
  /// the team of each pit address, from Nexus's pit addresses (real maps
  /// usually have no teams inside them).
  static List<PitMapBox> group(
    Object? raw, {
    Map<String, int> teamAt = const {},
  }) {
    if (raw is! Map) return const [];
    return [
      for (final entry in raw.entries)
        if (_rect(entry.value) case final rect?)
          PitMapBox(
            id: '${entry.key}',
            rect: rect,
            team: int.tryParse('${(entry.value as Map)['team'] ?? ''}') ??
                teamAt['${entry.key}'],
            label: '${(entry.value as Map)['label'] ?? ''}',
          ),
    ];
  }
}

/// The pit map of an event from Nexus (V1.5).
class PitMap {
  final Size size;
  final List<PitMapBox> pits;
  final List<PitMapBox> areas;
  final List<PitMapBox> labels;
  final List<PitMapBox> walls;

  const PitMap({
    required this.size,
    required this.pits,
    this.areas = const [],
    this.labels = const [],
    this.walls = const [],
  });

  /// Null when [json] is not a usable map (no pits). [addresses]: Nexus's
  /// pit addresses, team number -> pit ("1937": "A1").
  static PitMap? fromJson(Object? json, {Object? addresses}) {
    if (json is! Map) return null;
    final teamAt = <String, int>{
      if (addresses is Map)
        for (final e in addresses.entries)
          if (int.tryParse('${e.key}') case final team?) '${e.value}': team,
    };
    final pits = PitMapBox.group(json['pits'], teamAt: teamAt);
    if (pits.isEmpty) return null;
    final areas = PitMapBox.group(json['areas']);
    final labels = PitMapBox.group(json['labels']);
    final walls = PitMapBox.group(json['walls']);
    // The map's own size, grown to hold everything on it.
    var bounds = Rect.zero;
    for (final box in [...pits, ...areas, ...labels, ...walls]) {
      bounds = bounds.expandToInclude(box.rect);
    }
    final size = json['size'];
    final width = size is Map ? (size['x'] as num?)?.toDouble() ?? 0 : 0.0;
    final height = size is Map ? (size['y'] as num?)?.toDouble() ?? 0 : 0.0;
    return PitMap(
      size: Size(
        width > bounds.right ? width : bounds.right,
        height > bounds.bottom ? height : bounds.bottom,
      ),
      pits: pits,
      areas: areas,
      labels: labels,
      walls: walls,
    );
  }

  /// Whether teams are placed in the pits (a map without them cannot be
  /// used to pick a team).
  bool get hasTeams => pits.any((p) => p.team != null);

  /// The pit of [team], if it has one on the map.
  PitMapBox? pitOf(int team) {
    for (final pit in pits) {
      if (pit.team == team) return pit;
    }
    return null;
  }

  /// The pit at [point] (map units), if any.
  PitMapBox? pitAt(Offset point) {
    for (final pit in pits) {
      if (pit.rect.contains(point)) return pit;
    }
    return null;
  }
}

/// Loads pit maps through the `nexus-proxy` server function and keeps the
/// last one of each event on the device, so the map also opens offline.
class PitMapService {
  PitMapService._();
  static final instance = PitMapService._();

  static String _prefsKey(String eventKey) => 'pit_map_v2_$eventKey';

  final Map<String, ({DateTime at, PitMap? map})> _memory = {};

  /// Preview builds only (PIT_ALERT_DEMO): the raw Nexus map of [eventKey].
  Future<Object?> debugRawMap(String eventKey) => _fetch(eventKey, 'map');

  /// Preview builds only (PIT_ALERT_DEMO): use [map] for [eventKey].
  void debugUseMap(String eventKey, PitMap map) =>
      _memory[eventKey] = (at: DateTime.now(), map: map);

  /// The pit map of [eventKey], or null when Nexus has none (yet). Asks the
  /// server at most every 10 minutes ([refresh]: now).
  Future<PitMap?> mapFor(String eventKey, {bool refresh = false}) async {
    if (!RegExp(r'^\d{4}[a-z0-9]+$').hasMatch(eventKey)) return null;
    final known = _memory[eventKey];
    if (!refresh &&
        known != null &&
        DateTime.now().difference(known.at) < const Duration(minutes: 10)) {
      return known.map;
    }
    PitMap? map = known?.map ?? await _saved(eventKey);
    final results = await Future.wait([
      _fetch(eventKey, 'map'),
      _fetch(eventKey, 'pits'),
    ]);
    final fresh = PitMap.fromJson(results[0], addresses: results[1]);
    if (fresh != null) {
      map = fresh;
      await _save(eventKey, {'map': results[0], 'pits': results[1]});
    }
    _memory[eventKey] = (at: DateTime.now(), map: map);
    return map;
  }

  /// One Nexus answer ("map" or "pits"), or null: none published (404),
  /// offline, or no Nexus key on the server.
  Future<Object?> _fetch(String eventKey, String kind) async {
    try {
      final response = await Supabase.instance.client.functions
          .invoke(
            NexusService.functionName,
            body: {'eventKey': eventKey, 'kind': kind},
          )
          .timeout(const Duration(seconds: 15));
      return response.status == 200 && response.data is Map
          ? response.data
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<PitMap?> _saved(String eventKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey(eventKey));
      if (raw == null) return null;
      final saved = json.decode(raw) as Map;
      return PitMap.fromJson(saved['map'], addresses: saved['pits']);
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(String eventKey, Object? data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey(eventKey), json.encode(data));
    } catch (_) {}
  }
}
