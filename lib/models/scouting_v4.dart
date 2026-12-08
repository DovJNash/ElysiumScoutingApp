import 'dart:convert';

import 'scouting_form_config.dart';

/// Scouting form V4 data (Pre-Match, Autonomous, Teleop + Endgame).
///
/// The whole V4 form is stored as one JSON document in the `v4Data` column of
/// the Scouting table. The older numeric columns are still filled from this
/// data (see [ScoutingV4Data.teleopBallsShot] and friends) so rankings,
/// analytics and old screens keep working.

List<String> _stringList(Object? value) =>
    value is List ? value.map((e) => e.toString()).toList() : <String>[];

int _int(Object? value, int fallback) => (value as num?)?.toInt() ?? fallback;

bool _bool(Object? value, bool fallback) => value is bool ? value : fallback;

/// Keeps picked sources in the order of [ScoutingFormConfig.collectSources].
List<String> toggleInOrder(
  List<String> current,
  String value,
  List<String> order,
) {
  final next = current.toSet();
  if (!next.add(value)) next.remove(value);
  return order.where(next.contains).toList();
}

class AutoV4 {
  AutoV4();

  bool moved = false;
  int cycles = 0;
  int ballsShot = 0;
  bool collected = false;
  List<String> collectSources = [];
  bool climbed = false;
  String climbLevel = ScoutingFormConfig.climbLevels.first;

  /// `null` until the scouter answers; the Teleop order depends on it.
  bool? allianceWon;

  Map<String, dynamic> toJson() => {
        'moved': moved,
        'cycles': moved ? cycles : 0,
        'ballsShot': moved ? ballsShot : 0,
        'collected': moved && collected,
        'collectSources': moved && collected ? collectSources : <String>[],
        'climbed': moved && climbed,
        'climbLevel': moved && climbed ? climbLevel : '',
        'allianceWon': allianceWon ?? false,
      };

  factory AutoV4.fromJson(Map<String, dynamic> m) => AutoV4()
    ..moved = _bool(m['moved'], false)
    ..cycles = _int(m['cycles'], 0)
    ..ballsShot = _int(m['ballsShot'], 0)
    ..collected = _bool(m['collected'], false)
    ..collectSources = _stringList(m['collectSources'])
    ..climbed = _bool(m['climbed'], false)
    ..climbLevel = (m['climbLevel'] ?? '').toString()
    ..allianceWon = _bool(m['allianceWon'], false);
}

/// One Teleop phase. [active] phases use the scoring fields, inactive phases
/// use [action] and its follow-up. Fields of the other kind are ignored.
///
/// The Transition phase (right after Autonomous, the Hub is active for both
/// alliances) is an active phase too.
class TeleopPhaseV4 {
  final bool active;
  TeleopPhaseV4({required this.active});

  // Active phase.
  bool scored = false;
  int ballsShot = 0;
  List<String> collectSources = [];
  bool facedDefense = false;
  int defenseHandling = 3; // 1..5, how well it handled defense

  /// Played defense while the Hub was active (uses [defenseEffectiveness]).
  bool defendedWhileActive = false;

  // Inactive phase: everything the robot did (several can be picked, for
  // example defense and collecting). Empty = not answered.
  List<String> actions = [];
  int defenseEffectiveness = 3; // 1..5
  int ballsDelivered = 0;

  /// The actions as one text ("Defense, Delivery"; '' when not answered).
  String get action => actions.join(', ');

  bool get playedDefense =>
      active ? defendedWhileActive : actions.contains('Defense');
  bool get delivered => !active && actions.contains('Delivery');

  /// Turns [option] on or off. "Nothing" excludes every other action.
  void toggleAction(String option) {
    if (actions.contains(option)) {
      actions = [...actions]..remove(option);
    } else if (option == ScoutingFormConfig.inactiveNothing) {
      actions = [option];
    } else {
      actions = [
        ...actions.where((a) => a != ScoutingFormConfig.inactiveNothing),
        option,
      ];
    }
  }

