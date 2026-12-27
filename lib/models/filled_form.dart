import '../services/form_library.dart';
import '../services/locale_service.dart';
import 'form_file.dart';

/// The V2.3 part of a submitted form: the answers, and which version of
/// which form file they were given in. Empty for forms sent by older
/// versions of the app.
class FilledForm {
  final String formRef;
  final String answers;

  /// The team's own questions. Other teams never get these.
  final String extraRef;
  final String extraAnswers;

  const FilledForm({
    this.formRef = '',
    this.answers = '',
    this.extraRef = '',
    this.extraAnswers = '',
  });

  static const none = FilledForm();

  bool get isEmpty => formRef.isEmpty;
  bool get isNotEmpty => !isEmpty;

  /// The season of the game it was filled in for. Before V2.3 the app only
  /// had the form of 2026.
  int get season =>
      int.tryParse(formRef.split('-').elementAtOrNull(1) ?? '') ?? 2026;

  factory FilledForm.fromMap(Map<String, dynamic> m) {
    String s(String k) => (m[k] ?? '').toString();
    final form = FilledForm(
      formRef: s('formRef'),
      answers: s('answers'),
      extraRef: s('extraRef'),
      extraAnswers: s('extraAnswers'),
    );
    return form.formRef.isEmpty && form.extraRef.isEmpty ? none : form;
  }

  /// The columns of the database tables.
  Map<String, dynamic> toMap() => {
        'formRef': formRef,
        'answers': answers,
        'extraRef': extraRef,
        'extraAnswers': extraAnswers,
      };

  static final _read = Expando<FormAnswers>();

  /// All the answers together. Shared by everyone who reads the form: use
  /// [FormAnswers.copy] to change them.
  FormAnswers read() => _read[this] ??= _decode();

  FormAnswers _decode() {
    final all = FormAnswers.tryDecode(answers) ?? FormAnswers();
    if (FormAnswers.tryDecode(extraAnswers) case final own?) {
      all.values.addAll(own.values);
      all.unseen.addAll(own.unseen);
    }
    return all;
  }

  /// Question and answer, as they were asked (empty answers are left out).
  /// For a spreadsheet ([table]) every number has its own field, so it can
  /// be added up there.
  Map<String, String> detailRows({bool table = false}) {
    final form = FormLibrary.instance.formOf(this);
    if (form == null) return const {};
    final answers = read();
    final t = LocaleService.instance.text;
    final rows = <String, String>{};
    void add(String title, String text) {
      if (text.isEmpty) return;
      var name = title;
      // Two questions can have the same words.
      for (var n = 2; rows.containsKey(name); n++) {
        name = '$title ($n)';
      }
      rows[name] = text;
    }

    for (final q in form.asked(answers)) {
      final number = table && answers.has(q.key) && !answers.isUnseen(q.key);
      if (number && q.kind == QuestionKind.counter && q.split) {
        add('${q.title} (${t('Autonomous')})',
            '${answers.count(q.key, autoPeriod) ?? ''}');
        add('${q.title} (${t('Teleop')})',
            '${answers.count(q.key, teleopPeriod) ?? ''}');
      } else if (number && q.kind == QuestionKind.rating) {
        add(q.title, '${answers.count(q.key) ?? ''}');
      } else {
        add(q.title, answers.shown(q));
      }
    }
    return rows;
  }
}
