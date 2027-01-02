import 'form_file.dart';

/// V3.2: the forms of a new game, written as a plain list of questions.
///
///     season: 2027
///     game: BIOCORE
///     timing: auto 20, pause 3, teleop 140, endgame 30
///
///     == match
///     -- after
///     climb | choice | Climb | Climb | data about=climb
///       - No | לא | none
///       - Low | נמוך | points=3
///
/// `==` starts a form (match, super, pit) and `--` a part of the match
/// (before, during, after). `=` in place of the Hebrew: the same word.
class QuestionList {
  final List<FormFile> forms;

  /// What has to be fixed, with the line it is on.
  final List<String> problems;

  /// Questions about a place that have no picture yet. In the app the picture
  /// can be added in the form editor.
  final List<String> missingPictures;

  const QuestionList(this.forms, this.problems, this.missingPictures);
}

QuestionList readQuestionList(String text) => _Reader().read(text);

class _Mistake implements Exception {
  final String text;
  const _Mistake(this.text);
}

/// A question and the lines under it.
class _Raw {
  final int line;
  final List<String> parts;
  final FormStage stage;
  final under = <(int, String)>[];
  _Raw(this.line, this.parts, this.stage);
}

class _Reader {
  final _problems = <(int, String)>[];
  final _pictures = <String>[];
  final _questions = <FormKind, List<_Raw>>{};

  String _program = 'frc', _game = '';
  int? _season;
  FormTiming _timing = const FormTiming();

  void _try(int line, void Function() read) {
    try {
      read();
    } on _Mistake catch (e) {
      _problems.add((line, e.text));
    }
  }

  QuestionList read(String text) {
    FormKind? kind;
    FormStage? stage;
    _Raw? last;
    for (final (i, full)
        in text.replaceFirst('\uFEFF', '').split('\n').indexed) {
      final row = full.trim(), line = i + 1;
      if (row.isEmpty || row.startsWith('#')) continue;
      _try(line, () {
        if (row.startsWith('==')) {
          final name = row.replaceAll('=', '').trim().toLowerCase();
          kind = FormKind.of(name) ??
              (throw _Mistake('"$name" is not match, super or pit.'));
          _questions.putIfAbsent(kind!, () => []);
          stage = null;
          last = null;
        } else if (row.startsWith('--')) {
          final name = row.replaceAll('-', '').trim().toLowerCase();
          if (kind != FormKind.match) {
            throw const _Mistake('Only the match form has parts.');
          }
          stage = FormStage.values.where((s) => s.name == name).firstOrNull ??
              (throw _Mistake('"$name" is not before, during or after.'));
          last = null;
        } else if (row.startsWith('-') ||
            row.startsWith('hint:') ||
            row.startsWith('zero:') ||
            row.startsWith('rate:')) {
          if (last == null) throw const _Mistake('There is no question above.');
          last!.under.add((line, row));
        } else if (kind == null) {
          _about(row);
        } else {
          final parts = _parts(row);
          if (parts.length < 3) {
            throw const _Mistake('Write: key | kind | English | Hebrew');
          }
          if (kind == FormKind.match && stage == null) {
            throw const _Mistake('Write "-- before", "-- during" or '
                '"-- after" above the questions.');
          }
          last = _Raw(line, parts, stage ?? FormStage.after);
          _questions[kind]!.add(last!);
        }
      });
    }

    final forms = <FormFile>[
      for (final kind in FormKind.values)
        if (_questions[kind] case final raws?)
          FormFile(
            program: _program,
            season: _season ?? 0,
            kind: kind,
            version: 1,
            game: _game,
            timing: _timing,
            questions: _build(raws),
          ),
    ];
    _problems.sort((a, b) => a.$1.compareTo(b.$1));
    return QuestionList(
      forms,
      [
        if (_season == null) 'Write the season at the top: "season: 2027".',
        if (forms.isEmpty) 'Write a form: "== match", "== super" or "== pit".',
        for (final (line, problem) in _problems) 'Line $line: $problem',
      ],
      _pictures,
    );
  }

  /// The lines above the first form.
  void _about(String row) {
    final at = row.indexOf(':');
    final name = at < 0 ? row : row.substring(0, at).trim().toLowerCase();
    final value = at < 0 ? '' : row.substring(at + 1).trim();
    switch (name) {
      case 'season':
        final year = int.tryParse(value);
        if (year == null || year < 2020 || year > 2100) {
          throw _Mistake('"$value" is not a season.');
        }
        _season = year;
      case 'game':
        _game = value;
      case 'program':
        if (value != 'frc' && value != 'ftc') {
          throw _Mistake('"$value" is not frc or ftc.');
        }
        _program = value;
      case 'timing':
        final parts = <String, dynamic>{};
        for (final part in value.split(',')) {
          final words = part.trim().split(RegExp(r'\s+'));
          final seconds = words.length == 2 ? int.tryParse(words[1]) : null;
          if (seconds == null ||
              !const ['auto', 'pause', 'teleop', 'endgame']
                  .contains(words[0])) {
            throw const _Mistake('Write: timing: auto 20, pause 3, '
                'teleop 140, endgame 30');
          }
          parts[words[0]] = seconds;
        }
        _timing = FormTiming.fromJson(parts);
      default:
        throw _Mistake('"$name" is not season, game, program or timing.');
    }
  }