  Map<String, dynamic> toJson() => active
      ? {
          'type': 'Active',
          'scored': scored,
          'ballsShot': scored ? ballsShot : 0,
          'collectSources': collectSources,
          'facedDefense': facedDefense,
          'defenseHandling': facedDefense ? defenseHandling : 0,
          'playedDefense': defendedWhileActive,
          'defenseEffectiveness':
              defendedWhileActive ? defenseEffectiveness : 0,
        }
      : {
          'type': 'Inactive',
          'action': action,
          'actions': actions,
          'defenseEffectiveness': playedDefense ? defenseEffectiveness : 0,
          'ballsDelivered': delivered ? ballsDelivered : 0,
        };

  factory TeleopPhaseV4.fromJson(Map<String, dynamic> m) {
    final phase = TeleopPhaseV4(active: m['type'] != 'Inactive');
    if (phase.active) {
      phase
        ..scored = _bool(m['scored'], false)
        ..ballsShot = _int(m['ballsShot'], 0)
        ..collectSources = _stringList(m['collectSources'])
        ..facedDefense = _bool(m['facedDefense'], false)
        ..defenseHandling = _int(m['defenseHandling'], 3)
        ..defendedWhileActive = _bool(m['playedDefense'], false)
        ..defenseEffectiveness = _int(m['defenseEffectiveness'], 3);
    } else {
      phase
        ..actions = m['actions'] is List
            ? _stringList(m['actions'])
            : (m['action'] ?? '')
                .toString()
                .split(', ')
                .where((a) => a.isNotEmpty)
                .toList()
        ..defenseEffectiveness = _int(m['defenseEffectiveness'], 3)
        ..ballsDelivered = _int(m['ballsDelivered'], 0);
    }
    return phase;
  }
}

class EndgameV4 {
  EndgameV4();

  bool shot = false;
  int ballsShot = 0;
  bool defense = false;
  int defenseEffectiveness = 3; // 1..5
  bool delivery = false;
  int ballsDelivered = 0;
  bool climbed = false;
  String climbLevel = ScoutingFormConfig.climbLevels.first;

  Map<String, dynamic> toJson() => {
        'shot': shot,
        'ballsShot': shot ? ballsShot : 0,
        'defense': defense,
        'defenseEffectiveness': defense ? defenseEffectiveness : 0,
        'delivery': delivery,
        'ballsDelivered': delivery ? ballsDelivered : 0,
        'climbed': climbed,
        'climbLevel': climbed ? climbLevel : '',
      };

  factory EndgameV4.fromJson(Map<String, dynamic> m) => EndgameV4()
    ..shot = _bool(m['shot'], false)
    ..ballsShot = _int(m['ballsShot'], 0)
    ..defense = _bool(m['defense'], false)
    ..defenseEffectiveness = _int(m['defenseEffectiveness'], 3)
    ..delivery = _bool(m['delivery'], false)
    ..ballsDelivered = _int(m['ballsDelivered'], 0)
    ..climbed = _bool(m['climbed'], false)
    ..climbLevel = (m['climbLevel'] ?? '').toString();
}

class ScoutingV4Data {
  static const int version = 4;

  final String startZone;
  final AutoV4 auto;

  /// The Transition phase between Autonomous and the four Teleop phases
  /// (null in forms from before it was added).
  final TeleopPhaseV4? transition;

  /// The four Teleop phases in the order they are played.
  final List<TeleopPhaseV4> phases;
  final EndgameV4 endgame;

  /// "Did the robot commit any fouls?": Yes / No / Unsure ('' = not asked,
  /// older forms). [foulsNote] describes them when the answer is Yes.
  final String fouls;
  final String foulsNote;

  /// V1.4.7: Teleop is one step instead of the Transition and four shifts.
  /// [phases] then holds two phases: everything the robot did while its
  /// Hub was active, then while it was inactive.
  final bool combinedTeleop;

  /// How well the robot was driven, 1..5 (0 = not rated, older forms).
  final int driverSkill;

  const ScoutingV4Data({
    required this.startZone,
    required this.auto,
    this.transition,
    required this.phases,
    required this.endgame,
    this.fouls = '',
    this.foulsNote = '',
    this.combinedTeleop = false,
    this.driverSkill = 0,
  });

