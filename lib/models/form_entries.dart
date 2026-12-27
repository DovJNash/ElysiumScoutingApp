import '../services/form_library.dart';
import 'form_file.dart';
import 'pit_scouting_entry.dart';
import 'scouting_entry.dart';
import 'scouting_form_config.dart';
import 'scouting_v4.dart';
import 'super_scouting_entry.dart';
import 'super_scouting_v5.dart';

/// Who filled a form in and when.
class FormStamp {
  final String id;
  final String uniqueKey;
  final String competition;
  final String scouterId;
  final String scouterName;
  final int team;
  final int seconds;
  final String createdAt;
  final bool isSynced;

  const FormStamp({
    required this.id,
    required this.uniqueKey,
    required this.competition,
    required this.scouterId,
    required this.scouterName,
    required this.team,
    required this.seconds,
    required this.createdAt,
    this.isSynced = false,
  });
}

/// The match a form is about.
typedef FormMatch = ({String level, int set, int number});

/// Whether the older columns can say what these answers say. They were made
/// for the 2026 game.
bool _hasOldColumns(TeamForm form) =>
    form.shared.program == 'frc' && form.shared.season == 2026;

/// A match form. The answers of the 2026 game also go into the older
/// columns, so phones with an older version of the app can read them.
ScoutingEntry matchEntry(
  TeamForm form,
  FormAnswers answers,
  FormStamp stamp,
  FormMatch match, {
  bool robotShowed = true,
}) {
  final old = robotShowed && _hasOldColumns(form) ? _v4(answers) : null;
  // Every team reads the older columns: only shared questions go in there.
  final start = form.shared.questions
      .where((q) =>
          (q.kind == QuestionKind.field || q.kind == QuestionKind.robot) &&
          q.stage == FormStage.before &&
          answers.has(q.key))
      .firstOrNull;
  return ScoutingEntry(
    id: stamp.id,
    uniqueKey: stamp.uniqueKey,
    competition: stamp.competition,
    scouterId: stamp.scouterId,
    scouterName: stamp.scouterName,
    teamNum: stamp.team,
    matchNum: match.number,
    matchLevel: match.level,
    matchSet: match.set,
    startPos: robotShowed && start != null ? answers.textOf(start.key) : '',
    exitPos: old == null ? '' : (old.auto.moved ? 'Moved' : 'None'),
    autoShoot: old?.autoBallsShot ?? 0,
    autoIntake: 0,
    allianceCount: 0,
    neutralCount: 0,
    opponentCount: 0,
    teleopShoot: old?.teleopBallsShot ?? 0,
    teleopIntake: old?.teleopBallsDelivered ?? 0,
    robotShowed: robotShowed,
    teleopFuelsDelivered: old?.teleopBallsDelivered ?? 0,
    playedDefense: old?.playedDefense ?? false,
    defenseRating: old?.defenseRating ?? 0,
    dealtWithDefense: old?.facedDefense ?? false,
    defenseResilience: old?.defenseResilience ?? 0,
    climbed: old?.endgameClimbed ?? false,
    climbLevel: old?.endgameClimbLevel ?? '',
    doingDefence: old?.defenseRating ?? 0,
    standDefence: old?.defenseResilience ?? 0,
    driverSkill: old?.driverSkillOutOf10 ?? 0,
    notes: robotShowed
        ? answers.textOf(form.shared.about(QuestionTopic.notes)?.key ?? 'notes')
        : 'Robot did not show up.',
    v4Data: old?.encode() ?? '',
    form: form.fill(robotShowed ? answers : FormAnswers()),
    durationSeconds: stamp.seconds,
    createdAt: stamp.createdAt,
    isSynced: stamp.isSynced,
  );
}

ScoutingV4Data _v4(FormAnswers a) {
  final autoShot = a.count('shot', autoPeriod) ?? 0;
  final teleopShot = a.count('shot', teleopPeriod) ?? 0;
  final delivered = a.count('delivered') ?? 0;
  final defense = a.count('defense') ?? 0;
  final handling = a.count('handling') ?? 0;
  final climb = a.textOf('climb');
  final climbed = ScoutingFormConfig.climbLevels.contains(climb);
  final autoClimb = a.yes('autoClimb') ?? false;
  return ScoutingV4Data.combined(
    startZone: a.textOf('startPos'),
    auto: AutoV4()
      // The older form counts Autonomous only for a robot that moved.
      ..moved = (a.yes('autoMoved') ?? false) || autoShot > 0 || autoClimb
      ..ballsShot = autoShot
      ..climbed = autoClimb,
    active: TeleopPhaseV4(active: true)
      ..scored = teleopShot > 0
      ..ballsShot = teleopShot
      ..collectSources = [
        for (final from in a.list('collect'))
          if (ScoutingFormConfig.collectSources.contains(from)) from,
      ]
      ..facedDefense = handling > 0
      ..defenseHandling = handling,
    inactive: TeleopPhaseV4(active: false)
      ..actions = [
        if (defense > 0) 'Defense',
        if (delivered > 0) 'Delivery',
      ]
      ..defenseEffectiveness = defense
      ..ballsDelivered = delivered,
    endgame: EndgameV4()
      ..climbed = climbed
      ..climbLevel = climbed ? climb : '',
    driverSkill: a.count('driver') ?? 0,
  );
}

