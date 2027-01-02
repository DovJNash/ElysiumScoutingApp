import 'dart:convert';
import 'dart:math';

import '../services/game_words.dart';
import '../services/locale_service.dart';
import 'robot_spot.dart';

/// V2.3: the questions of a form live in a form file (JSON), not in the
/// code. The files of the 2026 game come with the app (assets/forms); an
/// admin publishes newer versions, and the files of new games, from inside
/// the app.
enum FormKind {
  match('match', 'Match form'),
  superScouting('super', 'Super Scouting'),
  pit('pit', 'Pit Scouting');

  /// The name in form files and in the database.
  final String id;
  final String title;
  const FormKind(this.id, this.title);

  static FormKind? of(String id) => values.where((k) => k.id == id).firstOrNull;
}

/// How a question is answered.
enum QuestionKind {
  counter('Counter', 'Big buttons that count up'),
  yesNo('Yes or no', 'Two buttons'),
  rating('Rating', 'From 1 to 5'),
  choice('One answer', 'Choose one from a list'),
  multi('Several answers', 'Choose as many as fit'),
  field('Place on the field', 'Tap a place on a picture'),

  /// V3: a box that is dragged to where the robot starts ([RobotSpot]).
  robot('Starting position', 'Drag the robot on a picture'),
  number('Number', 'Type a number'),
  text('Text', 'Write in your own words');

  final String title;
  final String help;
  const QuestionKind(this.title, this.help);

  static QuestionKind? of(String name) =>
      values.where((k) => k.name == name).firstOrNull;
}

/// When a match question is asked.
enum FormStage {
  before('Before the match'),
  during('During the match'),
  after('After the match');

  final String title;
  const FormStage(this.title);

  static FormStage of(String? name) =>
      values.where((s) => s.name == name).firstOrNull ?? FormStage.after;
}

/// What an answer is about, for the screens that work with every game (the
/// match plan needs to know which question is the climb).
enum QuestionTopic {
  scoring('Scoring'),
  delivery('Delivery'),
  autoClimb('Climb in AUTO'),
  climb('Climb'),
  defense('Playing defense'),
  handling('Handling defense'),
  driving('Driving'),
  collect('Collecting'),
  notes('Notes');

  final String title;
  const QuestionTopic(this.title);

  static QuestionTopic? of(String? name) =>
      values.where((t) => t.name == name).firstOrNull;
}

/// The periods a counter can be split into.
const String autoPeriod = 'auto';
const String teleopPeriod = 'teleop';

/// A text in English and Hebrew. A person who writes a question fills in at
/// least one of them; the other language then shows that one.
class FormText {
  final String en;
  final String he;
  const FormText(this.en, [this.he = '']);

  static const empty = FormText('');

  bool get isEmpty => en.trim().isEmpty && he.trim().isEmpty;

  String get shown {
    final locale = LocaleService.instance;
    if (locale.isHebrew) {
      return withAuto(he.trim().isNotEmpty ? he : locale.text(en));
    }
    return withAuto(en.trim().isNotEmpty ? en : he);
  }

  Map<String, dynamic> toJson() => {
        if (en.isNotEmpty) 'en': en,
        if (he.isNotEmpty) 'he': he,
      };

  static FormText fromJson(Object? json) => switch (json) {
        Map m => FormText('${m['en'] ?? ''}', '${m['he'] ?? ''}'),
        String s => FormText(s),
        _ => FormText.empty,
      };

  @override
  bool operator ==(Object other) =>
      other is FormText && other.en == en && other.he == he;

  @override
  int get hashCode => Object.hash(en, he);
}

/// One answer of a choice, or one place on the field picture.
class FormOption {
  /// What is saved in the form. It never changes, so renaming an answer
  /// keeps the forms that were already sent.
  final String value;
  final FormText label;
  final double points;

  /// "None of these" (did not climb, did not collect).
  final bool none;

  /// The place on the picture: left, top, right, bottom in its pixels.
  final List<double>? area;

  const FormOption(
    this.value, {
    this.label = FormText.empty,
    this.points = 0,
    this.none = false,
    this.area,
  });

  String get shown =>
      label.isEmpty ? LocaleService.instance.text(value) : label.shown;

