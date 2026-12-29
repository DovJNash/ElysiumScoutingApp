import 'package:supabase_flutter/supabase_flutter.dart';

import 'tba_service.dart';
import 'ftc_data_service.dart';

/// One match of the live Nexus schedule (https://frc.nexus).
class NexusMatch {
  /// TBA style match id: 'qm' 1 12, 'sf' 8 1, 'f' 1 2.
  final String matchLevel;
  final int setNumber;
  final int matchNumber;

  /// "Qualification 12", as Nexus names it.
  final String label;

  /// "Now queuing", "On deck", "On field"... ('' when unknown).
  final String status;
  final DateTime? estimatedQueueTime;
  final DateTime? estimatedStartTime;
  final DateTime? scheduledStartTime;

  /// The robots of each alliance (empty when Nexus does not list them).
  final List<int> redTeams;
  final List<int> blueTeams;

  /// Best guess of the start: the estimate, else the published schedule.
  DateTime? get startTime => estimatedStartTime ?? scheduledStartTime;

  const NexusMatch({
    required this.matchLevel,
    required this.setNumber,
    required this.matchNumber,
    required this.label,
    required this.status,
    this.estimatedQueueTime,
    this.estimatedStartTime,
    this.scheduledStartTime,
    this.redTeams = const [],
    this.blueTeams = const [],
  });

  /// This match as a schedule entry, for matches TBA does not have (practice
  /// matches, and matches Nexus publishes before TBA).
  TbaMatch toTbaMatch(String eventKey) => TbaMatch(
        key: matchLevel == 'qm' || matchLevel == 'pm'
            ? '${eventKey}_$matchLevel$matchNumber'
            : '${eventKey}_$matchLevel${setNumber}m$matchNumber',
        competitionKey: eventKey,
        matchLevel: matchLevel,
        matchNumber: matchNumber,
        setNumber: setNumber,
        redTeams: redTeams,
        blueTeams: blueTeams,
        scheduledAt: scheduledStartTime ?? estimatedStartTime,
        redScore: null,
        blueScore: null,
      );

  /// Some events are on Nexus but nobody moves the queue there. Every match
  /// then stays "Queuing soon" and its estimate moves on with the clock, also
  /// after the event. Such times are left out, and the schedule counts
  /// (V3.1.3).
  static List<NexusMatch> withoutIdleQueue(
      List<NexusMatch> matches, DateTime now) {
    bool waits(NexusMatch m) {
      final status = m.status.toLowerCase();
      return status.isEmpty || status == 'queuing soon';
    }

    final planned = [
      for (final m in matches)
        if (m.scheduledStartTime case final at?) at,
    ];
    if (planned.isEmpty || !matches.every(waits)) return matches;
    final first = planned.reduce((a, b) => a.isBefore(b) ? a : b);
    if (now.difference(first) < const Duration(minutes: 30)) return matches;
    return [
      for (final m in matches)
        NexusMatch(
          matchLevel: m.matchLevel,
          setNumber: m.setNumber,
          matchNumber: m.matchNumber,
          label: m.label,
          status: '',
          scheduledStartTime: m.scheduledStartTime,
          redTeams: m.redTeams,
          blueTeams: m.blueTeams,
        ),
    ];
  }

  /// The robots are about to play or playing. Nexus keeps "On field" on
  /// matches that ended, so check [startTime] too.
  bool get isOnFieldOrDeck {
    final s = status.toLowerCase();
    return s.contains('on deck') || s.contains('on field');
  }

  bool matches(String level, int set, int number) =>
      matchLevel == level && setNumber == set && matchNumber == number;

  /// Reads a Nexus label: "Qualification 12" → ('qm', 1, 12), "Practice 3"
  /// → ('pm', 1, 3), "Playoff 8" → ('sf', 8, 1), "Final 2" → ('f', 1, 2).
  /// Anything unknown gives null. A " Replay" suffix is the same match.
  static (String, int, int)? parseLabel(String label) {
    final m = RegExp(r'^(Qualification|Practice|Playoff|Final)\s+(\d+)')
        .firstMatch(label.trim());
    if (m == null) return null;
    final n = int.parse(m.group(2)!);
    return switch (m.group(1)) {
      'Qualification' => ('qm', 1, n),
      'Practice' => ('pm', 1, n),
      'Playoff' => ('sf', n, 1),
      _ => ('f', 1, n),
    };
  }

