import 'dart:convert';

import 'scouting_form_config.dart';

/// Super Scouting form V5 answers, stored as one JSON document in the
/// `v5Data` column. [legacyColumns] fills the older text columns so analytics
/// and older screens keep showing something useful.
class SuperV5Data {
  bool shooting = false;
  int bps = 3; // 1..5
  int accuracy = 3; // 1..5
  int shootingWhileMoving = 3; // 1..5
  String shootingNote = '';

  int collectionSpeed = 3; // 1..5

  bool climbing = false;
  String climbLevel = ScoutingFormConfig.climbLevels.first;

  int containerEmptied = 0;

  bool defensiveRole = false;
  String defensiveNote = '';

  bool facesDefense = false;
  String facesDefenseNote = '';

  int driving = 3; // 1..5
  bool broke = false;
  String brokeNote = '';

  /// The match (heat) the robot was watched in. [matchNumber] 0 = no match
  /// chosen (reports from before match selection existed).
  String matchLevel = 'qm';
  int matchSet = 1;
  int matchNumber = 0;

  bool get hasMatch => matchNumber > 0;

  /// "Qualification 12" / "SF 2-1" ('' without a match).
  String get matchTitle => !hasMatch
      ? ''
      : matchLevel == 'qm'
          ? 'Qualification $matchNumber'
          : '${matchLevel.toUpperCase()} $matchSet-$matchNumber';

  SuperV5Data();

  Map<String, dynamic> toJson() => {
        'version': 5,
        'shooting': shooting,
        'bps': shooting ? bps : 0,
        'accuracy': shooting ? accuracy : 0,
        'shootingWhileMoving': shooting ? shootingWhileMoving : 0,
        'shootingNote': shootingNote.trim(),
        'collectionSpeed': collectionSpeed,
        'climbing': climbing,
        'climbLevel': climbing ? climbLevel : '',
        'containerEmptied': containerEmptied,
        'defensiveRole': defensiveRole,
        'defensiveNote': defensiveRole ? defensiveNote.trim() : '',
        'facesDefense': facesDefense,
        'facesDefenseNote': facesDefense ? facesDefenseNote.trim() : '',
        'driving': driving,
        'broke': broke,
        'brokeNote': broke ? brokeNote.trim() : '',
        if (hasMatch) ...{
          'matchLevel': matchLevel,
          'matchSet': matchSet,
          'matchNumber': matchNumber,
        },
      };

  String encode() => json.encode(toJson());