  FormOption copyWith({
    FormText? label,
    double? points,
    bool? none,
    List<double>? area,
  }) =>
      FormOption(
        value,
        label: label ?? this.label,
        points: points ?? this.points,
        none: none ?? this.none,
        area: area ?? this.area,
      );

  Map<String, dynamic> toJson() => {
        'value': value,
        ...label.toJson(),
        if (points != 0) 'points': _number(points),
        if (none) 'none': true,
        if (area != null) 'area': [for (final v in area!) _number(v)],
      };

  static FormOption fromJson(Object? json) {
    if (json is! Map) return FormOption('$json');
    final value = '${json['value'] ?? json['en'] ?? json['he'] ?? ''}';
    final en = '${json['en'] ?? ''}', he = '${json['he'] ?? ''}';
    final area = json['area'];
    return FormOption(
      value,
      // Only Hebrew given: the value is the English text.
      label: FormText(en.isEmpty && he.isNotEmpty ? value : en, he),
      points: _double(json['points']),
      none: json['none'] == true,
      area: area is List && area.length == 4
          ? [for (final v in area) _double(v)]
          : null,
    );
  }
}

/// Ask a question only after a certain answer to another one.
class FormCondition {
  final String key;

  /// Only when the answer is this one...
  final String? equals;

  /// ...or only when it is not this one. Neither: after any answer.
  final String? not;
  const FormCondition(this.key, {this.equals, this.not});

  bool matches(FormAnswers answers) {
    final text = answers.textOf(key);
    if (not != null) return text != not;
    if (equals != null) return text == equals;
    return text.isNotEmpty;
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        if (equals != null) 'is': equals,
        if (not != null) 'not': not,
      };

  static FormCondition? fromJson(Object? json) =>
      json is! Map || '${json['key'] ?? ''}'.isEmpty
          ? null
          : FormCondition(
              '${json['key']}',
              equals: json['is']?.toString(),
              not: json['not']?.toString(),
            );
}

class FormQuestion {
  /// Never changes and is never used again for another question, so the
  /// answers of every version can be compared.
  final String key;
  final QuestionKind kind;
  final FormStage stage;
  final FormText label;
  final FormText hint;

  /// Counter: what each button adds.
  final List<int> steps;

  /// Counter: Autonomous and Teleop are counted apart (the match timer
  /// decides which one a tap belongs to).
  final bool split;

  /// A question on the match screen that shows only in this period.
  final String? period;

  /// Points for each one counted, or for "yes". [autoPoints] is for the
  /// Autonomous part of a split counter (null: the same).
  final double points;
  final double? autoPoints;

  /// Rating: what each level means, and an answer below 1 ("Did not play
  /// defense").
  final List<FormText> levels;
  final FormText zero;

  final List<FormOption> options;

  /// Field: the picture ('asset:...' in the app, or the id of an uploaded
  /// one) and its size in pixels.
  final String image;
  final double imageWidth;
  final double imageHeight;

  /// Text: how many lines the box starts with.
  final int lines;
  final FormCondition? when;

  /// The same for the Autonomous part of a split counter (null: [when]).
  final FormCondition? autoWhen;

  /// Robot: how wide the box is, in pixels of the picture.
  final double robot;

  /// Counter: part of another counter, for example scored out of shot. The
  /// Data page then also shows the share, called [rate].
  final String outOf;
  final FormText rate;

  /// A number of the Data page.
  final bool data;
  final QuestionTopic? topic;

  /// A Leader may leave the question out for their own team.
  final bool optional;

  /// Added by the team's own Leader; other teams do not have it.
  final bool extra;

  const FormQuestion({
    required this.key,
    required this.kind,
    this.stage = FormStage.after,
    this.label = FormText.empty,
    this.hint = FormText.empty,
    this.steps = const [1],
    this.split = false,
    this.period,
    this.points = 0,
    this.autoPoints,
    this.levels = const [],
    this.zero = FormText.empty,
    this.options = const [],
    this.image = '',
    this.imageWidth = 0,
    this.imageHeight = 0,
    this.lines = 1,
    this.when,
    this.autoWhen,
    this.robot = 0,
    this.outOf = '',
    this.rate = FormText.empty,
    this.data = false,
    this.topic,
    this.optional = false,
    this.extra = false,
  });

  String get title => label.shown;