  List<FormQuestion> _build(List<_Raw> raws) {
    final byKey = <String, FormQuestion>{};
    // Also those with a mistake: a question that waits for one of them is not
    // a second mistake.
    final keys = <String>{};
    final good = <(_Raw, FormQuestion)>[];
    for (final raw in raws) {
      _try(raw.line, () {
        final key = raw.parts.first;
        if (!RegExp(r'^[A-Za-z]\w*$').hasMatch(key)) {
          throw _Mistake('"$key" is not a key: use English letters and '
              'numbers, without spaces.');
        }
        if (!keys.add(key)) throw _Mistake('The key "$key" is there twice.');
        final q = byKey[key] = _question(raw);
        good.add((raw, q));
      });
    }
    for (final (raw, q) in good) {
      _try(raw.line, () => _checkLinks(q, keys, byKey));
    }
    return [for (final (_, q) in good) q];
  }

  /// The other questions this one is about.
  static void _checkLinks(
      FormQuestion q, Set<String> keys, Map<String, FormQuestion> byKey) {
    for (final when in [q.when, q.autoWhen].nonNulls) {
      if (!keys.contains(when.key)) {
        throw _Mistake('It waits for "${when.key}", and there is no such '
            'question.');
      }
      final answer = when.equals ?? when.not, parent = byKey[when.key];
      if (answer == null || parent == null) continue;
      final known = switch (parent.kind) {
        QuestionKind.yesNo => const ['Yes', 'No'],
        QuestionKind.choice ||
        QuestionKind.field =>
          [for (final o in parent.options) o.value],
        _ => null,
      };
      if (known != null && !known.contains(answer)) {
        throw _Mistake('"${when.key}" has no answer "$answer".');
      }
    }
    if (q.outOf.isNotEmpty && !keys.contains(q.outOf)) {
      throw _Mistake('The share is of "${q.outOf}", and there is no such '
          'question.');
    }
  }

  FormQuestion _question(_Raw raw) {
    final key = raw.parts[0], kindName = raw.parts[1];
    final kind = QuestionKind.values
            .where((k) => k.name.toLowerCase() == kindName.toLowerCase())
            .firstOrNull ??
        (throw _Mistake('"$kindName" is not a kind of question. Use: '
            '${QuestionKind.values.map((k) => k.name).join(', ')}.'));
    final label = _text(raw.parts.sublist(2));
    final words = _words(raw.parts.elementAtOrNull(4) ?? '', const {
      'split', 'data', 'optional', 'steps', 'points', 'auto', 'about', //
      'when', 'autowhen', 'period', 'lines', 'image', 'size', 'robot',
    });

    var hint = FormText.empty, zero = FormText.empty, rate = FormText.empty;
    var outOf = '';
    final answers = <(int, List<String>)>[];
    for (final (line, row) in raw.under) {
      _try(line, () {
        if (row.startsWith('-')) {
          answers.add((line, _parts(row.substring(1))));
          return;
        }
        final parts = _parts(row.substring(5));
        switch (row.substring(0, 5)) {
          case 'hint:':
            hint = _text(parts);
          case 'zero:':
            zero = _text(parts);
          default:
            rate = _text(parts);
            outOf = _words(
                    parts.elementAtOrNull(2) ?? '', const {'of'})['of'] ??
                (throw const _Mistake('Write what it is a share of: '
                    '"rate: Accuracy | דיוק | of=shot".'));
        }
      });
    }

    final levels = <FormText>[];
    final options = <FormOption>[];
    for (final (line, parts) in answers) {
      _try(line, () {
        final text = _text(parts);
        if (kind == QuestionKind.rating) {
          levels.add(text);
          return;
        }
        if (options.any((o) => o.value == text.en)) {
          throw _Mistake('The answer "${text.en}" is there twice.');
        }
        final more = _words(parts.elementAtOrNull(2) ?? '',
            const {'none', 'points', 'area'});
        options.add(FormOption(
          text.en,
          label: text,
          points: _number(more, 'points') ?? 0,
          none: more.containsKey('none'),
          area: more.containsKey('area') ? _numbers(more, 'area', 4) : null,
        ));
      });
    }
    switch (kind) {
      case QuestionKind.choice || QuestionKind.multi:
        if (answers.length < 2) {
          throw const _Mistake('Write at least two answers under it.');
        }
      case QuestionKind.rating:
        if (answers.isNotEmpty && answers.length != 5) {
          throw const _Mistake('Write what all five levels mean, or none.');
        }
      case QuestionKind.field:
        if (answers.isEmpty) {
          throw const _Mistake('Write at least one place under it.');
        }
      default:
        break;
    }

    final image = words['image'] ?? '';
    if (image.isEmpty &&
        (kind == QuestionKind.field || kind == QuestionKind.robot)) {
      _pictures.add('Line ${raw.line}: "${label.en}" has no picture yet.');
    }
    final size = image.isEmpty
        ? const [0.0, 0.0]
        : _numbers(words, 'size', 2, between: 'x');
    final period = words['period'];
    if (period != null && period != autoPeriod && period != teleopPeriod) {
      throw const _Mistake('period= is auto or teleop.');
    }
    final about = words['about'];
    final topic = QuestionTopic.of(about);
    if (about != null && topic == null) {
      throw _Mistake('about=$about does not exist. Use: '
          '${QuestionTopic.values.map((t) => t.name).join(', ')}.');
    }
    return FormQuestion(
      key: key,
      kind: kind,
      stage: raw.stage,
      label: label,
      hint: hint,
      steps: words.containsKey('steps')
          ? [for (final n in _numbers(words, 'steps', null)) n.toInt()]
          : const [1],
      split: words.containsKey('split'),
      period: period,
      points: _number(words, 'points') ?? 0,
      autoPoints: _number(words, 'auto'),
      levels: levels,
      zero: zero,
      options: options,
      image: image,
      imageWidth: size[0],
      imageHeight: size[1],
      lines: _number(words, 'lines')?.toInt() ?? 1,
      when: _condition(words['when']),
      autoWhen: _condition(words['autowhen']),
      robot: _number(words, 'robot') ?? 0,
      outOf: outOf,
      rate: rate,
      data: words.containsKey('data'),
      topic: topic,
      optional: words.containsKey('optional'),
    );
  }