  static SuperV5Data? tryDecode(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final m = json.decode(raw);
      if (m is! Map) return null;
      return SuperV5Data.fromJson(Map<String, dynamic>.from(m));
    } catch (_) {
      return null;
    }
  }

  factory SuperV5Data.fromJson(Map<String, dynamic> m) {
    int i(String k, int fallback) => (m[k] as num?)?.toInt() ?? fallback;
    bool b(String k) => m[k] is bool ? m[k] as bool : false;
    String s(String k) => (m[k] ?? '').toString();
    return SuperV5Data()
      ..shooting = b('shooting')
      ..bps = i('bps', 3)
      ..accuracy = i('accuracy', 3)
      ..shootingWhileMoving = i('shootingWhileMoving', 3)
      ..shootingNote = s('shootingNote')
      ..collectionSpeed = i('collectionSpeed', 3)
      ..climbing = b('climbing')
      ..climbLevel = s('climbLevel')
      ..containerEmptied = i('containerEmptied', 0)
      ..defensiveRole = b('defensiveRole')
      ..defensiveNote = s('defensiveNote')
      ..facesDefense = b('facesDefense')
      ..facesDefenseNote = s('facesDefenseNote')
      ..driving = i('driving', 3)
      ..broke = b('broke')
      ..brokeNote = s('brokeNote')
      ..matchLevel = m['matchLevel']?.toString() ?? 'qm'
      ..matchSet = i('matchSet', 1)
      ..matchNumber = i('matchNumber', 0);
  }

  static String _level(List<String> descriptions, int value) {
    final index = (value - 1).clamp(0, descriptions.length - 1);
    return '$value/5: ${descriptions[index]}';
  }

  String _withNote(String text, String note) =>
      note.trim().isEmpty ? text : '$text\n${note.trim()}';

  /// Values for the older text columns of the SuperScouting table. The `bps`
  /// and `missPercent` texts start with a number because the team averages
  /// read the first number of them.
  Map<String, String> legacyColumns() {
    final bandBps = SuperScoutingV5Config.bpsMidpoints[bps.clamp(1, 5) - 1];
    final bandMiss =
        SuperScoutingV5Config.missPercents[accuracy.clamp(1, 5) - 1];
    return {
      'auto': '',
      'autoExitPath': '',
      'bps': shooting
          ? '$bandBps BPS (level $bps/5)'
          : 'Does not shoot',
      'shootingLimits': shooting
          ? _withNote('Shoots', shootingNote)
          : _withNote('Does not shoot', shootingNote),
      'missPercent': shooting
          ? '$bandMiss% missed (accuracy $accuracy/5)'
          : '',
      'intakeSpeed': _level(
        SuperScoutingV5Config.collectionDescriptions,
        collectionSpeed,
      ),
      'RobotCap': 'Emptied its container $containerEmptied time(s)',
      'robotLimits': broke ? _withNote('Broke', brokeNote) : 'Did not break',
      'driverSkills': _level(
        SuperScoutingV5Config.drivingDescriptions,
        driving,
      ),
      'penalties': '',
      'bumpSpeed': '',
      'DriverTechnique': '',
      'defenceStyle': [
        defensiveRole
            ? _withNote('Switches to a defensive role', defensiveNote)
            : 'Stays on offense',
        facesDefense
            ? _withNote('Faces defense', facesDefenseNote)
            : 'Does not face defense',
      ].join('\n'),
      'shootingWhileMoving': shooting
          ? _level(
              SuperScoutingV5Config.movingShotDescriptions,
              shootingWhileMoving,
            )
          : '',
      'climbCapability': climbing ? 'Yes, $climbLevel' : 'No',
    };
  }

  /// Rows for the detail dialog. [tr] translates one label or value.
  Map<String, String> detailRows(String Function(String) tr) {
    String yn(bool v) => v ? 'Yes' : 'No';
    String level(List<String> descriptions, int value) =>
        '$value/5 — ${tr(descriptions[(value - 1).clamp(0, 4)])}';
    String note(String v) => v.trim().isEmpty ? '-' : v.trim();
    final rows = <String, String>{'Shooting': yn(shooting)};
    if (shooting) {
      rows['Shooting rate (BPS)'] =
          level(SuperScoutingV5Config.bpsDescriptions, bps);
      rows['Shooting accuracy'] =
          level(SuperScoutingV5Config.accuracyDescriptions, accuracy);
      rows['Shooting while moving'] = level(
        SuperScoutingV5Config.movingShotDescriptions,
        shootingWhileMoving,
      );
      rows['Shooting details'] = note(shootingNote);
    }
    rows['Collection speed'] = level(
      SuperScoutingV5Config.collectionDescriptions,
      collectionSpeed,
    );
    rows['Climbing'] = climbing ? climbLevel : 'No';
    rows['Times the container was emptied'] = '$containerEmptied';
    rows['Switches to a defensive role'] = yn(defensiveRole);
    if (defensiveRole) rows['Defensive role details'] = note(defensiveNote);
    rows['Faces defense'] = yn(facesDefense);
    if (facesDefense) rows['Facing defense details'] = note(facesDefenseNote);
    rows['Driving'] =
        level(SuperScoutingV5Config.drivingDescriptions, driving);
    rows['Robot broke'] = yn(broke);
    if (broke) rows['Breakage details'] = note(brokeNote);
    return rows;
  }
}