  /// Whether the question gives points at all.
  bool get scores =>
      points != 0 ||
      (autoPoints ?? 0) != 0 ||
      options.any((o) => o.points != 0);

  FormOption? option(String value) =>
      options.where((o) => o.value == value).firstOrNull;

  /// Whether the robot did what the question is about (climbed, played
  /// defense). null: not seen, or not a question like that.
  bool? did(FormAnswers answers) {
    if (!answers.has(key)) return null;
    return switch (kind) {
      QuestionKind.yesNo => answers.yes(key),
      QuestionKind.counter ||
      QuestionKind.number =>
        (answers.count(key) ?? 0) > 0,
      QuestionKind.rating =>
        zero.isEmpty ? null : (answers.count(key) ?? 0) != 0,
      QuestionKind.choice => options.any((o) => o.none)
          ? !(option(answers.textOf(key))?.none ?? false)
          : null,
      _ => null,
    };
  }

  FormQuestion copyWith({
    QuestionKind? kind,
    FormStage? stage,
    FormText? label,
    FormText? hint,
    List<int>? steps,
    bool? split,
    String? Function()? period,
    double? points,
    double? Function()? autoPoints,
    List<FormText>? levels,
    FormText? zero,
    List<FormOption>? options,
    String? image,
    double? imageWidth,
    double? imageHeight,
    int? lines,
    FormCondition? Function()? when,
    bool? data,
    QuestionTopic? Function()? topic,
    bool? optional,
    bool? extra,
  }) =>
      FormQuestion(
        key: key,
        kind: kind ?? this.kind,
        stage: stage ?? this.stage,
        label: label ?? this.label,
        hint: hint ?? this.hint,
        steps: steps ?? this.steps,
        split: split ?? this.split,
        period: period == null ? this.period : period(),
        points: points ?? this.points,
        autoPoints: autoPoints == null ? this.autoPoints : autoPoints(),
        levels: levels ?? this.levels,
        zero: zero ?? this.zero,
        options: options ?? this.options,
        image: image ?? this.image,
        imageWidth: imageWidth ?? this.imageWidth,
        imageHeight: imageHeight ?? this.imageHeight,
        lines: lines ?? this.lines,
        when: when == null ? this.when : when(),
        autoWhen: autoWhen,
        robot: robot,
        outOf: outOf,
        rate: rate,
        data: data ?? this.data,
        topic: topic == null ? this.topic : topic(),
        optional: optional ?? this.optional,
        extra: extra ?? this.extra,
      );

  Map<String, dynamic> toJson() => {
        'key': key,
        'stage': stage.name,
        'kind': kind.name,
        ...label.toJson(),
        if (!hint.isEmpty) 'hint': hint.toJson(),
        if (kind == QuestionKind.counter) 'steps': steps,
        if (split) 'split': true,
        if (period != null) 'period': period,
        if (points != 0) 'points': _number(points),
        if (autoPoints != null) 'autoPoints': _number(autoPoints!),
        if (levels.isNotEmpty) 'levels': [for (final l in levels) l.toJson()],
        if (!zero.isEmpty) 'zero': zero.toJson(),
        if (options.isNotEmpty)
          'options': [for (final o in options) o.toJson()],
        if (image.isNotEmpty) ...{
          'image': image,
          'imageSize': [_number(imageWidth), _number(imageHeight)],
        },
        if (kind == QuestionKind.text) 'lines': lines,
        if (when != null) 'when': when!.toJson(),
        if (autoWhen != null) 'autoWhen': autoWhen!.toJson(),
        if (robot > 0) 'robot': _number(robot),
        if (outOf.isNotEmpty) 'rate': {'of': outOf, ...rate.toJson()},
        if (data) 'data': true,
        if (topic != null) 'about': topic!.name,
        if (optional) 'optional': true,
      };

