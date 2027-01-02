import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/question_list.dart';

/// V3.2: the forms of a new game come from a plain list of questions.
void main() {
  const top = '''
season: 2027
game: BIOCORE
timing: auto 20, pause 3, teleop 140, endgame 30
''';
  const good = '''
$top
# what the robot does
== match
-- during
shot | counter | Pieces shot | חלקים שנורו | split steps=1,5
scored | counter | Pieces scored | חלקים שנכנסו | split steps=1,5 points=2 auto=4 data about=scoring
  rate: Accuracy | דיוק | of=shot
-- after
climb | choice | Climb | Climb | data about=climb
  - Did not climb | לא עשה Climb | none
  - Low | נמוך | points=3
  - L2 | = | points=5
why | text | Why not? | למה לא? | lines=2 when="climb:Did not climb"
  hint: In a sentence | במשפט
driver | rating | Driving | נהיגה | data
  - Bad | גרוע
  - Weak | חלש
  - Fine | בסדר
  - Good | טוב
  - Great | מצוין
  zero: Did not drive | לא נסע

== pit
drive | yesNo | Does it have swerve? | יש לו swerve? | optional
''';

  test('a list becomes a form for each part', () {
    final list = readQuestionList(good);
    expect(list.problems, isEmpty);
    expect(list.missingPictures, isEmpty);
    expect(
        list.forms.map((f) => f.ref), ['frc-2027-match-v1', 'frc-2027-pit-v1']);

    final match = list.forms.first;
    expect(match.game, 'BIOCORE');
    expect(match.timing.pause, 3);
    final scored = match.question('scored')!;
    expect(scored.stage, FormStage.during);
    expect(scored.split, isTrue);
    expect(scored.steps, [1, 5]);
    expect(scored.points, 2);
    expect(scored.autoPoints, 4);
    expect(scored.data, isTrue);
    expect(scored.topic, QuestionTopic.scoring);
    expect(scored.outOf, 'shot');
    expect(scored.rate, const FormText('Accuracy', 'דיוק'));

    final climb = match.question('climb')!;
    expect(climb.options.map((o) => o.value), ['Did not climb', 'Low', 'L2']);
    expect(climb.options.first.none, isTrue);
    expect(climb.options[1].points, 3);
    expect(climb.options[1].label.he, 'נמוך');

    final why = match.question('why')!;
    expect(why.when!.key, 'climb');
    expect(why.when!.equals, 'Did not climb');
    expect(why.lines, 2);
    expect(why.hint.he, 'במשפט');

    final driver = match.question('driver')!;
    expect(driver.levels, hasLength(5));
    expect(driver.zero.en, 'Did not drive');
    expect(list.forms.last.question('drive')!.optional, isTrue);
  });

  test('the form file keeps everything', () {
    for (final form in readQuestionList(good).forms) {
      expect(FormFile.tryDecode(form.encode())!.encode(), form.encode());
    }
  });

  /// One mistake in a match form, on line 7.
  void mistake(String name, String questions, String words) =>
      test('says where: $name', () {
        final list = readQuestionList('$top\n== match\n-- after\n$questions');
        expect(list.problems, hasLength(1), reason: '${list.problems}');
        expect(list.problems.single, startsWith('Line 7: '));
        expect(list.problems.single, contains(words));
      });

  mistake('no Hebrew', 'a | yesNo | Did it?', 'Hebrew');
  mistake('empty Hebrew', 'a | yesNo | Did it? | ', 'Hebrew');
  mistake('an unknown kind', 'a | slider | Did it? | האם?', 'slider');
  mistake('an unknown word', 'a | yesNo | Did it? | האם? | pionts=3', 'pionts');
  mistake('not a number', 'a | yesNo | Did it? | האם? | points=x', 'points');
  mistake('an unknown topic', 'a | yesNo | Did it? | האם? | about=x', 'about');
  mistake('a condition on nothing', 'a | yesNo | Did it? | האם? | when=b:Yes',
      '"b"');
  mistake('one answer', 'a | choice | Which? | איזה?\n  - One | אחד', 'two');
  mistake('two of five meanings',
      'a | rating | How? | איך?\n  - One | אחד\n  - Two | שתיים', 'five');
  mistake('no lines between the parts', 'a, yesNo, Did it?', '|');

  test('says where: the same key twice', () {
    final list = readQuestionList('$top\n== match\n-- after\n'
        'a | yesNo | One? | אחד?\na | yesNo | Two? | שתיים?');
    expect(list.problems.single, startsWith('Line 8: '));
    expect(list.problems.single, contains('"a"'));
  });

  test('says where: a condition with an answer that does not exist', () {
    final list = readQuestionList('$top\n== match\n-- after\n'
        'a | yesNo | One? | אחד?\nb | text | Two? | שתיים? | when=a:Maybe');
    expect(list.problems.single, startsWith('Line 8: '));
    expect(list.problems.single, contains('Maybe'));
  });

  test('a list without a season or a form says so', () {
    expect(readQuestionList('== match\n-- after\na | yesNo | A? | א?').problems,
        [contains('season')]);
    expect(readQuestionList(top).problems, [contains('==')]);
    expect(readQuestionList('').problems, isNotEmpty);
  });

  /// On game day the picture may come last, in the form editor.
  test('a place on the field without a picture is told apart', () {
    final list = readQuestionList('$top\n== match\n-- before\n'
        'start | field | Where? | איפה?\n  - Left | שמאל | area=0,0,10,10');
    expect(list.problems, isEmpty);
    expect(list.missingPictures.single, contains('Where?'));
    expect(list.forms.single.question('start')!.options.single.area,
        [0, 0, 10, 10]);

    final full = readQuestionList('$top\n== match\n-- before\n'
        'start | field | Where? | איפה? | image=asset:a.png size=100x50\n'
        '  - Left | שמאל | area=0,0,10,10');
    expect(full.missingPictures, isEmpty);
    expect(full.forms.single.question('start')!.imageWidth, 100);
  });

  group('the starter list', () {
    final file = File('tool/forms/frc-2027-starter.txt');

    test('has no mistakes and all three forms', () {
      final list = readQuestionList(file.readAsStringSync());
      expect(list.problems, isEmpty);
      expect(list.missingPictures, isEmpty);
      expect(list.forms.map((f) => f.kind), FormKind.values);
      expect(list.forms.every((f) => f.season == 2027), isTrue);
    });

    test('is not in the app: it would replace the questions of today', () {
      final names = Directory('assets/forms')
          .listSync()
          .map((f) => f.uri.pathSegments.last);
      expect(names.where((n) => n.startsWith('frc-2027')), isEmpty);
    });
  });
}
