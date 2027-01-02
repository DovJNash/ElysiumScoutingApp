import 'dart:convert';

import '../models/form_file.dart';
import '../models/question_list.dart';
import 'locale_service.dart';

/// V3.2: the form of [kind] for [season] out of a file an admin chose, which
/// is a list of questions ([readQuestionList]) or a form file. Without a form
/// the second part says what is wrong with the file.
(FormFile?, List<String>) loadedForm(
  String text, {
  required FormKind kind,
  required int season,
}) {
  final t = LocaleService.instance.text;
  final List<FormFile> forms;
  final isFile = text.replaceFirst('\uFEFF', '').trimLeft().startsWith('{');
  if (isFile) {
    final file = FormFile.tryDecode(text.replaceFirst('\uFEFF', ''));
    if (file == null || file.questions.isEmpty) {
      return (null, [t('This file cannot be read.')]);
    }
    // The reader leaves out what it does not know. Here nothing may be lost.
    final raw = (json.decode(text.replaceFirst('\uFEFF', '')) as Map);
    if ((raw['questions'] as List).length != file.questions.length) {
      return (null, [t('Some questions in this file cannot be read.')]);
    }
    if (file.team != 0) {
      return (null, [t("This file has one team's own questions.")]);
    }
    forms = [file];
  } else {
    final list = readQuestionList(text);
    if (list.problems.isNotEmpty) return (null, list.problems);
    forms = list.forms;
  }
  final form = forms.where((f) => f.kind == kind).firstOrNull;
  if (form == null) {
    return (
      null,
      [t('This file has no form of this kind.')],
    );
  }
  if (form.season != season || form.program != 'frc') {
    return (
      null,
      [
        t('This file is for {year}. Choose that season first.').replaceAll(
            '{year}', '${form.program.toUpperCase()} ${form.season}'),
      ],
    );
  }
  // The form editor can add the picture of a [QuestionKind.field], but not
  // this one.
  if (form.questions
      .any((q) => q.kind == QuestionKind.robot && q.image.isEmpty)) {
    return (null, [t('This file has a question without a picture.')]);
  }
  return (form, const []);
}
