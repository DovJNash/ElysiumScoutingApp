import 'dart:math';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../models/form_file.dart';
import '../services/form_library.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'auto_direction_text_field.dart';
import 'entry_detail_dialog.dart';
import 'field_places_page.dart';
import 'localized_text.dart';
import 'question_form.dart';
import 'question_view.dart';

/// What the editor gives back: the question as it is now, or null when it
/// was removed from the form.
class QuestionEdit {
  final FormQuestion? question;
  const QuestionEdit(this.question);
}

/// A key no question ever had: 'q_ab12cd', or 't1937_ab12cd' for a team's
/// own question.
String newQuestionKey({int team = 0}) {
  const letters = 'abcdefghijkmnpqrstuvwxyz23456789';
  final random = Random.secure();
  final tail = [
    for (var i = 0; i < 6; i++) letters[random.nextInt(letters.length)],
  ].join();
  return team == 0 ? 'q_$tail' : 't${team}_$tail';
}

/// V3.2: the language the questions are typed in now (null: the one of the
/// app). One box at the top of the page changes all its fields.
final ValueNotifier<bool?> typesHebrew = ValueNotifier(null);

bool get _hebrewNow => typesHebrew.value ?? LocaleService.instance.isHebrew;

class TypingLanguage extends StatelessWidget {
  const TypingLanguage({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: typesHebrew,
        builder: (_, __, ___) => SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: true, label: Text('Hebrew')),
            ButtonSegment(value: false, label: Text('English')),
          ],
          selected: {_hebrewNow},
          onSelectionChanged: (v) => typesHebrew.value = v.first,
        ),
      );
}

/// The text of a question or an answer in the language that is typed now.
/// While it is empty, the text of the other language is under it.
class TextPair extends StatelessWidget {
  final TextEditingController he;
  final TextEditingController en;
  final int maxLines;

  const TextPair({
    super.key,
    required this.he,
    required this.en,
    this.maxLines = 3,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([typesHebrew, he, en]),
        builder: (_, __) {
          final hebrew = _hebrewNow;
          final now = hebrew ? he : en, other = hebrew ? en : he;
          return AutoDirectionTextField(
            key: ValueKey(hebrew),
            controller: now,
            englishOnly: !hebrew,
            minLines: 1,
            maxLines: maxLines,
            decoration: InputDecoration(
              labelText:
                  LocaleService.instance.text(hebrew ? 'Hebrew' : 'English'),
              helperText:
                  now.text.trim().isEmpty && other.text.trim().isNotEmpty
                      ? other.text.trim()
                      : null,
              isDense: true,
            ),
          );
        },
      );
}

/// A [FormText] while it is typed.
class _Words {
  final TextEditingController he;
  final TextEditingController en;
  _Words(FormText text)
      : he = TextEditingController(text: text.he),
        en = TextEditingController(text: text.en);

  FormText get text => FormText(en.text.trim(), he.text.trim());

  void dispose() {
    he.dispose();
    en.dispose();
  }
}

class _OptionEdit {
  /// '' for an answer that was added now.
  final String value;
  final List<double>? area;
  final _Words words;
  final TextEditingController points;

  _OptionEdit(FormOption option)
      : value = option.value,
        area = option.area,
        words = _Words(
            option.label.isEmpty ? FormText(option.value) : option.label),
        points = TextEditingController(text: _pointsText(option.points));

  void dispose() {
    words.dispose();
    points.dispose();
  }
}

String _pointsText(double? points) => points == null || points == 0
    ? ''
    : points == points.roundToDouble()
        ? '${points.toInt()}'
        : '$points';

double _pointsOf(TextEditingController c) =>
    double.tryParse(c.text.trim().replaceAll(',', '.')) ?? 0;

/// Adding or changing one question of a form (V2.3).
class QuestionEditorPage extends StatefulWidget {
  final FormQuestion question;
  final bool isNew;
  final FormKind form;

  /// A question of the Leader's own team, not of every team.
  final bool ownTeam;

  /// The questions before it ("ask only after...").
  final List<FormQuestion> earlier;

  const QuestionEditorPage({
    super.key,
    required this.question,
    required this.isNew,
    required this.form,
    required this.ownTeam,
    required this.earlier,
  });

