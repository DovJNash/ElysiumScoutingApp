import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/form_file.dart';

FormFile file(String name) =>
    FormFile.tryDecode(File('assets/forms/$name.json').readAsStringSync())!;

/// V3.1.2: scouts count the Hive tips of the whole alliance. A robot gets only
/// the part that its own balls can have made: 8 balls for one tip (20 points).
void main() {
  final v1 = file('ftc-2026-match'), v2 = file('ftc-2026-match-v2');

  FormAnswers answers({required int tips, int? pollen, int? nectar}) {
    final a = FormAnswers()..setCount('tips', tips, teleopPeriod);
    if (pollen != null) a.setCount('pollenScored', pollen, teleopPeriod);
    if (nectar != null) a.setCount('nectarScored', nectar, teleopPeriod);
    return a;
  }

  double? tips(FormAnswers a, [FormFile? form]) =>
      (form ?? v2).pointParts(a)['tips'];

  test('a robot that scored nothing gets nothing for the tips', () {
    expect(tips(answers(tips: 3, pollen: 0, nectar: 0)), 0);
  });

  test('a robot gets the part its own balls can have made', () {
    expect(tips(answers(tips: 8, pollen: 63, nectar: 0)), 157.5);
    // Pollen and Nectar count together, and so do Autonomous and Teleop.
    expect(tips(answers(tips: 8, pollen: 60, nectar: 3)), 157.5);
    final split = answers(tips: 8, pollen: 50, nectar: 3)
      ..setCount('pollenScored', 10, autoPeriod);
    expect(tips(split), 157.5);
  });

  test('never more than the tips that were counted', () {
    expect(tips(answers(tips: 2, pollen: 63, nectar: 0)), 40);
    expect(tips(answers(tips: 0, pollen: 63, nectar: 0)), 0);
    final both = answers(tips: 1, pollen: 63)..setCount('tips', 2, autoPeriod);
    expect(tips(both), 60);
  });

  test('without the balls or the tips the points are not known', () {
    expect(tips(answers(tips: 3)), isNull);
    final unseen = answers(tips: 3, pollen: 9, nectar: 9)
      ..setUnseen('pollenScored', true)
      ..setUnseen('nectarScored', true);
    expect(tips(unseen), isNull);
    // Pollen nobody saw: the untouched Nectar was saved as 0.
    final onlyNectar = answers(tips: 3, nectar: 0)
      ..setUnseen('pollenScored', true);
    expect(tips(onlyNectar), isNull);
    final noTips = answers(tips: 3, pollen: 9)..setUnseen('tips', true);
    expect(tips(noTips), isNull);
  });

  test('a form of version 1 counts the same when version 2 reads it', () {
    final sent = answers(tips: 8, pollen: 63, nectar: 0)
      ..setCount('pollenIntake', 70, teleopPeriod);
    final old = FormAnswers.tryDecode(sent.encode())!;
    expect(tips(old, v1), 157.5);
    expect(tips(old, v2), 157.5);
  });

  test('the points of FRC are still the ones of the form', () {
    final form = file('frc-2026-match');
    final a = FormAnswers();
    for (final q in form.questions.where((q) => q.scores)) {
      if (q.kind == QuestionKind.counter && q.split) {
        a
          ..setCount(q.key, 3, autoPeriod)
          ..setCount(q.key, 4, teleopPeriod);
      }
    }
    final parts = form.pointParts(a);
    final counters = form.questions
        .where((q) => q.scores && q.kind == QuestionKind.counter && q.split);
    expect(counters, isNotEmpty);
    for (final q in counters) {
      expect(parts[q.key], 3 * (q.autoPoints ?? q.points) + 4 * q.points,
          reason: q.key);
    }
  });
}