  /// null for a question this version of the app cannot show (a kind that
  /// did not exist yet): the rest of the form still works.
  static FormQuestion? fromJson(Object? json, {bool extra = false}) {
    if (json is! Map) return null;
    final key = '${json['key'] ?? ''}';
    final kind = QuestionKind.of('${json['kind'] ?? ''}');
    if (key.isEmpty || kind == null) return null;
    List<Object?> list(String k) => json[k] is List ? json[k] as List : [];
    final size = list('imageSize');
    final steps = [
      for (final s in list('steps'))
        if (_double(s) >= 1) _double(s).toInt(),
    ];
    return FormQuestion(
      key: key,
      kind: kind,
      stage: FormStage.of(json['stage']?.toString()),
      label: FormText.fromJson(json),
      hint: FormText.fromJson(json['hint']),
      steps: steps.isEmpty ? const [1] : steps,
      split: json['split'] == true,
      period: json['period']?.toString(),
      points: _double(json['points']),
      autoPoints:
          json['autoPoints'] == null ? null : _double(json['autoPoints']),
      levels: [for (final l in list('levels')) FormText.fromJson(l)],
      zero: FormText.fromJson(json['zero']),
      options: [for (final o in list('options')) FormOption.fromJson(o)],
      image: '${json['image'] ?? ''}',
      imageWidth: size.length == 2 ? _double(size[0]) : 0,
      imageHeight: size.length == 2 ? _double(size[1]) : 0,
      lines: json['lines'] == null ? 1 : _double(json['lines']).toInt(),
      when: FormCondition.fromJson(json['when']),
      autoWhen: FormCondition.fromJson(json['autoWhen']),
      robot: _double(json['robot']),
      outOf: json['rate'] is Map ? '${(json['rate'] as Map)['of'] ?? ''}' : '',
      rate: json['rate'] is Map
          ? FormText.fromJson(json['rate'])
          : FormText.empty,
      data: json['data'] == true,
      topic: QuestionTopic.of(json['about']?.toString()),
      optional: json['optional'] == true,
      extra: extra,
    );
  }
}

/// The length of the match, in seconds. The Endgame is the last part of
/// Teleop.
class FormTiming {
  final int auto;
  final int teleop;
  final int endgame;

  /// Between Autonomous and Teleop.
  final int pause;
  const FormTiming({
    this.auto = 20,
    this.teleop = 140,
    this.endgame = 30,
    this.pause = 3,
  });

  int get total => auto + pause + teleop;

  Map<String, dynamic> toJson() => {
        'auto': auto,
        'pause': pause,
        'teleop': teleop,
        'endgame': endgame,
      };

  static FormTiming fromJson(Object? json) {
    if (json is! Map) return const FormTiming();
    int v(String k, int d) => json[k] is num ? (json[k] as num).toInt() : d;
    return FormTiming(
      auto: v('auto', 20),
      teleop: v('teleop', 140),
      endgame: v('endgame', 30),
      pause: v('pause', 3),
    );
  }
}

/// How a number of the data is written.
enum NumberStyle { amount, share, rating }

/// One number the data keeps about a robot: an answer that can be averaged.
class FormNumber {
  /// 'climb', or 'shot.auto' for one part of a split counter.
  final String id;
  final FormQuestion question;
  final String? period;
  final NumberStyle style;

  /// The share of [FormQuestion.outOf], not the count itself.
  final bool isRate;
  const FormNumber(this.id, this.question, this.style,
      {this.period, this.isRate = false});

  String get label => isRate
      ? question.rate.shown
      : period == null
          ? question.title
          : '${question.title} · ${LocaleService.instance.text(period == autoPeriod ? 'AUTO' : 'Teleop')}';

  /// null: the scout did not see it, or it says nothing about the robot
  /// (how well it defended, when it did not play defense).
  double? of(FormAnswers answers) {
    final q = question;
    if (!answers.has(q.key)) return null;
    if (isRate) {
      // Nothing shot: that says nothing about how well it shoots.
      final all = answers.count(q.outOf) ?? 0;
      return all == 0 ? null : min(1, (answers.count(q.key) ?? 0) / all);
    }
    switch (q.kind) {
      case QuestionKind.counter:
      case QuestionKind.number:
        return answers.count(q.key, period)?.toDouble();
      case QuestionKind.yesNo:
        final yes = answers.yes(q.key);
        return yes == null ? null : (yes ? 1 : 0);
      case QuestionKind.rating:
        final level = answers.count(q.key);
        return level == null || level < 1 ? null : level.toDouble();
      case QuestionKind.choice:
        final picked = q.option(answers.textOf(q.key));
        return picked == null ? null : (picked.none ? 0 : 1);
      case QuestionKind.multi:
      case QuestionKind.field:
      case QuestionKind.robot:
      case QuestionKind.text:
        return null;
    }
  }
}

