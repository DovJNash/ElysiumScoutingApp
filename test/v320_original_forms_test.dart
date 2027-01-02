import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/filled_form.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/widgets/filled_form_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3.2: "If I modify forms, it will not affect forms that have already been
/// submitted; I will see them in their original version."
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FormFile file(String name) =>
      FormFile.tryDecode(File('assets/forms/$name.json').readAsStringSync())!;
  final superFile = file('frc-2026-super');
  final library = FormLibrary.instance;
  final settings = FormSettingsService.instance;
  const broke = 'super.broke';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    settings.debugSet({});
    library.debugSet([
      superFile,
      file('ftc-2026-match'),
      file('ftc-2026-match-v2'),
    ]);
  });
  tearDown(() => settings.debugSet({}));

  /// A form as a scout of this team sends it now.
  FilledForm send(FormAnswers answers) =>
      library.formFor(FormKind.superScouting, '2026test')!.fill(answers);

  test('a question that was off stays away when it is turned on', () {
    settings.debugSet({broke});
    final sent = send(FormAnswers()..set('climbing', true));
    settings.debugSet({});
    expect(library.formOf(sent)!.question('broke'), isNull);
    expect(library.formOf(sent)!.question('climbing'), isNotNull);
  });

  testWidgets('a question that was asked stays when it is turned off',
      (tester) async {
    final sent = send(FormAnswers()..set('climbing', true));
    settings.debugSet({broke});
    expect(library.formOf(sent)!.question('broke'), isNotNull);

    tester.view.physicalSize = const Size(420, 5000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: FilledFormPage(
        kind: FormKind.superScouting,
        filled: sent,
        title: 'Team 254',
        scouterName: 'Noa',
        createdAt: '',
        canEdit: true,
        onSave: (_, __, ___) async {},
      ),
    ));
    expect(find.text('Did the robot break?'), findsOneWidget);
  });

  test('a form from before V3.2 shows every question of its version', () {
    settings.debugSet({broke});
    final old = FilledForm(
      formRef: superFile.ref,
      answers: (FormAnswers()..set('climbing', true)).encode(),
    );
    expect(library.formOf(old)!.questions.length, superFile.questions.length);
  });

  test('correcting a form does not change which questions it has', () {
    settings.debugSet({broke});
    final sent = send(FormAnswers()..set('climbing', true));
    settings.debugSet({'super.climbing'});
    final form = library.formOf(sent)!;
    final again = form.fill(sent.read().copy()..set('climbing', false));
    expect(library.formOf(again)!.questions.map((q) => q.key),
        form.questions.map((q) => q.key));
    expect(again.read().yes('climbing'), isFalse);

    final old = FilledForm(
      formRef: superFile.ref,
      answers: (FormAnswers()..set('climbing', true)).encode(),
    );
    final corrected = library.formOf(old)!.fill(old.read());
    expect(corrected.read().leftOut, isEmpty);
    expect(corrected.answers, old.answers);
  });

  test('a new version of the form does not change a sent one', () {
    final sent = send(FormAnswers()..set('climbing', true));
    library.debugSet([
      superFile,
      superFile.copyWith(version: 2, questions: [
        superFile.question('driving')!,
        const FormQuestion(
            key: 'new', kind: QuestionKind.yesNo, label: FormText('New?')),
      ]),
    ]);
    final form = library.formOf(sent)!;
    expect(form.exact, isTrue);
    expect(form.questions.map((q) => q.key),
        superFile.questions.map((q) => q.key));
  });

  /// Until V3.2 the first FTC match form was shown with later questions.
  test('the first FTC match form has its own questions', () {
    final v1 = file('ftc-2026-match');
    final form = library.formOf(FilledForm(
      formRef: v1.ref,
      answers: (FormAnswers()..set('autoMoved', true)).encode(),
    ))!;
    expect(form.question('autoFlower'), isNotNull);
    expect(form.question('garden')!.split, isTrue);
    expect(form.questions.length, v1.questions.length);
  });
}