  /// A form with one Teleop step (V1.4.7): [active] and [inactive] hold what
  /// the robot did while its Hub was active / inactive.
  factory ScoutingV4Data.combined({
    required String startZone,
    required AutoV4 auto,
    required TeleopPhaseV4 active,
    required TeleopPhaseV4 inactive,
    required EndgameV4 endgame,
    int driverSkill = 0,
  }) =>
      ScoutingV4Data(
        startZone: startZone,
        auto: auto,
        phases: [active, inactive],
        endgame: endgame,
        combinedTeleop: true,
        driverSkill: driverSkill,
      );

  /// The same form with one Teleop step (V1.4.7), so forms from before it
  /// open in the new layout: the Transition and the active shifts become
  /// "Hub active", the inactive shifts "Hub inactive". Counts are added up,
  /// picks are joined and ratings averaged, so every count stays the same.
  ScoutingV4Data asCombined() {
    if (combinedTeleop) return this;
    int average(List<int> values, int fallback) => values.isEmpty
        ? fallback
        : (values.reduce((a, b) => a + b) / values.length).round();
    List<String> union(Iterable<List<String>> lists, List<String> order) {
      final all = {for (final l in lists) ...l};
      return [
        ...order.where(all.contains),
        ...all.where((v) => !order.contains(v)),
      ];
    }

    final actives = _allPhases.where((p) => p.active).toList();
    final inactives = phases.where((p) => !p.active).toList();
    final active = TeleopPhaseV4(active: true)
      ..scored = actives.any((p) => p.scored)
      ..ballsShot = actives
          .where((p) => p.scored)
          .fold<int>(0, (sum, p) => sum + p.ballsShot)
      ..collectSources = union(
        actives.map((p) => p.collectSources),
        ScoutingFormConfig.collectSources,
      )
      ..facedDefense = actives.any((p) => p.facedDefense)
      ..defenseHandling = average(
        [for (final p in actives) if (p.facedDefense) p.defenseHandling],
        3,
      )
      ..defendedWhileActive = actives.any((p) => p.defendedWhileActive)
      ..defenseEffectiveness = average(
        [
          for (final p in actives)
            if (p.defendedWhileActive) p.defenseEffectiveness,
        ],
        3,
      );
    var actions = union(
      inactives.map((p) => p.actions),
      ScoutingFormConfig.inactiveActions,
    );
    if (actions.length > 1) {
      actions = actions
          .where((a) => a != ScoutingFormConfig.inactiveNothing)
          .toList();
    }
    final inactive = TeleopPhaseV4(active: false)
      ..actions = actions
      ..defenseEffectiveness = average(
        [for (final p in inactives) if (p.playedDefense) p.defenseEffectiveness],
        3,
      )
      ..ballsDelivered = inactives
          .where((p) => p.delivered)
          .fold<int>(0, (sum, p) => sum + p.ballsDelivered);
    return ScoutingV4Data(
      startZone: startZone,
      auto: auto,
      phases: [active, inactive],
      endgame: endgame,
      fouls: fouls,
      foulsNote: foulsNote,
      combinedTeleop: true,
      driverSkill: driverSkill,
    );
  }

  /// The driver skill on the 0..10 scale of the older `driverSkill` column
  /// (0 = not rated).
  int get driverSkillOutOf10 => driverSkill.clamp(0, 5) * 2;

  /// Teleop while the Hub was active (combined forms only).
  TeleopPhaseV4 get teleopActive => phases.firstWhere(
        (p) => p.active,
        orElse: () => TeleopPhaseV4(active: true),
      );

  /// Teleop while the Hub was inactive (combined forms only).
  TeleopPhaseV4 get teleopInactive => phases.firstWhere(
        (p) => !p.active,
        orElse: () => TeleopPhaseV4(active: false),
      );

  bool get committedFouls => fouls == 'Yes';

  /// Transition (when present) followed by the four Teleop phases.
  List<TeleopPhaseV4> get _allPhases =>
      [if (transition != null) transition!, ...phases];