/// A form of one game, in one version.
class FormFile {
  final String program;
  final int season;
  final FormKind kind;

  /// 0 = the shared form of every team, otherwise one team's own questions.
  final int team;
  final int version;

  /// The name of the game ("REBUILT").
  final String game;
  final FormTiming timing;
  final List<FormQuestion> questions;

  /// Who published it and when ('' for the files that come with the app).
  final String publishedBy;
  final String publishedAt;

  const FormFile({
    this.program = 'frc',
    required this.season,
    required this.kind,
    this.team = 0,
    required this.version,
    this.game = '',
    this.timing = const FormTiming(),
    required this.questions,
    this.publishedBy = '',
    this.publishedAt = '',
  });

  /// 'frc-2026-match-v3', or 'frc-2026-match-t1937-v2' for a team's own
  /// questions. Every submitted form remembers it.
  String get ref => refOf(program, season, kind, team, version);

  static String refOf(
          String program, int season, FormKind kind, int team, int version) =>
      '$program-$season-${kind.id}${team == 0 ? '' : '-t$team'}-v$version';

  FormQuestion? question(String key) =>
      questions.where((q) => q.key == key).firstOrNull;

  FormQuestion? about(QuestionTopic topic) =>
      questions.where((q) => q.topic == topic).firstOrNull;

  /// The numbers the Data page can show, in the order of the form.
  List<FormNumber> get numbers => [
        for (final q in questions)
          if (q.data) ...[
            ...switch (q.kind) {
              QuestionKind.counter when q.split => [
                  FormNumber('${q.key}.$autoPeriod', q, NumberStyle.amount,
                      period: autoPeriod),
                  FormNumber('${q.key}.$teleopPeriod', q, NumberStyle.amount,
                      period: teleopPeriod),
                ],
              QuestionKind.counter || QuestionKind.number => [
                  FormNumber(q.key, q, NumberStyle.amount)
                ],
              QuestionKind.yesNo => [FormNumber(q.key, q, NumberStyle.share)],
              QuestionKind.rating => [FormNumber(q.key, q, NumberStyle.rating)],
              // Without a "none" answer there is nothing to count.
              QuestionKind.choice when q.options.any((o) => o.none) => [
                  FormNumber(q.key, q, NumberStyle.share)
                ],
              _ => const <FormNumber>[],
            },
            if (q.outOf.isNotEmpty)
              FormNumber('${q.key}.rate', q, NumberStyle.share, isRate: true),
          ],
      ];

  /// The points each scoring question gave (null: not seen).
  Map<String, double?> pointParts(FormAnswers answers) => {
        for (final q in questions)
          if (q.scores)
            q.key: q.key == 'tips' && _isBiobuzz
                ? _tipPoints(q, answers)
                : _points(q, answers),
      };

  /// The FTC match form of 2026/27.
  bool get _isBiobuzz =>
      program == 'ftc' && season == 2026 && kind == FormKind.match;

  /// About how many balls tip the Hive once. Measured at the first meets of
  /// 2026/27 on alliances with both robots scouted: 69 balls for 8 tips, 46
  /// for 6. The manual gives no number.
  static const ballsPerTip = 8;

  /// Scouts count the tips of the whole alliance, but a robot earns them only
  /// with the balls it launches into the Hive (section 10.5.1 of the manual).
  /// So a robot gets the part its own balls can have made (V3.1.2): one that
  /// scored nothing gets nothing for the tips of its partner.
  static double? _tipPoints(FormQuestion q, FormAnswers answers) {
    final all = _points(q, answers);
    const balls = ['pollenScored', 'nectarScored'];
    if (all == null || !balls.any(answers.has)) return null;
    // Balls nobody saw could have made the tips too.
    if (balls.any(answers.unseen.contains)) return null;
    final scored = [
      for (final key in balls)
        for (final period in const [autoPeriod, teleopPeriod])
          answers.count(key, period) ?? 0,
    ].fold<num>(0, (sum, n) => sum + n);
    return min(all, scored / ballsPerTip * q.points);
  }

