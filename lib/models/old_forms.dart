import 'form_file.dart';
import 'scouting_entry.dart';

/// The match form of V2.2.5 and older, written as a form file. The keys are
/// those of the 2026 form, so old and new forms are counted together. Also
/// used for the data when no form file is loaded.
const FormFile oldMatchForm = FormFile(
  season: 2026,
  kind: FormKind.match,
  version: 0,
  questions: [
    FormQuestion(
      key: 'shot',
      kind: QuestionKind.counter,
      stage: FormStage.during,
      label: FormText('Balls shot'),
      split: true,
      points: 1,
      data: true,
      topic: QuestionTopic.scoring,
    ),
    FormQuestion(
      key: 'delivered',
      kind: QuestionKind.counter,
      stage: FormStage.during,
      label: FormText('Balls delivered'),
      data: true,
      topic: QuestionTopic.delivery,
    ),
    FormQuestion(
      key: 'autoClimb',
      kind: QuestionKind.yesNo,
      stage: FormStage.during,
      label: FormText('Climbed in Autonomous'),
      period: autoPeriod,
      points: 15,
      topic: QuestionTopic.autoClimb,
    ),
    FormQuestion(
      key: 'climb',
      kind: QuestionKind.choice,
      label: FormText('Endgame climb'),
      options: [
        FormOption('Did not climb', none: true),
        FormOption('L1', points: 10),
        FormOption('L2', points: 20),
        FormOption('L3', points: 30),
      ],
      data: true,
      topic: QuestionTopic.climb,
    ),
    FormQuestion(
      key: 'defense',
      kind: QuestionKind.rating,
      label: FormText('Defense it played'),
      zero: FormText('Did not play defense'),
      data: true,
      topic: QuestionTopic.defense,
    ),
    FormQuestion(
      key: 'handling',
      kind: QuestionKind.rating,
      label: FormText('Handling defense'),
      zero: FormText('Nobody defended against it'),
      data: true,
      topic: QuestionTopic.handling,
    ),
    FormQuestion(
      key: 'driver',
      kind: QuestionKind.rating,
      label: FormText('Driving'),
      data: true,
      topic: QuestionTopic.driving,
    ),
    FormQuestion(
      key: 'collect',
      kind: QuestionKind.multi,
      label: FormText('Collected from'),
      options: [
        FormOption('Alliance Zone'),
        FormOption('Neutral Zone'),
        FormOption('Opponent Alliance Zone'),
        FormOption('Outpost'),
        FormOption('Depot'),
        FormOption('Did not collect', none: true),
      ],
      topic: QuestionTopic.collect,
    ),
  ],
);

/// The answers of a match form of any version of the app. A robot that did
/// not show up did nothing: its counts are 0, and nothing is rated.
FormAnswers answersOf(ScoutingEntry entry, {FormFile form = oldMatchForm}) {
  final answers = _answersOf(entry, form);
  // The team's own questions, asked next to the FRC form of 2026 (V3).
  if (entry.form.isEmpty && entry.form.extraRef.isNotEmpty) {
    final own = entry.form.read();
    answers.values.addAll(own.values);
    answers.unseen.addAll(own.unseen);
  }
  return answers;
}

FormAnswers _answersOf(ScoutingEntry entry, FormFile form) {
  if (entry.form.isNotEmpty) {
    return entry.robotShowed ? entry.form.read() : absentAnswers(form);
  }
  final answers = FormAnswers();
  final v4 = entry.v4?.asCombined();
  void counts(num auto, num teleop, num delivered) => answers
    ..setCount('shot', auto.round(), autoPeriod)
    ..setCount('shot', teleop.round(), teleopPeriod)
    ..setCount('delivered', delivered.round());
  void rate(String key, int level) {
    if (level > 0) answers.set(key, level.clamp(1, 5));
  }

  if (v4 == null) {
    // Before the V4 form: only the older number columns.
    counts(
      entry.estimatedFuelValue(entry.autoShoot),
      entry.estimatedFuelValue(entry.teleopShoot),
      0,
    );
    answers
      ..set('autoClimb', false)
      ..set('climb', 'Did not climb')
      ..set('defense', 0)
      ..set('handling', 0)
      ..set('collect', ['Did not collect']);
    if (entry.doingDefence > 0) {
      answers.set('defense', (entry.doingDefence / 2).round().clamp(1, 5));
    }
    rate('driver', (entry.driverSkill / 2).round());
    return answers;
  }

  counts(v4.autoBallsShot, v4.teleopBallsShot, v4.teleopBallsDelivered);
  final from = {
    if (v4.auto.moved && v4.auto.collected) ...v4.auto.collectSources,
    ...v4.teleopActive.collectSources,
  };
  answers
    ..set('autoMoved', v4.auto.moved)
    ..set('autoClimb', v4.auto.moved && v4.auto.climbed)
    ..set(
      'climb',
      v4.endgameClimbLevel.isEmpty ? 'Did not climb' : v4.endgameClimbLevel,
    )
    // -1: it played defense, but how well was not rated.
    ..set('defense', v4.playedDefense ? -1 : 0)
    ..set('handling', v4.facedDefense ? -1 : 0)
    ..set('collect', from.isEmpty ? ['Did not collect'] : from.toList());
  if (v4.playedDefense) rate('defense', v4.defenseRating);
  if (v4.facedDefense) rate('handling', v4.defenseResilience);
  rate('driver', v4.driverSkill);
  if (v4.startZone.isNotEmpty) answers.set('startPos', v4.startZone);
  if (entry.notes.trim().isNotEmpty) answers.set('notes', entry.notes.trim());
  return answers;
}

/// "Did nothing" in the terms of [form].
FormAnswers absentAnswers(FormFile form) {
  final answers = FormAnswers();
  for (final q in form.questions) {
    final none = q.options.where((o) => o.none).firstOrNull;
    switch (q.kind) {
      case QuestionKind.counter when q.split:
        answers.setCount(q.key, 0, autoPeriod);
      case QuestionKind.counter:
        answers.set(q.key, 0);
      case QuestionKind.yesNo when q.stage == FormStage.during || q.scores:
        answers.set(q.key, false);
      case QuestionKind.rating when !q.zero.isEmpty:
        answers.set(q.key, 0);
      case QuestionKind.choice when none != null:
        answers.set(q.key, none.value);
      case QuestionKind.multi when none != null:
        answers.set(q.key, [none.value]);
      default:
        break;
    }
  }
  return answers;
}