  static List<String> _parts(String row) =>
      [for (final p in row.split('|')) p.trim()];

  /// English | Hebrew.
  static FormText _text(List<String> parts) {
    final en = parts.firstOrNull ?? '', he = parts.elementAtOrNull(1) ?? '';
    if (en.isEmpty) throw const _Mistake('The English text is missing.');
    if (he.isEmpty) {
      throw _Mistake('"$en" has no Hebrew. If it is the same word, write =');
    }
    return FormText(en, he == '=' ? '' : he);
  }

  /// `data points=3 when="climb:Did not climb"`.
  static Map<String, String> _words(String text, Set<String> known) {
    final words = <String, String>{};
    for (final m in RegExp(r'([^\s="]+)="([^"]*)"|(\S+)').allMatches(text)) {
      final plain = m.group(3);
      final String name, value;
      if (plain == null) {
        name = m.group(1)!.toLowerCase();
        value = m.group(2)!;
      } else {
        final at = plain.indexOf('=');
        name = (at < 0 ? plain : plain.substring(0, at)).toLowerCase();
        value = at < 0 ? '' : plain.substring(at + 1);
      }
      if (!known.contains(name)) {
        throw _Mistake('"$name" is not a word for this line. Use: '
            '${known.join(', ')}.');
      }
      words[name] = value;
    }
    return words;
  }

  static double? _number(Map<String, String> words, String name) {
    final text = words[name];
    if (text == null) return null;
    return double.tryParse(text) ??
        (throw _Mistake('$name= needs a number, not "$text".'));
  }

  static List<double> _numbers(
      Map<String, String> words, String name, int? count,
      {String between = ','}) {
    final numbers = [
      for (final n in (words[name] ?? '').split(between)) double.tryParse(n),
    ];
    if (numbers.contains(null) || (count != null && numbers.length != count)) {
      throw _Mistake('$name= needs ${count == null ? 'numbers' : '$count '
          'numbers'} with "$between" between them.');
    }
    return numbers.cast<double>();
  }

  /// `climb:Low` (this answer), `climb!Low` (any other), `climb` (any).
  static FormCondition? _condition(String? text) {
    if (text == null) return null;
    final m = RegExp(r'^(\w+)(?:([:!])(.+))?$').firstMatch(text);
    if (m == null) {
      throw const _Mistake('Write: when=key:answer, or when="key:an answer".');
    }
    return FormCondition(
      m.group(1)!,
      equals: m.group(2) == ':' ? m.group(3) : null,
      not: m.group(2) == '!' ? m.group(3) : null,
    );
  }
}