  static double? _points(FormQuestion q, FormAnswers answers) {
    if (!answers.has(q.key)) return null;
    switch (q.kind) {
      case QuestionKind.counter:
        if (!q.split) {
          final n = answers.count(q.key);
          return n == null ? null : n * q.points;
        }
        return (answers.count(q.key, autoPeriod) ?? 0) *
                (q.autoPoints ?? q.points) +
            (answers.count(q.key, teleopPeriod) ?? 0) * q.points;
      case QuestionKind.number:
        final n = answers.count(q.key);
        return n == null ? null : n * q.points;
      case QuestionKind.yesNo:
        final yes = answers.yes(q.key);
        return yes == null ? null : (yes ? q.points : 0);
      case QuestionKind.choice:
      case QuestionKind.field:
        return q.option(answers.textOf(q.key))?.points;
      case QuestionKind.multi:
        return answers.list(q.key).fold<double>(
            0, (sum, value) => sum + (q.option(value)?.points ?? 0));
      case QuestionKind.rating:
      case QuestionKind.robot:
      case QuestionKind.text:
        return null;
    }
  }

  FormFile copyWith({
    int? season,
    int? version,
    int? team,
    String? game,
    FormTiming? timing,
    List<FormQuestion>? questions,
  }) =>
      FormFile(
        program: program,
        season: season ?? this.season,
        kind: kind,
        team: team ?? this.team,
        version: version ?? this.version,
        game: game ?? this.game,
        timing: timing ?? this.timing,
        questions: questions ?? this.questions,
        publishedBy: publishedBy,
        publishedAt: publishedAt,
      );

  Map<String, dynamic> toJson() => {
        'format': 1,
        'program': program,
        'season': season,
        'kind': kind.id,
        if (team != 0) 'team': team,
        'version': version,
        if (game.isNotEmpty) 'game': game,
        if (kind == FormKind.match && team == 0) 'timing': timing.toJson(),
        'questions': [for (final q in questions) q.toJson()],
        if (publishedBy.isNotEmpty) 'publishedBy': publishedBy,
        if (publishedAt.isNotEmpty) 'publishedAt': publishedAt,
      };

  String encode() => json.encode(toJson());

  static FormFile? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = FormKind.of('${json['kind'] ?? ''}');
    final season = json['season'], version = json['version'];
    if (kind == null || season is! num || version is! num) return null;
    final team = json['team'] is num ? (json['team'] as num).toInt() : 0;
    final keys = <String>{};
    return FormFile(
      program: '${json['program'] ?? 'frc'}',
      season: season.toInt(),
      kind: kind,
      team: team,
      version: version.toInt(),
      game: '${json['game'] ?? ''}',
      timing: FormTiming.fromJson(json['timing']),
      questions: [
        for (final raw
            in json['questions'] is List ? json['questions'] as List : const [])
          if (FormQuestion.fromJson(raw, extra: team != 0) case final q?)
            if (keys.add(q.key)) q,
      ],
      publishedBy: '${json['publishedBy'] ?? ''}',
      publishedAt: '${json['publishedAt'] ?? ''}',
    );
  }

  static FormFile? tryDecode(String raw) {
    try {
      return fromJson(json.decode(raw));
    } catch (_) {
      return null;
    }
  }
}

/// The answers of one filled-in form. A question that is not here was left
/// empty; "Didn't see" is an answer of its own. Neither changes an average.
class FormAnswers {
  final Map<String, Object> values;
  final Set<String> unseen;

  /// V3.2: questions of the form that this team did not ask when it was sent.
  final Set<String> leftOut;

  FormAnswers(
      [Map<String, Object>? values, Set<String>? unseen, Set<String>? leftOut])
      : values = values ?? {},
        unseen = unseen ?? {},
        leftOut = leftOut ?? {};

  FormAnswers copy() => FormAnswers(
        {
          for (final e in values.entries)
            e.key: switch (e.value) {
              Map m => Map<String, Object>.from(m),
              List l => List<String>.from(l),
              final v => v,
            },
        },
        {...unseen},
        {...leftOut},
      );

  /// A real answer (not empty and not "Didn't see").
  bool has(String key) => switch (values[key]) {
        null => false,
        String s => s.trim().isNotEmpty,
        List l => l.isNotEmpty,
        _ => true,
      };

  bool isUnseen(String key) => unseen.contains(key);

  /// Answered, or marked as not seen.
  bool isDone(String key) => has(key) || isUnseen(key);

