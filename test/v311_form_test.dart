import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/widgets/match_form.dart';
import 'package:shared_preferences/shared_preferences.dart';

FormFile file(String name) =>
    FormFile.tryDecode(File('assets/forms/$name.json').readAsStringSync())!;

final v1 = file('ftc-2026-match');
final v2 = file('ftc-2026-match-v2');

const event = CompetitionInfo(
  id: '2627-ILSOM1',
  name: 'South League Meet 1',
  teams: [TeamInfo(number: 9662, name: 'Apollo', logoUrl: '')],
);

/// V3.1.1: the FTC match form has a second version. The forms that were sent
/// with the first one stay as they are.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final library = FormLibrary.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    FormSettingsService.instance.debugSet({});
    library.debugSet([v1, v2]);
  });

  List<String> keys(TeamForm form, FormAnswers answers, int step) =>
      [for (final (q, _) in questionsOfStep(form, answers, step)) q.key];

  /// A form of version 1 with everything that version 2 no longer asks.
  FormAnswers oldAnswers() => FormAnswers()
    ..set('startPos', '0.533,0.936')
    ..set('autoMoved', true)
    ..setCount('pollenIntake', 4, autoPeriod)
    ..setCount('pollenIntake', 6, teleopPeriod)
    ..set('autoFrom', ['Flower', 'Garden'])
    ..set('autoFlower', true)
    ..set('teleopFlower', true)
    ..setCount('flowerPollen', 1, autoPeriod)
    ..setCount('flowerPollen', 2, teleopPeriod)
    ..setCount('garden', 3, autoPeriod)
    ..setCount('garden', 4, teleopPeriod)
    ..set('park', true);

  ScoutingEntry entry(TeamForm form, FormAnswers answers, int number) =>
      matchEntry(
        form,
        answers,
        FormStamp(
          id: '$number',
          uniqueKey: '$number',
          competition: event.id,
          scouterId: 's',
          scouterName: 'Noa',
          team: 9662,
          seconds: 150,
          createdAt: '2026-12-21T10:00:00Z',
        ),
        (level: 'qm', set: 1, number: number),
      );

  TeamStandingSummary summary(List<ScoutingEntry> entries) =>
      AnalyticsService.computeTeamStandings(
        competition: event,
        form: v2,
        superEntries: const [],
        scoutingEntries: entries,
      ).single;

  test('both versions come with the app, and the newest is filled in', () {
    expect(
      FormLibrary.bundled,
      containsAll([
        'assets/forms/ftc-2026-match.json',
        'assets/forms/ftc-2026-match-v2.json',
      ]),
    );
    expect((v1.ref, v2.ref), ('ftc-2026-match-v1', 'ftc-2026-match-v2'));
    expect(library.newest(FormKind.match, 2026, program: 'ftc')!.ref, v2.ref);
  });

  test('Autonomous has no Flower and no Garden', () {
    final form = library.withOwnQuestions(v2);
    final answers = FormAnswers()
      ..set('autoMoved', true)
      ..set('teleopFlower', true);
    final auto = keys(form, answers, 1), teleop = keys(form, answers, 2);
    for (final key in ['teleopFlower', 'flowerPollen', 'flowerNectar']) {
      expect(auto, isNot(contains(key)));
      expect(teleop, contains(key));
    }
    expect(auto, isNot(contains('garden')));
    expect(teleop, contains('garden'));
    expect([for (final o in v2.question('autoFrom')!.options) o.value],
        ['Floor', 'Did not collect']);
    expect([for (final o in v2.question('teleopFrom')!.options) o.value],
        ['Floor', 'Flower', 'Garden', 'Did not collect']);
  });

  test('the Hive comes first, and Pollen intake is gone', () {
    final form = library.withOwnQuestions(v2);
    final answers = FormAnswers()..set('autoMoved', true);
    expect(keys(form, answers, 1).take(2), ['autoMoved', 'tips']);
    expect(keys(form, answers, 2).first, 'tips');
    expect(v2.question('pollenIntake'), isNull);
    expect(v2.question('nectarIntake'), isNotNull);
  });

  test('a form of version 1 still opens with all its answers', () {
    final sent = entry(library.withOwnQuestions(v1), oldAnswers(), 1);
    expect(sent.form.formRef, v1.ref);
    final opened = library.formOf(sent.form)!;
    expect((opened.shared.ref, opened.exact), (v1.ref, true));
    final answers = FormAnswers.tryDecode(sent.form.answers)!;
    for (final key in oldAnswers().values.keys) {
      expect(opened.question(key), isNotNull, reason: key);
      expect(answers.textOf(key), oldAnswers().textOf(key), reason: key);
    }
    expect(answers.count('flowerPollen', autoPeriod), 1);
    expect(answers.count('garden', autoPeriod), 3);
  });

  test('an unfinished form of version 1 keeps its questions', () {
    final form = library.formOfDraft(v1.ref, '')!;
    expect(form.shared.ref, v1.ref);
    expect(keys(form, oldAnswers(), 1),
        containsAll(['pollenIntake', 'autoFlower', 'flowerPollen', 'garden']));
  });

  group('Nothing put into a Flower', () {
    FormAnswers filled(void Function(FormAnswers a) set) {
      final form = library.withOwnQuestions(v2);
      final answers = FormAnswers()..set('autoMoved', true);
      set(answers);
      countUntouchedAsZero(form, answers);
      return FormAnswers.tryDecode(form.fill(answers).answers)!;
    }

    test('is a 0', () {
      final answers = filled((a) => a.set('teleopFlower', false));
      expect(answers.count('flowerPollen'), 0);
      expect(answers.count('flowerNectar'), 0);
    });

    test('also when a number was tapped before the No', () {
      final answers = filled((a) => a
        ..setCount('flowerPollen', 3)
        ..set('teleopFlower', false));
      expect(answers.count('flowerPollen'), 0);
    });

    test('is not known when the scout did not see it', () {
      final answers = filled((a) => a.setUnseen('teleopFlower', true));
      expect(answers.has('flowerPollen'), isFalse);
    });
  });

  test('old and new forms count the same points', () {
    // 3 balls in a Flower (2 each), 7 in the Garden (1 each), parked (5).
    final old = entry(library.withOwnQuestions(v1), oldAnswers(), 1);
    expect(summary([old]).compositeRating, 18);
    final now = FormAnswers()
      ..set('startPos', '0.533,0.936')
      ..set('autoMoved', true)
      ..set('teleopFlower', true)
      ..setCount('flowerPollen', 3)
      ..setCount('garden', 7)
      ..set('park', true);
    final newer = entry(library.withOwnQuestions(v2), now, 2);
    expect(summary([newer]).compositeRating, 18);
    expect(summary([old, newer]).compositeRating, 18);
    // The Data page counts the old Autonomous and Teleop together.
    final garden = v2.numbers.firstWhere((n) => n.id == 'garden');
    expect(garden.of(oldAnswers()), 7);
  });
}
