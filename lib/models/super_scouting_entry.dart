import '../services/locale_service.dart';
import 'filled_form.dart';
import 'super_scouting_v5.dart';

class SuperScoutingEntry {
  final String id;
  final String uniqueKey;
  final String competition;
  final String scouterId;
  final String scouterName;
  final int teamNum;
  final String auto;
  final String autoExitPath;
  final String bps;
  final String shootingLimits;
  final String missPercent;
  final String intakeSpeed;
  final String robotCap;
  final String robotLimits;
  final String driverSkills;
  final String penalties;
  final String bumpSpeed;
  final String driverTechnique;
  final String defenceStyle;
  final String shootingWhileMoving;
  final String climbCapability;

  /// Super Scouting form V5 answers as JSON ('' for older reports).
  final String v5Data;

  /// V2.3: the answers and the form file they belong to.
  final FilledForm form;
  final int durationSeconds;
  final String createdAt;
  final bool isSynced;

  const SuperScoutingEntry({
    required this.id,
    required this.uniqueKey,
    required this.competition,
    required this.scouterId,
    required this.scouterName,
    required this.teamNum,
    required this.auto,
    this.autoExitPath = '',
    required this.bps,
    required this.shootingLimits,
    required this.missPercent,
    required this.intakeSpeed,
    required this.robotCap,
    required this.robotLimits,
    required this.driverSkills,
    required this.penalties,
    required this.bumpSpeed,
    required this.driverTechnique,
    required this.defenceStyle,
    this.shootingWhileMoving = '',
    this.climbCapability = '',
    this.v5Data = '',
    this.form = FilledForm.none,
    required this.durationSeconds,
    required this.createdAt,
    this.isSynced = true,
  });

  /// One report per competition, robot and scouter, and (since super
  /// scouting picks a match) per match. Without a match ([matchNumber] 0)
  /// the key is the same as in older versions.
  static String buildUniqueKey({
    required String competition,
    required int teamNum,
    required String scouterId,
    String matchLevel = 'qm',
    int matchSet = 1,
    int matchNumber = 0,
  }) {
    final base = 'SUPER_${competition.trim()}_${teamNum}_${scouterId.trim()}';
    if (matchNumber <= 0) return base;
    return '${base}_${matchLevel}_${matchSet}_$matchNumber';
  }

  /// Whether this report was written for that match.
  bool isForMatch({
    required String matchLevel,
    required int matchSet,
    required int matchNumber,
  }) {
    final form = v5;
    return form != null &&
        form.matchNumber == matchNumber &&
        form.matchSet == matchSet &&
        form.matchLevel == matchLevel;
  }

  /// A practice match report (V1.4.4): left out of all the data.
  bool get isPractice => v5?.matchLevel == 'pm';

  DateTime get createdAtTime =>
      DateTime.tryParse(createdAt)?.toUtc() ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  SuperScoutingEntry copyWith({bool? isSynced}) => SuperScoutingEntry(
        id: id,
        uniqueKey: uniqueKey,
        competition: competition,
        scouterId: scouterId,
        scouterName: scouterName,
        teamNum: teamNum,
        auto: auto,
        autoExitPath: autoExitPath,
        bps: bps,
        shootingLimits: shootingLimits,
        missPercent: missPercent,
        intakeSpeed: intakeSpeed,
        robotCap: robotCap,
        robotLimits: robotLimits,
        driverSkills: driverSkills,
        penalties: penalties,
        bumpSpeed: bumpSpeed,
        driverTechnique: driverTechnique,
        defenceStyle: defenceStyle,
        shootingWhileMoving: shootingWhileMoving,
        climbCapability: climbCapability,
        v5Data: v5Data,
        form: form,
        durationSeconds: durationSeconds,
        createdAt: createdAt,
        isSynced: isSynced ?? this.isSynced,
      );

