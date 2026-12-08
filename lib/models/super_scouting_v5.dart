import 'dart:convert';

import 'scouting_form_config.dart';
import 'match_title.dart';

/// Super Scouting form V5 answers, stored as one JSON document in the
/// `v5Data` column. [legacyColumns] fills the older text columns so analytics
/// and older screens keep showing something useful.
class SuperV5Data {
  // Every question is optional: null (or '') means the scouter skipped it.

  /// [shooterTypes]: 'Turret' or 'Static shooter'.
  String shooterType = '';
  bool get hasTurret => shooterType == 'Turret';

  bool? shooting;
  int? bps; // 1..5
  int? accuracy; // 1..5
  int? shootingWhileMoving; // 1..5
  String shootingNote = '';

  /// How the robot collects balls (free text).
  String collectionTechnique = '';

  /// 1..5, only in reports from before V1.3 (replaced by
  /// [collectionTechnique]).
  int? collectionSpeed;

  bool? climbing;
  String climbLevel = ScoutingFormConfig.climbLevels.first;

  /// Not asked for a robot with a turret.
  int containerEmptied = 0;

  bool? defensiveRole;
  String defensiveNote = '';

  bool? facesDefense;
  String facesDefenseNote = '';

  /// Anything else about defense (V1.4, free text after the defense
  /// questions).
  String defenseNotes = '';

  int? driving; // 1..5

  /// Free text after the driving rating (V1.4).
  String drivingNotes = '';

  bool? broke;
  String brokeNote = '';

  /// "Did the robot commit any fouls?": Yes / No / Unsure ('' = skipped).
  /// Asked here since V1.4 (it was on the match form before).
  String fouls = '';
  String foulsNote = '';
  bool get committedFouls => fouls == 'Yes';

  /// General notes about the robot and the match, at the end of the report
  /// (V1.4.7).
  String generalNotes = '';

  /// What the Super Scout concludes about the robot (V1.4.7), the last box.
  String conclusions = '';

  static const List<String> shooterTypes = ['Turret', 'Static shooter'];

  /// The match (heat) the robot was watched in. [matchNumber] 0 = no match
  /// chosen (reports from before match selection existed).
  String matchLevel = 'qm';
  int matchSet = 1;
  int matchNumber = 0;

  bool get hasMatch => matchNumber > 0;

  /// "Qualification 12" / "SF 2-1" ('' without a match).
  String get matchTitle =>
      !hasMatch ? '' : fullMatchTitle(matchLevel, matchSet, matchNumber);

  SuperV5Data();