  /// `true` = Active, `false` = Inactive, then the Endgame.
  /// Alliance won autonomous: Inactive, Active, Inactive, Active, Endgame.
  /// Otherwise: Active, Inactive, Active, Inactive, Endgame.
  static List<bool> phaseOrder({required bool allianceWon}) => allianceWon
      ? const [false, true, false, true]
      : const [true, false, true, false];

  bool get allianceWonAuto => auto.allianceWon ?? false;

  String get sequenceLabel => allianceWonAuto
      ? ScoutingFormConfig.sequenceWon
      : ScoutingFormConfig.sequenceLost;

  Map<String, dynamic> toJson() => {
        'version': version,
        'startZone': startZone,
        'auto': auto.toJson(),
        if (transition != null) 'transition': transition!.toJson(),
        'phases': phases.map((p) => p.toJson()).toList(),
        'endgame': endgame.toJson(),
        'fouls': fouls,
        'foulsNote': committedFouls ? foulsNote.trim() : '',
        if (combinedTeleop) 'teleop': 'combined',
        if (driverSkill > 0) 'driverSkill': driverSkill,
      };

  String encode() => json.encode(toJson());

  static ScoutingV4Data? tryDecode(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final m = json.decode(raw);
      if (m is! Map) return null;
      return ScoutingV4Data.fromJson(Map<String, dynamic>.from(m));
    } catch (_) {
      return null;
    }
  }

  factory ScoutingV4Data.fromJson(Map<String, dynamic> m) => ScoutingV4Data(
        startZone: (m['startZone'] ?? '').toString(),
        auto:
            AutoV4.fromJson(Map<String, dynamic>.from(m['auto'] as Map? ?? {})),
        transition: m['transition'] is Map
            ? TeleopPhaseV4.fromJson(
                Map<String, dynamic>.from(m['transition'] as Map),
              )
            : null,
        phases: [
          for (final p in (m['phases'] as List? ?? const []))
            TeleopPhaseV4.fromJson(Map<String, dynamic>.from(p as Map)),
        ],
        endgame: EndgameV4.fromJson(
          Map<String, dynamic>.from(m['endgame'] as Map? ?? {}),
        ),
        fouls: (m['fouls'] ?? '').toString(),
        foulsNote: (m['foulsNote'] ?? '').toString(),
        combinedTeleop: m['teleop'] == 'combined',
        driverSkill: _int(m['driverSkill'], 0).clamp(0, 5),
      );

  // ---- values mirrored into the older numeric columns ----

  int get autoBallsShot => auto.moved ? auto.ballsShot : 0;

  int get teleopBallsShot =>
      _allPhases
          .where((p) => p.active && p.scored)
          .fold<int>(0, (sum, p) => sum + p.ballsShot) +
      (endgame.shot ? endgame.ballsShot : 0);

  int get teleopBallsDelivered =>
      phases
          .where((p) => p.delivered)
          .fold<int>(0, (sum, p) => sum + p.ballsDelivered) +
      (endgame.delivery ? endgame.ballsDelivered : 0);

  bool get playedDefense =>
      _allPhases.any((p) => p.playedDefense) || endgame.defense;

  /// Average defense effectiveness (1..5) over every defense action, else 0.
  int get defenseRating {
    final values = [
      for (final p in _allPhases)
        if (p.playedDefense) p.defenseEffectiveness,
      if (endgame.defense) endgame.defenseEffectiveness,
    ];
    if (values.isEmpty) return 0;
    return (values.reduce((a, b) => a + b) / values.length).round();
  }

  bool get facedDefense => _allPhases.any((p) => p.active && p.facedDefense);

  /// Average handling of defense (1..5) over the phases that faced it, else 0.
  int get defenseResilience {
    final values = [
      for (final p in _allPhases)
        if (p.active && p.facedDefense) p.defenseHandling,
    ];
    if (values.isEmpty) return 0;
    return (values.reduce((a, b) => a + b) / values.length).round();
  }

  bool get endgameClimbed => endgame.climbed;
  String get endgameClimbLevel => endgame.climbed ? endgame.climbLevel : '';

  // ---- read-only details for the form dialogs ----

  /// Rows for the entry detail dialog. [tr] translates one label or value.
  Map<String, String> detailRows(String Function(String) tr) {
    String yn(bool v) => v ? 'Yes' : 'No';
    String list(List<String> v) => v.map(tr).join(', ');
    final rows = <String, String>{
      'Start position': startZone,
      'Auto: robot moved': yn(auto.moved),
    };
    if (auto.moved) {
      rows['Auto: cycles'] = '${auto.cycles}';
      rows['Auto: balls shot'] = '${auto.ballsShot}';
      rows['Auto: collected balls'] = yn(auto.collected);
      if (auto.collected) {
        rows['Auto: collected from'] = list(auto.collectSources);
      }
      rows['Auto: climbed'] = yn(auto.climbed);
      if (auto.climbed) rows['Auto: climb level'] = auto.climbLevel;
    }
    rows['Alliance won autonomous'] = yn(allianceWonAuto);
    if (!combinedTeleop) rows['Teleop order'] = sequenceLabel;

    void activeRows(String head, TeleopPhaseV4 p) {
      rows['$head · Scored'] = yn(p.scored);
      if (p.scored) rows['$head · Balls shot'] = '${p.ballsShot}';
      rows['$head · Collected from'] = list(p.collectSources);
      rows['$head · Played defense'] = yn(p.defendedWhileActive);
      if (p.defendedWhileActive) {
        rows['$head · Defense effectiveness'] = '${p.defenseEffectiveness}/5';
      }
      rows['$head · Faced defense'] = yn(p.facedDefense);
      if (p.facedDefense) {
        rows['$head · Handling of defense'] = '${p.defenseHandling}/5';
      }
    }

    void inactiveRows(String head, TeleopPhaseV4 p) {
      rows['$head · Action'] = list(p.actions);
      if (p.playedDefense) {
        rows['$head · Defense effectiveness'] = '${p.defenseEffectiveness}/5';
      }
      if (p.delivered) rows['$head · Balls delivered'] = '${p.ballsDelivered}';
    }

    if (combinedTeleop) {
      activeRows('Teleop · Hub active', teleopActive);
      inactiveRows('Teleop · Hub inactive', teleopInactive);
    }
    if (transition != null) activeRows('Transition', transition!);
    for (var i = 0; i < phases.length && !combinedTeleop; i++) {
      final p = phases[i];
      final head = 'Phase ${i + 1} · ${p.active ? 'Active' : 'Inactive'}';
      if (p.active) {
        activeRows(head, p);
      } else {
        rows['$head · Action'] = list(p.actions);
        if (p.playedDefense) {
          rows['$head · Defense effectiveness'] = '${p.defenseEffectiveness}/5';
        }
        if (p.delivered)
          rows['$head · Balls delivered'] = '${p.ballsDelivered}';
      }
    }

    rows['Endgame · Shot balls'] = yn(endgame.shot);
    if (endgame.shot) rows['Endgame · Balls shot'] = '${endgame.ballsShot}';
    rows['Endgame · Defense'] = yn(endgame.defense);
    if (endgame.defense) {
      rows['Endgame · Defense effectiveness'] =
          '${endgame.defenseEffectiveness}/5';
    }
    rows['Endgame · Delivery'] = yn(endgame.delivery);
    if (endgame.delivery) {
      rows['Endgame · Balls delivered'] = '${endgame.ballsDelivered}';
    }
    rows['Endgame · Climbed'] = yn(endgame.climbed);
    if (endgame.climbed) rows['Endgame · Climb level'] = endgame.climbLevel;
    if (driverSkill > 0) {
      rows['Driver skill'] =
          '$driverSkill/5 · ${tr(ScoutingFormConfig.driverSkillDescriptions[driverSkill - 1])}';
    }
    if (fouls.isNotEmpty) {
      rows['Fouls'] = fouls;
      if (committedFouls) {
        rows['Fouls · Description'] =
            foulsNote.trim().isEmpty ? '-' : foulsNote.trim();
      }
    }
    return rows;
  }
}