  /// Exactly the columns of the Supabase "SuperScouting" table.
  Map<String, dynamic> toSupabaseMap() => {
        'ID': id,
        'uniqueKey': uniqueKey,
        'competition': competition,
        'scouterId': scouterId,
        'scouterName': scouterName,
        'teamNum': teamNum,
        'auto': auto,
        'autoExitPath': autoExitPath,
        'bps': bps,
        'shootingLimits': shootingLimits,
        'missPercent': missPercent,
        'intakeSpeed': intakeSpeed,
        'RobotCap': robotCap,
        'robotLimits': robotLimits,
        'driverSkills': driverSkills,
        'penalties': penalties,
        'bumpSpeed': bumpSpeed,
        'DriverTechnique': driverTechnique,
        'defenceStyle': defenceStyle,
        'shootingWhileMoving': shootingWhileMoving,
        'climbCapability': climbCapability,
        'v5Data': v5Data,
        ...form.toMap(),
        'durationSeconds': durationSeconds,
        'createdAt': createdAt,
      };

  Map<String, dynamic> toSqliteMap() => {
        ...toSupabaseMap(),
        'isSynced': isSynced ? 1 : 0,
      };

  factory SuperScoutingEntry.fromMap(
    Map<String, dynamic> m, {
    bool? overrideSynced,
  }) {
    String s(String k) => (m[k] ?? '').toString();
    return SuperScoutingEntry(
      id: (m['ID'] ?? m['id'] ?? '').toString(),
      uniqueKey: s('uniqueKey'),
      competition: s('competition'),
      scouterId: s('scouterId'),
      scouterName: (m['scouterName'] ?? 'Unknown').toString(),
      teamNum: (m['teamNum'] as num?)?.toInt() ?? 0,
      auto: s('auto'),
      autoExitPath: s('autoExitPath'),
      bps: s('bps'),
      shootingLimits: s('shootingLimits'),
      missPercent: s('missPercent'),
      intakeSpeed: s('intakeSpeed'),
      robotCap: s('RobotCap'),
      robotLimits: s('robotLimits'),
      driverSkills: s('driverSkills'),
      penalties: s('penalties'),
      bumpSpeed: s('bumpSpeed'),
      driverTechnique: s('DriverTechnique'),
      defenceStyle: s('defenceStyle'),
      shootingWhileMoving: s('shootingWhileMoving'),
      climbCapability: s('climbCapability'),
      v5Data: s('v5Data'),
      form: FilledForm.fromMap(m),
      durationSeconds: (m['durationSeconds'] as num?)?.toInt() ?? 60,
      createdAt: (m['createdAt'] ?? DateTime.now().toUtc().toIso8601String())
          .toString(),
      isSynced: overrideSynced ?? ((m['isSynced'] ?? 1) == 1),
    );
  }

  /// The V5 form answers, or null for reports from older versions.
  SuperV5Data? get v5 => SuperV5Data.tryDecode(v5Data);

  /// [table]: for a spreadsheet, see [FilledForm.detailRows].
  Map<String, String> detailRows({bool table = false}) {
    final old = v5;
    if (old != null) {
      final rows = form.detailRows(table: table);
      return {
        'Competition': competition,
        if (old.hasMatch) 'Match': old.matchTitle,
        'Team': '$teamNum',
        'Scouter': scouterName,
        ...rows.isNotEmpty ? rows : old.detailRows(LocaleService.instance.text),
        'Synced': isSynced ? 'Yes' : 'Waiting for internet',
      };
    }
    String v(String x) => x.trim().isEmpty ? '-' : x;
    return {
      'Competition': competition,
      'Team': '$teamNum',
      'Scouter': scouterName,
      'Autonomous': v(auto),
      'Autonomous exit path': v(autoExitPath),
      'Shooting rate (BPS)': v(bps),
      'Shooting mechanics': v(shootingLimits),
      'Missed shots': v(missPercent),
      'Fuel passing to alliance zone': v(intakeSpeed),
      'Capacity': v(robotCap),
      'Limitations': v(robotLimits),
      'Driver skills': v(driverSkills),
      'Penalties': v(penalties),
      'Bump speed': v(bumpSpeed),
      'Driving technique': v(driverTechnique),
      'Defensive style': v(defenceStyle),
      'Shooting while moving': v(shootingWhileMoving),
      'Climb capability': v(climbCapability),
      'Synced': isSynced ? 'Yes' : 'Waiting for internet',
    };
  }
}