  Map<String, dynamic> toJson() => {
        'version': 7,
        'shooterType': shooterType,
        'shooting': shooting,
        'bps': shooting == true ? bps : 0,
        'accuracy': shooting == true ? accuracy : 0,
        'shootingWhileMoving': shooting == true ? shootingWhileMoving : 0,
        'shootingNote': shootingNote.trim(),
        'collectionTechnique': collectionTechnique.trim(),
        if (collectionSpeed != null) 'collectionSpeed': collectionSpeed,
        'climbing': climbing,
        'climbLevel': climbing == true ? climbLevel : '',
        'containerEmptied': hasTurret ? 0 : containerEmptied,
        'defensiveRole': defensiveRole,
        'defensiveNote': defensiveRole == true ? defensiveNote.trim() : '',
        'facesDefense': facesDefense,
        'facesDefenseNote': facesDefense == true ? facesDefenseNote.trim() : '',
        'defenseNotes': defenseNotes.trim(),
        'driving': driving,
        'drivingNotes': drivingNotes.trim(),
        'broke': broke,
        'brokeNote': broke == true ? brokeNote.trim() : '',
        'fouls': fouls,
        'foulsNote': committedFouls ? foulsNote.trim() : '',
        'generalNotes': generalNotes.trim(),
        'conclusions': conclusions.trim(),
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
    /// A 1..5 rating (0 or missing = not rated).
    int? rating(String k) {
      final v = (m[k] as num?)?.toInt();
      return v == null || v < 1 ? null : v.clamp(1, 5);
    }

    // Before version 6 every question had an answer: a missing yes / no was
    // "No".
    final old = ((m['version'] as num?)?.toInt() ?? 5) < 6;
    bool? b(String k) => m[k] is bool ? m[k] as bool : (old ? false : null);
    String s(String k) => (m[k] ?? '').toString();
    return SuperV5Data()
      ..shooterType = s('shooterType')
      ..shooting = b('shooting')
      ..bps = rating('bps')
      ..accuracy = rating('accuracy')
      ..shootingWhileMoving = rating('shootingWhileMoving')
      ..shootingNote = s('shootingNote')
      ..collectionTechnique = s('collectionTechnique')
      ..collectionSpeed = rating('collectionSpeed')
      ..climbing = b('climbing')
      ..climbLevel = s('climbLevel')
      ..containerEmptied = (m['containerEmptied'] as num?)?.toInt() ?? 0
      ..defensiveRole = b('defensiveRole')
      ..defensiveNote = s('defensiveNote')
      ..facesDefense = b('facesDefense')
      ..facesDefenseNote = s('facesDefenseNote')
      ..defenseNotes = s('defenseNotes')
      ..driving = rating('driving')
      ..drivingNotes = s('drivingNotes')
      ..broke = b('broke')
      ..brokeNote = s('brokeNote')
      ..fouls = s('fouls')
      ..foulsNote = s('foulsNote')
      ..generalNotes = s('generalNotes')
      ..conclusions = s('conclusions')
      ..matchLevel = m['matchLevel']?.toString() ?? 'qm'
      ..matchSet = (m['matchSet'] as num?)?.toInt() ?? 1
      ..matchNumber = (m['matchNumber'] as num?)?.toInt() ?? 0;
  }

  static String _level(List<String> descriptions, int? value) {
    if (value == null) return '';
    final index = (value - 1).clamp(0, descriptions.length - 1);
    return '$value/5: ${descriptions[index]}';
  }

  String _withNote(String text, String note) =>
      note.trim().isEmpty ? text : '$text\n${note.trim()}';

  /// Values for the older text columns of the SuperScouting table. The `bps`
  /// and `missPercent` texts start with a number because the team averages
  /// read the first number of them.
  Map<String, String> legacyColumns() {
    final shoots = shooting == true;
    final bandBps =
        bps == null ? null : SuperScoutingV5Config.bpsMidpoints[bps! - 1];
    final bandMiss = accuracy == null
        ? null
        : SuperScoutingV5Config.missPercents[accuracy! - 1];
    return {
      'auto': '',
      'autoExitPath': '',
      'bps': !shoots
          ? (shooting == false ? 'Does not shoot' : '')
          : bandBps == null
              ? 'Shoots'
              : '$bandBps BPS (level $bps/5)',
      'shootingLimits': shooting == null
          ? shootingNote.trim()
          : _withNote(shoots ? 'Shoots' : 'Does not shoot', shootingNote),
      'missPercent': shoots && bandMiss != null
          ? '$bandMiss% missed (accuracy $accuracy/5)'
          : '',
      'intakeSpeed': collectionTechnique.trim().isNotEmpty
          ? collectionTechnique.trim()
          : _level(SuperScoutingV5Config.collectionDescriptions,
              collectionSpeed),
      'RobotCap': [
        if (shooterType.isNotEmpty) shooterType,
        if (!hasTurret) 'Emptied its container $containerEmptied time(s)',
      ].join('\n'),
      'robotLimits': broke == null
          ? ''
          : broke!
              ? _withNote('Broke', brokeNote)
              : 'Did not break',
      'driverSkills': _withNote(
          _level(SuperScoutingV5Config.drivingDescriptions, driving),
          drivingNotes),
      'penalties': fouls.isEmpty
          ? ''
          : committedFouls
              ? _withNote('Fouls: Yes', foulsNote)
              : 'Fouls: $fouls',
      'bumpSpeed': '',
      // The general notes also go in a text column, so exports and older
      // app versions show them (V1.4.7).
      'DriverTechnique': [
        if (generalNotes.trim().isNotEmpty) generalNotes.trim(),
        if (conclusions.trim().isNotEmpty) 'Conclusions: ${conclusions.trim()}',
      ].join('\n'),
      'defenceStyle': [
        if (defensiveRole != null)
          defensiveRole!
              ? _withNote('Switches to a defensive role', defensiveNote)
              : 'Stays on offense',
        if (facesDefense != null)
          facesDefense!
              ? _withNote('Faces defense', facesDefenseNote)
              : 'Does not face defense',
        if (defenseNotes.trim().isNotEmpty) defenseNotes.trim(),
      ].join('\n'),
      'shootingWhileMoving': shoots
          ? _level(
              SuperScoutingV5Config.movingShotDescriptions,
              shootingWhileMoving,
            )
          : '',
      'climbCapability': climbing == null
          ? ''
          : climbing!
              ? 'Yes, $climbLevel'
              : 'No',
    };
  }