  @override
  State<QuestionEditorPage> createState() => _QuestionEditorPageState();
}

class _QuestionEditorPageState extends State<QuestionEditorPage> {
  late FormQuestion _q = widget.question;
  late final _title = _Words(_q.label);
  late final _hint = _Words(_q.hint);
  late final _zero = _Words(_q.zero);
  late final List<_Words> _levels = [
    for (var i = 0; i < 5; i++)
      _Words(i < _q.levels.length ? _q.levels[i] : FormText.empty),
  ];
  late final List<_OptionEdit> _options = [
    for (final o in _q.options) _OptionEdit(o),
    if (_q.options.isEmpty && _hasList)
      for (var i = 0; i < 2; i++) _OptionEdit(const FormOption('')),
  ];
  late final _points = TextEditingController(text: _pointsText(_q.points));
  late final _autoPoints =
      TextEditingController(text: _pointsText(_q.autoPoints));

  /// The answer that means "did not do it" (null: none).
  late _OptionEdit? _none = [
    for (final (i, o) in _q.options.indexed)
      if (o.none) _options[i],
  ].firstOrNull;
  bool _uploading = false;

  bool get _hasList =>
      _q.kind == QuestionKind.choice || _q.kind == QuestionKind.multi;
  bool get _isMatch => widget.form == FormKind.match;

  @override
  void dispose() {
    for (final w in [_title, _hint, _zero, ..._levels]) {
      w.dispose();
    }
    for (final o in _options) {
      o.dispose();
    }
    _points.dispose();
    _autoPoints.dispose();
    super.dispose();
  }

  /// The question as it is filled in now.
  FormQuestion _result() {
    final kind = _q.kind;
    final used = <String>{for (final o in _options) o.value}..remove('');
    String valueOf(_OptionEdit o) {
      if (o.value.isNotEmpty) return o.value;
      final text = o.words.text;
      final base = text.en.isNotEmpty ? text.en : text.he;
      var value = base;
      for (var n = 2; !used.add(value); n++) {
        value = '$base $n';
      }
      return value;
    }

    final scores = _isMatch && !widget.ownTeam;
    return _q.copyWith(
      label: _title.text,
      hint: _hint.text,
      zero: kind == QuestionKind.rating ? _zero.text : FormText.empty,
      levels: kind == QuestionKind.rating && _levels.any((l) => !l.text.isEmpty)
          ? [for (final l in _levels) l.text]
          : const [],
      options: [
        for (final o in _options)
          if (!o.words.text.isEmpty)
            FormOption(
              valueOf(o),
              label: o.words.text,
              points: scores ? _pointsOf(o.points) : 0,
              none: identical(o, _none),
              area: o.area,
            ),
      ],
      points: scores ? _pointsOf(_points) : 0,
      autoPoints: () => scores &&
              kind == QuestionKind.counter &&
              _q.split &&
              _autoPoints.text.trim().isNotEmpty
          ? _pointsOf(_autoPoints)
          : null,
    );
  }

  /// What is still missing (null: nothing).
  static String? problemOf(FormQuestion q) {
    if (q.label.isEmpty) return 'Write the question first.';
    switch (q.kind) {
      case QuestionKind.choice || QuestionKind.multi:
        if (q.options.length < 2) return 'Write at least two answers.';
      case QuestionKind.field:
        if (q.image.isEmpty) return 'Choose a picture of the field first.';
        if (q.options.isEmpty) return 'Mark at least one place on the picture.';
        // The places of a loaded form have names first.
        if (q.options.any((o) => o.area == null)) {
          return 'Mark every place on the picture.';
        }
      case QuestionKind.counter:
        if (q.steps.isEmpty) return 'Choose at least one button.';
      default:
        break;
    }
    return null;
  }

  void _done() {
    final result = _result();
    final problem = problemOf(result);
    if (problem != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    Navigator.of(context).pop(QuestionEdit(result));
  }

  Future<void> _remove() async {
    final navigator = Navigator.of(context);
    final remove = await confirmDialog(
      context,
      title: 'Remove this question?',
      message: 'New forms will not ask it. The answers that were already '
          'sent are kept.',
      confirmLabel: 'Remove',
    );
    if (remove) navigator.pop(const QuestionEdit(null));
  }

  // ---------------------------------------------------------------- sections

  Widget _section(String title, List<Widget> children, {String help = ''}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            if (help.isNotEmpty)
              Text(help,
                  style: TextStyle(
                      color: Elysium.mutedOf(context), fontSize: 13.5)),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      );

  Widget _switch(String title, bool value, ValueChanged<bool> onChanged,
          {String? help}) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: value,
        onChanged: onChanged,
        title: Text(title),
        subtitle: help == null
            ? null
            : Text(help, style: TextStyle(color: Elysium.mutedOf(context))),
      );