  static List<int> _teams(Object? raw) => raw is List
      ? [
          for (final t in raw)
            if (int.tryParse('${t ?? ''}'.replaceFirst('frc', '')) case final n?
                when n > 0)
              n,
        ]
      : const [];

  static NexusMatch? fromJson(Map<String, dynamic> json) {
    final label = (json['label'] ?? '').toString();
    final id = parseLabel(label);
    if (id == null) return null;
    final times = json['times'] is Map
        ? Map<String, dynamic>.from(json['times'] as Map)
        : const <String, dynamic>{};
    DateTime? time(String key) {
      final ms = (times[key] as num?)?.toInt();
      return ms == null || ms <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(ms);
    }

    return NexusMatch(
      matchLevel: id.$1,
      setNumber: id.$2,
      matchNumber: id.$3,
      label: label,
      status: (json['status'] ?? '').toString(),
      estimatedQueueTime: time('estimatedQueueTime'),
      estimatedStartTime: time('estimatedStartTime'),
      scheduledStartTime: time('scheduledStartTime'),
      redTeams: _teams(json['redTeams']),
      blueTeams: _teams(json['blueTeams']),
    );
  }
}

/// When a match starts or was played: the live estimate, else the schedule.
/// A match that was played keeps its own time, and an estimate many hours away
/// from the schedule is a queue that nobody closed (V3.1.3).
DateTime? liveStart(NexusMatch? live, TbaMatch? match) {
  if (match != null && match.wasPlayed) return match.shownTime;
  final planned = match?.scheduledAt ?? live?.scheduledStartTime;
  final estimate = live?.estimatedStartTime;
  if (estimate == null) return planned;
  if (planned != null &&
      estimate.difference(planned).abs() > const Duration(hours: 3)) {
    return planned;
  }
  return estimate;
}

/// Reads the live schedule of an event from Nexus through the `nexus-proxy`
/// server function. Events that do not use Nexus (or a server without the
/// Nexus key) give null, and the app falls back to the TBA schedule.
class NexusService {
  NexusService._();
  static final instance = NexusService._();

  static const functionName = 'nexus-proxy';

  final Map<String, ({DateTime at, List<NexusMatch>? matches})> _cache = {};

  /// The matches of [eventKey] (null when Nexus has nothing for it). Asks the
  /// server at most every 20 seconds, and every 5 minutes after a failure.
  Future<List<NexusMatch>?> matchesFor(String eventKey) async {
    // FTC (V2.1): asked from ftc.nexus by the season and FIRST's event code.
    final ftcKey = FtcDataService.nexusKey(eventKey);
    if (ftcKey == null && !RegExp(r'^\d{4}[a-z0-9]+$').hasMatch(eventKey)) {
      return null;
    }
    final cached = _cache[eventKey];
    final wait = cached?.matches == null
        ? const Duration(minutes: 5)
        : const Duration(seconds: 20);
    if (cached != null && DateTime.now().difference(cached.at) < wait) {
      return cached.matches;
    }
    List<NexusMatch>? matches;
    try {
      final response = await Supabase.instance.client.functions
          .invoke(
            functionName,
            body: ftcKey == null
                ? {'eventKey': eventKey}
                : {'eventKey': ftcKey, 'program': 'ftc'},
          )
          .timeout(const Duration(seconds: 15));
      final data = response.data;
      if (response.status == 200 && data is Map && data['matches'] is List) {
        matches = NexusMatch.withoutIdleQueue(
            [
              for (final raw in data['matches'] as List)
                if (raw is Map)
                  NexusMatch.fromJson(Map<String, dynamic>.from(raw)),
            ].whereType<NexusMatch>().toList(),
            DateTime.now());
      }
    } catch (_) {
      matches = null;
    }
    _cache[eventKey] = (at: DateTime.now(), matches: matches);
    return matches;
  }
}