  /// Rows for the detail dialog (skipped questions are left out). [tr]
  /// translates one label or value.
  Map<String, String> detailRows(String Function(String) tr) {
    String yn(bool v) => v ? 'Yes' : 'No';
    String level(List<String> descriptions, int value) =>
        '$value/5 — ${tr(descriptions[(value - 1).clamp(0, 4)])}';
    String note(String v) => v.trim();
    String yesNo(bool? v) => v == null ? '' : yn(v);
    String rated(List<String> descriptions, int? v) =>
        v == null ? '' : level(descriptions, v);
    // Every question is listed; a skipped one has an empty value.
    final rows = <String, String>{};
    rows['Shooter'] = shooterType;
    rows['Shooting'] = yesNo(shooting);
    if (shooting == true) {
      rows['Shooting rate (BPS)'] =
          rated(SuperScoutingV5Config.bpsDescriptions, bps);
      rows['Shooting accuracy'] =
          rated(SuperScoutingV5Config.accuracyDescriptions, accuracy);
      rows['Shooting while moving'] = rated(
        SuperScoutingV5Config.movingShotDescriptions,
        shootingWhileMoving,
      );
      rows['Shooting details'] = note(shootingNote);
    }
    rows['Collection technique'] = collectionTechnique.trim();
    if (collectionSpeed != null) {
      rows['Collection speed'] = level(
        SuperScoutingV5Config.collectionDescriptions,
        collectionSpeed!,
      );
    }
    rows['Climbing'] = climbing == null ? '' : (climbing! ? climbLevel : 'No');
    if (!hasTurret) {
      rows['Times the container was emptied'] = '$containerEmptied';
    }
    rows['Switches to a defensive role'] = yesNo(defensiveRole);
    if (defensiveRole == true) {
      rows['Defensive role details'] = note(defensiveNote);
    }
    rows['Faces defense'] = yesNo(facesDefense);
    if (facesDefense == true) {
      rows['Facing defense details'] = note(facesDefenseNote);
    }
    rows['Defense notes'] = defenseNotes.trim();
    rows['Driving'] = rated(SuperScoutingV5Config.drivingDescriptions, driving);
    rows['Driving notes'] = drivingNotes.trim();
    rows['Robot broke'] = yesNo(broke);
    if (broke == true) rows['Breakage details'] = note(brokeNote);
    rows['Fouls'] = fouls;
    if (committedFouls) rows['Fouls · Description'] = note(foulsNote);
    rows['General notes'] = generalNotes.trim();
    rows['Conclusions'] = conclusions.trim();
    return rows;
  }
}