  Widget _number(TextEditingController controller, String label) => SizedBox(
        width: 150,
        child: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
            LengthLimitingTextInputFormatter(6),
          ],
          decoration: InputDecoration(
            labelText: LocaleService.instance.text(label),
            isDense: true,
          ),
        ),
      );

  Widget _menu<T>(T value, List<(T, String)> items, ValueChanged<T> onChanged,
          {String? label}) =>
      DropdownButtonFormField<T>(
        key: ValueKey('$label ${items.length} $value'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label == null ? null : LocaleService.instance.text(label),
          isDense: true,
        ),
        items: [
          for (final (v, title) in items)
            DropdownMenuItem<T>(
              value: v,
              child: Text(title, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => onChanged(v as T),
      );

  List<Widget> _kindSections() {
    final scores = _isMatch && !widget.ownTeam;
    switch (_q.kind) {
      case QuestionKind.robot:
        return const [];
      case QuestionKind.counter:
        return [
          _section(
              'Buttons',
              [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final step in const [1, 2, 3, 5, 10, 20])
                    SizedBox(
                      width: 58,
                      child: AnswerBlock(
                        label: '\u2066+$step\u2069',
                        on: _q.steps.contains(step),
                        height: 44,
                        onTap: () => setState(() {
                          final steps = {..._q.steps};
                          if (!steps.remove(step)) steps.add(step);
                          if (steps.length > 3) return;
                          _q = _q.copyWith(steps: steps.toList()..sort());
                        }),
                      ),
                    ),
                ]),
              ],
              help: 'What each button adds. Up to three.'),
          if (_isMatch)
            _section('Counting', [
              _switch(
                'Count AUTO and Teleop apart',
                _q.split,
                (v) => setState(() => _q = _q.copyWith(split: v)),
                help: 'The timer decides which one a tap belongs to.',
              ),
              if (scores) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  if (_q.split) _number(_autoPoints, 'Points in AUTO'),
                  _number(
                      _points, _q.split ? 'Points in Teleop' : 'Points each'),
                ]),
              ],
            ]),
        ];
      case QuestionKind.number:
        return [
          if (scores) _section('Points', [_number(_points, 'Points each')]),
        ];
      case QuestionKind.yesNo:
        return [
          if (_isMatch && _q.stage == FormStage.during)
            _section(
                'Part of the match',
                [
                  _menu<String?>(
                    _q.period,
                    const [
                      (null, 'The whole match'),
                      (autoPeriod, 'AUTO'),
                      (teleopPeriod, 'Teleop'),
                    ],
                    (v) => setState(() => _q = _q.copyWith(period: () => v)),
                  ),
                ],
                help: 'When the question is on the match screen.'),
          if (scores) _section('Points', [_number(_points, 'Points for yes')]),
        ];
      case QuestionKind.rating:
        return [
          _section(
              'What the levels mean',
              [
                for (final (i, level) in _levels.indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(children: [
                      SizedBox(
                        width: 26,
                        child: m.Text('${i + 1}',
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.w700)),
                      ),
                      Expanded(child: TextPair(he: level.he, en: level.en)),
                    ]),
                  ),
              ],
              help: 'Not required.'),
          _section('Another answer', [TextPair(he: _zero.he, en: _zero.en)],
              help: 'For example: Did not play defense. Not required.'),
        ];
      case QuestionKind.choice:
      case QuestionKind.multi:
        return [
          _section('Answers', [
            for (final o in _options) _optionRow(o, scores),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _options.length >= 12
                    ? null
                    : () => setState(
                        () => _options.add(_OptionEdit(const FormOption('')))),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add an answer'),
              ),
            ),
            const SizedBox(height: 10),
            ListenableBuilder(
              listenable: Listenable.merge([
                for (final o in _options) ...[o.words.he, o.words.en],
              ]),
              builder: (_, __) => _menu<_OptionEdit?>(
                _none,
                [
                  (null, 'None of them'),
                  for (final o in _options)
                    if (!o.words.text.isEmpty) (o, o.words.text.shown),
                ],
                (v) => setState(() => _none = v),
                label: 'Which answer means it did not do it?',
              ),
            ),
          ]),
        ];
      case QuestionKind.field:
        return [_fieldSection()];
      case QuestionKind.text:
        return [
          _section('Size of the box', [
            _menu<int>(
              _q.lines >= 5 ? 5 : (_q.lines >= 3 ? 3 : 1),
              const [(1, 'One line'), (3, 'A few lines'), (5, 'Big')],
              (v) => setState(() => _q = _q.copyWith(lines: v)),
            ),
          ]),
        ];
    }
  }

  Widget _optionRow(_OptionEdit o, bool scores) => Padding(
        key: ObjectKey(o),
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(children: [
          Expanded(child: TextPair(he: o.words.he, en: o.words.en)),
          if (scores) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 74,
              child: TextField(
                controller: o.points,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                  LengthLimitingTextInputFormatter(5),
                ],
                decoration: InputDecoration(
                  labelText: LocaleService.instance.text('Points'),
                  isDense: true,
                ),
              ),
            ),
          ],
          IconButton(
            tooltip: LocaleService.instance.text('Remove'),
            onPressed: () => setState(() {
              _options.remove(o);
              if (identical(_none, o)) _none = null;
            }),
            icon: Icon(Icons.close_rounded, color: Elysium.mutedOf(context)),
          ),
        ]),
      );

  // ------------------------------------------------------- the field picture

  Widget _fieldSection() => _section('Picture', [
        if (_q.image.isNotEmpty) ...[
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: AspectRatio(
                aspectRatio: max(1, _q.imageWidth) / max(1, _q.imageHeight),
                child: PlacesPicture(
                  image: _q.image,
                  width: _q.imageWidth,
                  height: _q.imageHeight,
                  options: [
                    for (final o in _options)
                      FormOption(o.value, label: o.words.text, area: o.area),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Wrap(spacing: 10, runSpacing: 8, children: [
          OutlinedButton(
            onPressed: _uploading ? null : _choosePicture,
            child: Text(_uploading
                ? 'Uploading...'
                : _q.image.isEmpty
                    ? 'Choose a picture'
                    : 'Another picture'),
          ),
          if (_q.image.isNotEmpty)
            FilledButton(
              onPressed: _markPlaces,
              child: const Text('Mark places'),
            ),
        ]),
      ]);

  Future<void> _choosePicture() async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      setState(() => _uploading = true);
      final picture = await compute(smallerPicture, await file.readAsBytes());
      if (picture == null) {
        say('That file is not an image.');
        return;
      }
      final id = await FormLibrary.instance
          .uploadPicture(picture.bytes, ownTeam: widget.ownTeam);
      if (!mounted) return;
      setState(() {
        // The places of another picture are somewhere else.
        if (_q.image.isNotEmpty) _options.clear();
        _q = _q.copyWith(
          image: id,
          imageWidth: picture.width.toDouble(),
          imageHeight: picture.height.toDouble(),
        );
      });
      await _markPlaces();
    } catch (e) {
      say(FormLibrary.describe(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _markPlaces() async {
    final places = await Navigator.of(context).push(
      MaterialPageRoute<List<FormOption>>(
        builder: (_) => FieldPlacesPage(
          image: _q.image,
          width: _q.imageWidth,
          height: _q.imageHeight,
          options: _result().options,
        ),
      ),
    );
    if (places == null || !mounted) return;
    setState(() {
      _options
        ..clear()
        ..addAll([for (final o in places) _OptionEdit(o)]);
    });
  }

  // -------------------------------------------------------------- the rest

  bool get _canBeNumber =>
      _q.kind != QuestionKind.text &&
      _q.kind != QuestionKind.multi &&
      _q.kind != QuestionKind.field;

  List<Widget> _more() {
    final conditions = [
      for (final q in widget.earlier)
        if (q.kind == QuestionKind.yesNo || q.kind == QuestionKind.choice) q,
    ];
    final when = _q.when;
    final parent = conditions.where((q) => q.key == when?.key).firstOrNull;
    return [
      if (_isMatch && _canBeNumber)
        _switch(
          'Show it on the Data page',
          _q.data,
          (v) => setState(() => _q = _q.copyWith(data: v)),
          help: 'The team page then has an average of it.',
        ),
      if (!widget.ownTeam)
        _switch(
          'A team may leave it out',
          _q.optional,
          (v) => setState(() => _q = _q.copyWith(optional: v)),
          help: 'Each Leader decides for their own team.',
        ),
      if (_isMatch && !widget.ownTeam) ...[
        const SizedBox(height: 12),
        _menu<QuestionTopic?>(
          _q.topic,
          [
            (null, 'Something else'),
            for (final topic in QuestionTopic.values) (topic, topic.title),
          ],
          (v) => setState(() => _q = _q.copyWith(topic: () => v)),
          label: 'What is it about?',
        ),
      ],
      if (conditions.isNotEmpty) ...[
        const SizedBox(height: 16),
        _menu<String?>(
          parent?.key,
          [
            (null, 'Always'),
            for (final q in conditions) (q.key, q.title),
          ],
          (key) => setState(() => _q = _q.copyWith(
              when: () => key == null
                  ? null
                  : FormCondition(
                      key,
                      equals: conditions.firstWhere((q) => q.key == key).kind ==
                              QuestionKind.yesNo
                          ? 'Yes'
                          : null,
                    ))),
          label: 'Ask it only after',
        ),
        if (parent != null && when != null) ...[
          const SizedBox(height: 10),
          _menu<String>(
            when.not != null
                ? '!${when.not}'
                : when.equals != null
                    ? '=${when.equals}'
                    : '',
            [
              ('', 'Any answer'),
              for (final (value, shown) in parent.kind == QuestionKind.yesNo
                  ? const [('Yes', 'Yes'), ('No', 'No')]
                  : [for (final o in parent.options) (o.value, o.shown)]) ...[
                ('=$value', shown),
                if (parent.kind == QuestionKind.choice)
                  (
                    '!$value',
                    '${LocaleService.instance.text('Everything except')} $shown',
                  ),
              ],
            ],
            (v) => setState(() => _q = _q.copyWith(
                when: () => FormCondition(
                      when.key,
                      equals: v.startsWith('=') ? v.substring(1) : null,
                      not: v.startsWith('!') ? v.substring(1) : null,
                    ))),
            label: 'When the answer is',
          ),
        ],
      ],
      const SizedBox(height: 18),
      Text('A line of explanation under the question',
          style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13.5)),
      const SizedBox(height: 8),
      TextPair(he: _hint.he, en: _hint.en),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TopBar(
        title: Text(widget.isNew ? 'New question' : 'Edit question'),
        actions: [
          if (!widget.isNew)
            IconButton(
              tooltip: LocaleService.instance.text('Remove'),
              onPressed: _remove,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => ListView(
              padding: formPadding(box.maxWidth, top: 18),
              children: [
                const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TypingLanguage(),
                ),
                const SizedBox(height: 22),
                _section(
                    'Question',
                    [
                      TextPair(he: _title.he, en: _title.en),
                    ],
                    help: 'One language is enough. Both are better.'),
                if (_isMatch)
                  _section('When is it asked?', [
                    _menu<FormStage>(
                      _q.stage,
                      [
                        for (final stage in FormStage.values)
                          (stage, stage.title),
                      ],
                      (v) => setState(() => _q = _q.copyWith(
                            stage: v,
                            period: v == FormStage.during ? null : () => null,
                          )),
                    ),
                  ]),
                ..._kindSections(),
                Theme(
                  data: Theme.of(context)
                      .copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 16),
                    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                    title: const Text('More',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    children: _more(),
                  ),
                ),
              ],
            ),
          ),
        ),
        FormBottomBar(children: [
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton(
              onPressed: _done,
              child: Text(widget.isNew ? 'Add to the form' : 'Done'),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// What is missing in a question (null: nothing).
String? questionProblem(FormQuestion q) =>
    _QuestionEditorPageState.problemOf(q);

/// A picked picture, small enough to send to every phone (null: not an
/// image).
({Uint8List bytes, int width, int height})? smallerPicture(Uint8List bytes) {
  var picture = img.decodeImage(bytes);
  if (picture == null) return null;
  picture = img.bakeOrientation(picture);
  const longest = 1400;
  if (max(picture.width, picture.height) > longest) {
    picture = picture.width >= picture.height
        ? img.copyResize(picture,
            width: longest, interpolation: img.Interpolation.average)
        : img.copyResize(picture,
            height: longest, interpolation: img.Interpolation.average);
  }
  return (
    bytes: Uint8List.fromList(img.encodeJpg(picture, quality: 82)),
    width: picture.width,
    height: picture.height,
  );
}
