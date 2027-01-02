import '../models/form_file.dart';
import '../models/match_title.dart';
import '../models/super_scouting_entry.dart';
import 'event_averages.dart';
import 'form_library.dart';

/// The reports of one match of a robot.
typedef SuperMatch = ({
  String level,
  int set,
  int number,
  List<SuperScoutingEntry> reports,
});

/// The reports by match, in the order the matches are played. Practice
/// matches do not count. A report without a match is on its own, at the end.
List<SuperMatch> superMatches(Iterable<SuperScoutingEntry> reports) {
  final byMatch = <Object, SuperMatch>{};
  for (final e in reports) {
    if (e.isPractice) continue;
    final match = e.v5;
    final number = match?.matchNumber ?? 0;
    final level = match?.matchLevel ?? 'qm', set = match?.matchSet ?? 1;
    byMatch
        .putIfAbsent(
          number > 0 ? (level, set, number) : e.uniqueKey,
          () => (level: level, set: set, number: number, reports: []),
        )
        .reports
        .add(e);
  }
  const levels = ['qm', 'ef', 'qf', 'sf', 'f'];
  int place(SuperMatch m) => m.number > 0 ? levels.indexOf(m.level) : 9;
  return byMatch.values.toList()
    ..sort((a, b) {
      final level = place(a).compareTo(place(b));
      if (level != 0) return level;
      final set = a.set.compareTo(b.set);
      return set != 0 ? set : a.number.compareTo(b.number);
    });
}

/// The averages for the answers of one team's reports.
TeamAverages superAverages(Iterable<SuperScoutingEntry> reports) =>
    TeamAverages([
      for (final m in superMatches(reports))
        [
          for (final e in m.reports)
            if (e.form.isNotEmpty) e.form.read(),
        ],
    ]);

/// A rating or a number of the reports: its average, and by match (null:
/// nobody answered it in that match).
typedef SuperNumber = ({
  FormQuestion question,
  double average,
  List<(String, double?)> byMatch,
});

/// How often each answer was given, the most often first, in [reports]
/// reports that answered the question.
typedef SuperAnswer = ({
  FormQuestion question,
  int reports,
  List<(String, int)> counts,
});

typedef SuperNote = ({
  FormQuestion question,
  String text,
  SuperScoutingEntry report,
});

/// All Super Scouting reports of one team together (V3.2).
class SuperSummary {
  final int reports;
  final int matches;
  final List<SuperNumber> numbers;
  final List<SuperAnswer> answers;

  /// The three newest ones, the newest first.
  final List<SuperNote> notes;

  const SuperSummary._({
    required this.reports,
    required this.matches,
    required this.numbers,
    required this.answers,
    required this.notes,
  });

  /// null: no report can be counted (only practice matches, or reports from
  /// before the form files).
  static SuperSummary? of(Iterable<SuperScoutingEntry> all) {
    final matches = [
      for (final m in superMatches(all))
        (
          name: m.number > 0 ? shortMatchTitle(m.level, m.set, m.number) : '',
          reports: [
            for (final e in m.reports)
              if (FormLibrary.instance.formOf(e.form) != null) e,
          ],
        ),
    ]..removeWhere((m) => m.reports.isEmpty);
    if (matches.isEmpty) return null;
    final reports = [for (final m in matches) ...m.reports]
      ..sort((a, b) => b.createdAtTime.compareTo(a.createdAtTime));

    // The newest version of a question comes first.
    final questions = <String, FormQuestion>{};
    for (final e in reports) {
      for (final q in FormLibrary.instance.formOf(e.form)!.questions) {
        questions.putIfAbsent(q.key, () => q);
      }
    }
    final answers = [
      for (final m in matches) [for (final e in m.reports) e.form.read()],
    ];

    SuperNumber? number(FormQuestion q) {
      final average = averageAnswer(answers, q);
      return average == null
          ? null
          : (
              question: q,
              average: average,
              byMatch: [
                for (final (i, m) in matches.indexed)
                  (m.name, averageAnswer([answers[i]], q)),
              ],
            );
    }

    SuperAnswer? answer(FormQuestion q) {
      final given = [
        for (final forms in answers)
          for (final a in forms)
            if (a.has(q.key))
              q.kind == QuestionKind.multi ? a.list(q.key) : [a.textOf(q.key)],
      ];
      if (given.isEmpty) return null;
      final counts = <String, int>{};
      for (final value in given.expand((v) => v)) {
        counts.update(value, (n) => n + 1, ifAbsent: () => 1);
      }
      return (
        question: q,
        reports: given.length,
        counts: [
          for (final e in counts.entries) (e.key, e.value),
        ]..sort((a, b) =>
            b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.compareTo(b.$1)),
      );
    }

    final notes = [
      for (final e in reports)
        for (final q in FormLibrary.instance.formOf(e.form)!.questions)
          if (q.kind == QuestionKind.text && e.form.read().has(q.key))
            (
              question: q,
              text: e.form.read().textOf(q.key).trim(),
              report: e,
            ),
    ];

    return SuperSummary._(
      reports: reports.length,
      matches: matches.length,
      numbers: [
        for (final q in questions.values)
          if (number(q) case final n?) n,
      ],
      answers: [
        for (final q in questions.values)
          if (const {
            QuestionKind.yesNo,
            QuestionKind.choice,
            QuestionKind.multi,
            QuestionKind.field,
          }.contains(q.kind))
            if (answer(q) case final a?) a,
      ],
      notes: notes.take(3).toList(),
    );
  }
}