  void set(String key, Object? value) {
    unseen.remove(key);
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  void setUnseen(String key, bool on) {
    if (on) {
      values.remove(key);
      unseen.add(key);
    } else {
      unseen.remove(key);
    }
  }

  /// A counter, number or rating. Without [period]: both parts together.
  /// A count from before the question was split says nothing about
  /// Autonomous: all of it goes to Teleop, so no part counts twice.
  int? count(String key, [String? period]) {
    final value = values[key];
    if (value is num) return period == autoPeriod ? null : value.toInt();
    if (value is Map) {
      if (period != null) return (value[period] as num?)?.toInt() ?? 0;
      return value.values.fold<int>(0, (sum, v) => sum + (v as num).toInt());
    }
    return null;
  }

  /// Sets one part of a split counter (or the whole of a normal one).
  void setCount(String key, int count, [String? period]) {
    final value = count < 0 ? 0 : count;
    if (period == null) return set(key, value);
    final old = values[key];
    set(key, <String, Object>{
      autoPeriod: 0,
      teleopPeriod: old is num ? old.toInt() : 0,
      if (old is Map) ...Map<String, Object>.from(old),
      period: value,
    });
  }

  bool? yes(String key) => values[key] is bool ? values[key] as bool : null;

  List<String> list(String key) => switch (values[key]) {
        List l => [for (final v in l) '$v'],
        String s when s.isNotEmpty => [s],
        _ => const [],
      };

  /// The answer as plain text ('' when there is none). Yes / No for a yes or
  /// no question, whatever the language.
  String textOf(String key) => switch (values[key]) {
        null => '',
        bool b => b ? 'Yes' : 'No',
        List l => l.join(', '),
        Map _ => '${count(key)}',
        final v => '$v',
      };

  /// The answer as it is shown to a person ("Didn't see", "" for empty).
  String shown(FormQuestion q) {
    final t = LocaleService.instance.text;
    if (isUnseen(q.key)) return t("Didn't see");
    if (!has(q.key)) return '';
    switch (q.kind) {
      case QuestionKind.counter:
        return q.split && values[q.key] is Map
            ? '${t('AUTO')} ${count(q.key, autoPeriod)} · '
                '${t('Teleop')} ${count(q.key, teleopPeriod)}'
            : '${count(q.key)}';
      case QuestionKind.number:
        return '${count(q.key)}';
      case QuestionKind.yesNo:
        return t(textOf(q.key));
      case QuestionKind.rating:
        final level = count(q.key) ?? 0;
        if (level < 1) return q.zero.isEmpty ? t('No') : q.zero.shown;
        final meaning =
            level <= q.levels.length ? q.levels[level - 1].shown : '';
        return meaning.isEmpty ? '$level/5' : '$level/5: $meaning';
      case QuestionKind.choice:
      case QuestionKind.field:
        final value = textOf(q.key);
        return q.option(value)?.shown ?? t(value);
      case QuestionKind.multi:
        return [
          for (final v in list(q.key)) q.option(v)?.shown ?? t(v),
        ].join(', ');
      case QuestionKind.robot:
        final spot = RobotSpot.parse(textOf(q.key));
        return spot == null ? '' : t(spot.wall);
      case QuestionKind.text:
        return textOf(q.key).trim();
    }
  }

  String encode() => json.encode({
        'answers': values,
        if (unseen.isNotEmpty) 'unseen': unseen.toList()..sort(),
        if (leftOut.isNotEmpty) 'leftOut': leftOut.toList()..sort(),
      });

  static FormAnswers? tryDecode(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final m = json.decode(raw);
      if (m is! Map || m['answers'] is! Map) return null;
      return FormAnswers(
        {
          for (final e in (m['answers'] as Map).entries)
            if (e.value != null) '${e.key}': e.value as Object,
        },
        {
          for (final k in m['unseen'] is List ? m['unseen'] as List : const [])
            '$k',
        },
        {
          for (final k
              in m['leftOut'] is List ? m['leftOut'] as List : const [])
            '$k',
        },
      );
    } catch (_) {
      return null;
    }
  }
}

double _double(Object? v) => switch (v) {
      num n => n.toDouble(),
      String s => double.tryParse(s) ?? 0,
      _ => 0,
    };

/// 15.0 -> 15, 2.5 -> 2.5 (form files stay easy to read).
num _number(double v) => v == v.roundToDouble() ? v.toInt() : v;