/// A Super Scouting report. The match is always kept in the older column:
/// the lists of reports read it from there.
SuperScoutingEntry superEntry(
  TeamForm form,
  FormAnswers answers,
  FormStamp stamp,
  FormMatch match,
) {
  final old = _hasOldColumns(form) ? _v5(answers) : SuperV5Data();
  old
    ..matchLevel = match.level
    ..matchSet = match.set
    ..matchNumber = match.number;
  final columns =
      _hasOldColumns(form) ? old.legacyColumns() : const <String, String>{};
  String column(String name) => columns[name] ?? '';
  return SuperScoutingEntry(
    id: stamp.id,
    uniqueKey: stamp.uniqueKey,
    competition: stamp.competition,
    scouterId: stamp.scouterId,
    scouterName: stamp.scouterName,
    teamNum: stamp.team,
    auto: column('auto'),
    autoExitPath: column('autoExitPath'),
    bps: column('bps'),
    shootingLimits: column('shootingLimits'),
    missPercent: column('missPercent'),
    intakeSpeed: column('intakeSpeed'),
    robotCap: column('RobotCap'),
    robotLimits: column('robotLimits'),
    driverSkills: column('driverSkills'),
    penalties: column('penalties'),
    bumpSpeed: column('bumpSpeed'),
    driverTechnique: column('DriverTechnique'),
    defenceStyle: column('defenceStyle'),
    shootingWhileMoving: column('shootingWhileMoving'),
    climbCapability: column('climbCapability'),
    v5Data: old.encode(),
    form: form.fill(answers),
    durationSeconds: stamp.seconds,
    createdAt: stamp.createdAt,
    isSynced: stamp.isSynced,
  );
}

SuperV5Data _v5(FormAnswers a) {
  int? rating(String key) {
    final level = a.count(key) ?? 0;
    return level < 1 ? null : level.clamp(1, 5);
  }

  return SuperV5Data()
    ..shooterType = a.textOf('shooterType')
    ..shooting = a.yes('shooting')
    ..bps = rating('bps')
    ..accuracy = rating('accuracy')
    ..shootingWhileMoving = rating('shootingWhileMoving')
    ..shootingNote = a.textOf('shootingNote')
    ..collectionTechnique = a.textOf('collectionTechnique')
    ..climbing = a.yes('climbing')
    ..climbLevel = a.textOf('climbLevel')
    ..containerEmptied = a.count('containerEmptied') ?? 0
    ..defensiveRole = a.yes('defensiveRole')
    ..defensiveNote = a.textOf('defensiveNote')
    ..facesDefense = a.yes('facesDefense')
    ..facesDefenseNote = a.textOf('facesDefenseNote')
    ..defenseNotes = a.textOf('defenseNotes')
    ..driving = rating('driving')
    ..drivingNotes = a.textOf('drivingNotes')
    ..broke = a.yes('broke')
    ..brokeNote = a.textOf('brokeNote')
    ..fouls = a.textOf('fouls')
    ..foulsNote = a.textOf('foulsNote')
    ..generalNotes = a.textOf('generalNotes')
    ..conclusions = a.textOf('conclusions');
}

/// A pit form. [visitMatch] and [malfunction] are of a pit visit after a
/// match (V1.5).
PitScoutingEntry pitEntry(
  TeamForm form,
  FormAnswers answers,
  FormStamp stamp, {
  String visitMatch = '',
  String malfunction = '',
}) {
  final filled = form.fill(answers);
  final asked = {for (final q in form.asked(answers)) q.key};
  return PitScoutingEntry(
    id: stamp.id,
    uniqueKey: stamp.uniqueKey,
    competition: stamp.competition,
    scouterId: stamp.scouterId,
    scouterName: stamp.scouterName,
    teamNum: stamp.team,
    autonomousTypes: _hasOldColumns(form) ? answers.textOf('autonomous') : '',
    strengths: '',
    difficulties: '',
    defense: '',
    otherNotes: '',
    v5Data: PitScoutingEntry.encodeV5({
      if (_hasOldColumns(form))
        for (final field in PitScoutingV5Config.fields)
          if (asked.contains(field.key))
            field.key: answers.textOf(field.key).trim(),
      PitScoutingV5Config.visitMatchKey: visitMatch,
      PitScoutingV5Config.malfunctionKey: malfunction,
    }),
    form: filled,
    durationSeconds: stamp.seconds,
    createdAt: stamp.createdAt,
    isSynced: stamp.isSynced,
  );
}
