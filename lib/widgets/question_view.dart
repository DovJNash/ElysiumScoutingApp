import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';

import '../models/form_file.dart';
import '../services/form_library.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'auto_direction_text_field.dart';
import 'localized_text.dart';
import 'robot_spot_picker.dart';

/// The grey of a block that was not chosen.
Color blockGrey(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? Elysium.darkRaisedNow
        : Elysium.surface2;

/// A big flat block to tap; colored when it is chosen.
class AnswerBlock extends StatelessWidget {
  final String label;
  final bool on;
  final Color? color;
  final VoidCallback? onTap;
  final double height;
  final double fontSize;

  const AnswerBlock({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.color,
    this.height = 50,
    this.fontSize = 15.5,
  });

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? color ?? Elysium.primary : blockGrey(context),
          borderRadius: BorderRadius.circular(Elysium.radius),
          child: InkWell(
            borderRadius: BorderRadius.circular(Elysium.radius),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: height),
              child: Center(
                heightFactor: 1,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on
                          ? Colors.white
                          : Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// One question of a form file, answered in the way its kind needs. It
/// changes [answers] and then calls [onChanged].
class QuestionView extends StatelessWidget {
  final FormQuestion question;
  final FormAnswers answers;
  final VoidCallback onChanged;

  /// Offer "Didn't see" (match forms).
  final bool canMiss;

  /// Leave the question's own title out.
  final bool showTitle;

  /// Count only this part of a split counter (the page of a period).
  final String? period;

  /// Whose form it is, for the robot on the field.
  final bool? red;
  final int team;

  const QuestionView({
    super.key,
    required this.question,
    required this.answers,
    required this.onChanged,
    this.canMiss = false,
    this.showTitle = true,
    this.period,
    this.red,
    this.team = 0,
  });

  void _set(Object? value) {
    answers.set(question.key, value);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final q = question;
    final muted = TextStyle(color: Elysium.mutedOf(context), fontSize: 13.5);
    final unseen = answers.isUnseen(q.key);
    final missable = canMiss && q.kind != QuestionKind.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTitle || missable)
          Row(
            children: [
              Expanded(
                child: showTitle
                    ? Text(
                        q.title,
                        style: const TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w500),
                      )
                    : const SizedBox.shrink(),
              ),
              if (missable)
                _DidNotSee(
                  on: unseen,
                  onTap: () {
                    answers.setUnseen(q.key, !unseen);
                    onChanged();
                  },
                ),
            ],
          ),
        if (!q.hint.isEmpty) ...[
          const SizedBox(height: 2),
          Text(q.hint.shown, style: muted),
        ],
        const SizedBox(height: 8),
        Opacity(opacity: unseen ? 0.45 : 1, child: _input(context, muted)),
      ],
    );
  }

  Widget _input(BuildContext context, TextStyle muted) {
    final q = question;
    switch (q.kind) {
      case QuestionKind.yesNo:
        final value = answers.yes(q.key);
        return Row(children: [
          for (final (option, label, color) in [
            (true, 'Yes', Elysium.success),
            (false, 'No', Elysium.danger),
          ]) ...[
            if (!option) const SizedBox(width: 6),
            Expanded(
              child: AnswerBlock(
                label: label,
                on: value == option,
                color: color,
                onTap: () => _set(value == option ? null : option),
              ),
            ),
          ],
        ]);
      case QuestionKind.rating:
        return _rating(context, muted);
      case QuestionKind.choice:
        final picked = answers.textOf(q.key);
        return _blocks([
          for (final o in q.options)
            AnswerBlock(
              label: o.shown,
              on: o.value == picked,
              onTap: () => _set(o.value == picked ? null : o.value),
            ),
        ]);
      case QuestionKind.multi:
        final picked = answers.list(q.key);
        return _blocks([
          for (final o in q.options)
            AnswerBlock(
              label: o.shown,
              on: picked.contains(o.value),
              onTap: () => _toggle(o, picked),
            ),
        ]);
      case QuestionKind.counter:
        return Column(children: [
          for (final (period, name) in q.split && period != null
              ? [(period, '')]
              : q.split
                  ? const [(autoPeriod, 'Autonomous'), (teleopPeriod, 'Teleop')]
                  : const [(null, '')])
            _CounterRow(
              name: name,
              steps: q.steps,
              count: answers.has(q.key)
                  ? answers.count(q.key, period)
                  : this.period == null
                      ? null
                      : 0,
              onChanged: (n) {
                answers.setCount(q.key, n, period);
                onChanged();
              },
            ),
        ]);
      case QuestionKind.field:
        return FieldAnswer(
          question: q,
          picked: answers.textOf(q.key),
          onPicked: _set,
        );
      case QuestionKind.robot:
        return RobotSpotPicker(
          question: q,
          picked: answers.textOf(q.key),
          red: red,
          team: team,
          onPicked: (spot) => _set(spot.isEmpty ? null : spot),
        );
      case QuestionKind.number:
      case QuestionKind.text:
        return _TypedAnswer(
          key: ValueKey(q.key),
          question: q,
          initial: answers.textOf(q.key),
          onChanged: (text) => _set(
            text.trim().isEmpty
                ? null
                : q.kind == QuestionKind.number
                    ? int.tryParse(text.trim())
                    : text,
          ),
        );
    }
  }

  void _toggle(FormOption option, List<String> picked) =>
      _set(toggled(question, option, picked));

  /// The answers of a multiple choice question after a tap on [option]
  /// (null: nothing is chosen any more).
  static List<String>? toggled(
      FormQuestion question, FormOption option, List<String> picked) {
    final next = {...picked};
    if (!next.remove(option.value)) {
      // "None of these" and a real answer exclude each other.
      next.removeWhere(
        (v) => option.none || (question.option(v)?.none ?? false),
      );
      next.add(option.value);
    }
    return next.isEmpty
        ? null
        : [
            for (final o in question.options)
              if (next.contains(o.value)) o.value,
          ];
  }

  Widget _rating(BuildContext context, TextStyle muted) {
    final q = question;
    final level = answers.has(q.key) ? answers.count(q.key) : null;
    String meaning(int l) => l <= q.levels.length ? q.levels[l - 1].shown : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          for (var l = 1; l <= 5; l++) ...[
            if (l > 1) const SizedBox(width: 6),
            Expanded(
              child: AnswerBlock(
                label: '$l',
                on: level == l,
                fontSize: 18,
                onTap: () => _set(level == l ? null : l),
              ),
            ),
          ],
        ]),
        if (q.levels.isNotEmpty) ...[
          const SizedBox(height: 6),
          if (level != null && level >= 1)
            Text(meaning(level), style: muted)
          else
            Row(children: [
              Expanded(child: Text(meaning(1), style: muted)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(meaning(5), style: muted, textAlign: TextAlign.end),
              ),
            ]),
        ],
        if (!q.zero.isEmpty) ...[
          const SizedBox(height: 6),
          AnswerBlock(
            label: q.zero.shown,
            on: level == 0,
            height: 42,
            fontSize: 14.5,
            onTap: () => _set(level == 0 ? null : 0),
          ),
        ],
      ],
    );
  }

  /// Blocks beside each other when their texts are short, else two or one
  /// in a row.
  Widget _blocks(List<Widget> blocks) {
    final longest =
        question.options.fold<int>(0, (m, o) => max(m, o.shown.length));
    return LayoutBuilder(builder: (context, box) {
      final wanted = 24.0 + longest * 8.5;
      final most = min(blocks.length, blocks.length == 4 ? 4 : 3);
      var columns = max(1, min(most, (box.maxWidth / wanted).floor()));
      // One long text does not make the list twice as long: it may take two
      // lines.
      final half = (box.maxWidth / 2 - 27) / 8.5;
      if (columns == 1 &&
          blocks.length > 2 &&
          longest < half * 1.8 &&
          question.options.every(
              (o) => o.shown.split(' ').every((word) => word.length <= half))) {
        columns = 2;
      }
      return Column(children: [
        for (var i = 0; i < blocks.length; i += columns) ...[
          if (i > 0) const SizedBox(height: 6),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < columns; c++) ...[
                  if (c > 0) const SizedBox(width: 6),
                  Expanded(
                    child: i + c < blocks.length
                        ? blocks[i + c]
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ]);
    });
  }
}

/// "Didn't see": an answer of its own, so an average never counts it.
class _DidNotSee extends StatelessWidget {
  final bool on;
  final VoidCallback onTap;
  const _DidNotSee({required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final muted = Elysium.mutedOf(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(Elysium.radius),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: on ? muted : null,
            border: Border.all(
              color: on ? muted : Theme.of(context).dividerColor,
            ),
            borderRadius: BorderRadius.circular(Elysium.radius),
          ),
          child: Text(
            "Didn't see",
            style: TextStyle(
              fontSize: 13,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              color: on ? Theme.of(context).colorScheme.surface : muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// A counter outside the live match: minus, the number, plus.
class _CounterRow extends StatelessWidget {
  final String name;
  final List<int> steps;
  final int? count;
  final ValueChanged<int> onChanged;

  const _CounterRow({
    required this.name,
    required this.steps,
    required this.count,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          if (name.isNotEmpty)
            SizedBox(width: 92, child: Text(name, maxLines: 1)),
          SizedBox(
            width: 50,
            child: AnswerBlock(
              label: '−',
              on: false,
              fontSize: 20,
              onTap: () => onChanged(max(0, (count ?? 0) - 1)),
            ),
          ),
          Expanded(
            child: Text(
              count == null ? '–' : '$count',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          for (final (i, step) in steps.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            SizedBox(
              width: 50,
              child: AnswerBlock(
                label: '\u2066+$step\u2069',
                on: false,
                onTap: () => onChanged((count ?? 0) + step),
              ),
            ),
          ],
        ]),
      );
}

/// A number or a text that is typed in.
class _TypedAnswer extends StatefulWidget {
  final FormQuestion question;
  final String initial;
  final ValueChanged<String> onChanged;

  const _TypedAnswer({
    super.key,
    required this.question,
    required this.initial,
    required this.onChanged,
  });

  @override
  State<_TypedAnswer> createState() => _TypedAnswerState();
}

class _TypedAnswerState extends State<_TypedAnswer> {
  final _controller = TextEditingController();
  String _last = '';

  @override
  void initState() {
    super.initState();
    _controller.text = _last = widget.initial;
    _controller.addListener(_changed);
  }

  /// Only the text: moving the cursor is not a change.
  void _changed() {
    if (_controller.text == _last) return;
    _last = _controller.text;
    widget.onChanged(_last);
  }

  /// Cleared from outside ("Didn't see").
  @override
  void didUpdateWidget(_TypedAnswer old) {
    super.didUpdateWidget(old);
    if (widget.initial.isEmpty && _last.trim().isNotEmpty) {
      _last = '';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.clear();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final number = widget.question.kind == QuestionKind.number;
    final lines = max(1, widget.question.lines);
    return AutoDirectionTextField(
      controller: _controller,
      minLines: number ? 1 : lines,
      maxLines: number ? 1 : max(lines, 10),
      keyboardType: number ? TextInputType.number : null,
      inputFormatters: number
          ? [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ]
          : null,
    );
  }
}

/// The picture of a field question: from the app, or uploaded by whoever
/// made the form.
class FieldPicture extends StatelessWidget {
  final String image;
  const FieldPicture(this.image, {super.key});

  @override
  Widget build(BuildContext context) {
    Widget missing() => ColoredBox(
          color: blockGrey(context),
          child: Center(
            child: Text(
              'Field image could not be loaded.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Elysium.mutedOf(context)),
            ),
          ),
        );
    if (image.startsWith('asset:')) {
      return Image.asset(
        image.substring('asset:'.length),
        fit: BoxFit.fill,
        errorBuilder: (_, __, ___) => missing(),
      );
    }
    return FutureBuilder<Uint8List?>(
      future: FormLibrary.instance.picture(image),
      builder: (_, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null) {
          return Image.memory(bytes, fit: BoxFit.fill, gaplessPlayback: true);
        }
        return snapshot.connectionState == ConnectionState.done
            ? missing()
            : ColoredBox(color: blockGrey(context));
      },
    );
  }
}

/// Tap a place on the picture; the chosen one is marked.
class FieldAnswer extends StatelessWidget {
  final FormQuestion question;
  final String picked;
  final ValueChanged<String> onPicked;

  /// The tallest it may be (the live screen has little room).
  final double maxHeight;

  const FieldAnswer({
    super.key,
    required this.question,
    required this.picked,
    required this.onPicked,
    this.maxHeight = 520,
  });

  /// The place under [point] (in picture pixels). A tap that just misses one
  /// still picks the closest within [tolerance]: places are narrow on a
  /// phone.
  static FormOption? placeAt(FormQuestion q, Offset point,
      {double tolerance = 24}) {
    FormOption? best;
    var bestDistance = double.infinity;
    for (final option in q.options) {
      final area = option.area;
      if (area == null) continue;
      double outside(double v, double from, double to) =>
          v < from ? from - v : (v > to ? v - to : 0);
      final dx = outside(point.dx, area[0], area[2]);
      final dy = outside(point.dy, area[1], area[3]);
      final distance = dx * dx + dy * dy;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = option;
      }
    }
    return bestDistance <= tolerance * tolerance ? best : null;
  }

  @override
  Widget build(BuildContext context) {
    final q = question;
    final width = q.imageWidth <= 0 ? 1.0 : q.imageWidth;
    final height = q.imageHeight <= 0 ? 1.0 : q.imageHeight;
    final option = q.option(picked);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 640),
            child: AspectRatio(
              aspectRatio: width / height,
              child: LayoutBuilder(builder: (context, box) {
                final x = box.maxWidth / width, y = box.maxHeight / height;
                return ClipRRect(
                  borderRadius: BorderRadius.circular(Elysium.radius),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (tap) {
                      final place = placeAt(
                        q,
                        Offset(
                            tap.localPosition.dx / x, tap.localPosition.dy / y),
                        // The same width of a finger on every picture.
                        tolerance: 9 / x,
                      );
                      if (place != null) onPicked(place.value);
                    },
                    child: Stack(children: [
                      Positioned.fill(child: FieldPicture(q.image)),
                      if (option?.area case final area?)
                        Positioned(
                          left: area[0] * x,
                          top: area[1] * y,
                          width: (area[2] - area[0]) * x,
                          height: (area[3] - area[1]) * y,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFD166).withAlpha(110),
                                borderRadius:
                                    BorderRadius.circular(Elysium.radius),
                                border: Border.all(
                                  color: const Color(0xFFFFD166),
                                  width: 3,
                                ),
                              ),
                              child: const Center(
                                child: Icon(Icons.check_circle_rounded,
                                    color: Colors.white, size: 22),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                );
              }),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          option?.shown ??
              (picked.isEmpty
                  ? 'No selection'
                  : LocaleService.instance.text(picked)),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: picked.isEmpty ? Elysium.mutedOf(context) : null,
          ),
        ),
      ],
    );
  }
}
