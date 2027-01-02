import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/filled_form.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The first FTC match form also asked about the Flower and the Garden in
/// Autonomous. Since V3.2 a form that was sent with it is shown as it was.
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

  test('an empty AUTO Flower and Garden are shown as they were asked',
      () {
    final form = open(FormAnswers()
      ..set('autoMoved', true)
      ..set('autoFlower', false)
      ..setCount('garden', 0, autoPeriod)
      ..setCount('garden', 5, teleopPeriod));
    expect(form.exact, isTrue);
    expect(form.questions.map((q) => q.key), v1.questions.map((q) => q.key));
    expect(form.question('garden')!.split, isTrue);
  });

  test('editing a sent form keeps its answers', () {
    for (final unseen in [false, true]) {
      final sent = FormAnswers()
        ..set('autoMoved', true)
        ..setCount('garden', 5, teleopPeriod);
      unseen ? sent.unseen.add('autoFlower') : sent.set('autoFlower', false);
      final again = FormAnswers.tryDecode(open(sent).fill(sent).answers)!;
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
