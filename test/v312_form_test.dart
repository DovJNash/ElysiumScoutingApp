import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/filled_form.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3.1.2: nobody scores in a Flower or the Garden in Autonomous, so a form
/// of an older app does not show them there when they are empty.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FormFile file(String name) =>
      FormFile.tryDecode(File('assets/forms/$name.json').readAsStringSync())!;
  final v1 = file('ftc-2026-match');
  final library = FormLibrary.instance;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    library.debugSet([v1, file('ftc-2026-match-v2')]);
  });

  TeamForm open(FormAnswers answers) =>
      library.formOf(FilledForm(formRef: v1.ref, answers: answers.encode()))!;

  test('an empty Autonomous Flower and Garden are not shown', () {
    final form = open(FormAnswers()
      ..set('autoMoved', true)
      ..set('autoFlower', false)
      ..setCount('garden', 0, autoPeriod)
      ..setCount('garden', 5, teleopPeriod));
    expect(form.exact, isTrue);
    expect(form.question('autoFlower'), isNull);
    for (final key in ['flowerPollen', 'flowerNectar', 'garden']) {
      expect(form.question(key)!.split, isFalse, reason: key);
      expect(form.question(key)!.period, teleopPeriod, reason: key);
    }
    // Nothing else is different.
    expect(form.questions.length, v1.questions.length - 1);
  });

  /// The question is hidden, but its answer was sent by somebody.
  test('editing a sent form keeps the answer that is not shown', () {
    for (final unseen in [false, true]) {
      final sent = FormAnswers()
        ..set('autoMoved', true)
        ..setCount('garden', 5, teleopPeriod);
      unseen ? sent.unseen.add('autoFlower') : sent.set('autoFlower', false);
      final form = open(sent);
      expect(form.question('autoFlower'), isNull);
      final again = FormAnswers.tryDecode(form.fill(sent).answers)!;
      expect(again.values['autoFlower'], sent.values['autoFlower']);
      expect(again.unseen.contains('autoFlower'), unseen);
      expect(again.count('garden', teleopPeriod), 5);
    }
  });

  test('something that was counted there is still shown', () {
    final form = open(FormAnswers()
      ..set('autoMoved', true)
      ..setCount('garden', 2, autoPeriod));
    expect(form.question('autoFlower'), isNotNull);
    expect(form.question('garden')!.split, isTrue);
  });
}
