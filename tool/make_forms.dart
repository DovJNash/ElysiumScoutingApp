import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/question_list.dart';

/// V3.2: makes the form files of a game from a list of questions.
///
///     flutter test tool/make_forms.dart --dart-define=LIST=tool/forms/frc-2027-starter.txt
///
/// The files are written to build/forms. With a mistake in the list nothing is
/// written. It runs as a test because the app's own form reader needs Flutter.
void main() {
  const path = String.fromEnvironment('LIST');

  test('make the forms of $path', () {
    if (path.isEmpty) fail('Add --dart-define=LIST=<the list>');
    final list = readQuestionList(File(path).readAsStringSync());
    final wrong = [...list.problems, ...list.missingPictures];
    if (wrong.isNotEmpty) fail(wrong.join('\n'));

    final folder = Directory('build/forms')..createSync(recursive: true);
    for (final form in list.forms) {
      final file = File('${folder.path}/'
          '${form.program}-${form.season}-${form.kind.id}.json');
      file.writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert(form.toJson())}\n');
      // ignore: avoid_print
      print('${file.path}: ${form.questions.length} questions');
    }
  });
}
