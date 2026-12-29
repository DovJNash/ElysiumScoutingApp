import 'package:flutter/material.dart' hide Text;

import '../models/form_file.dart';
import '../services/team_rpc.dart';
import '../theme/elysium_theme.dart';
import 'form_blocks.dart';
import 'localized_text.dart';
import 'question_view.dart';
import 'responsive_counter_pad.dart';
import 'step_frame.dart';

/// One question of a form file, in the look of the match form (V3): the same
/// blocks, counters and chips as the FRC questions.
class StepQuestion extends StatelessWidget {
  final FormQuestion question;
  final FormAnswers answers;
  final VoidCallback onChanged;

  /// The part of a split counter that this step counts.
  final String? period;
  final bool? red;
  final int team;

  const StepQuestion({
    super.key,
    required this.question,
    required this.answers,
    required this.onChanged,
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
    switch (q.kind) {
      case QuestionKind.yesNo:
        return _withHint(
          context,
          YesNoBlocks(
            title: q.title,
            value: answers.yes(q.key),
            onChanged: _set,
          ),
        );
      case QuestionKind.counter:
        final part = q.split ? period ?? teleopPeriod : null;
        final more = [
          for (final step in q.steps)
            if (step > 1) step,
        ]..sort();
        return _withHint(
          context,
          ResponsiveCounterPad(
            label: q.title,
            value: answers.count(q.key, part) ?? 0,
            // Orange in FTC, like its other buttons.
            accentColor: isFtcAccount
                ? Theme.of(context).colorScheme.primary
                : Elysium.primary,
            extraDeltas: [
              for (final step in more.reversed) -step,
              ...more,
            ],
            onChanged: (n) {
              answers.setCount(q.key, n, part);
              onChanged();
            },
          ),
        );
      case QuestionKind.choice:
        final picked = answers.textOf(q.key);
        // The two buttons of every other yes or no question. (It is a choice
        // because "No" gives points here.)
        if (q.options.length == 2 &&
            q.options.first.value == 'Yes' &&
            q.options.last.value == 'No') {
          return _withHint(
            context,
            YesNoBlocks(
              title: q.title,
              value: picked.isEmpty ? null : picked == 'Yes',
              onChanged: (yes) => _set(yes ? 'Yes' : 'No'),
            ),
          );
        }
        return _chipCard(
          context,
          picked: (value) => value == picked,
          onTap: (o) => _set(o.value == picked ? null : o.value),
        );
      case QuestionKind.multi:
        final picked = answers.list(q.key);
        return _chipCard(
          context,
          note: 'Select all that apply.',
          picked: picked.contains,
          onTap: (o) => _set(QuestionView.toggled(q, o, picked)),
        );
      case QuestionKind.rating when q.zero.isEmpty:
        return LevelCard(
          title: q.title,
          level: answers.count(q.key) ?? 0,
          meanings: [for (final l in q.levels) l.shown],
          onChanged: (level) => _set(level == 0 ? null : level),
        );
      case QuestionKind.rating:
      case QuestionKind.number:
        return ElysiumCard(
          padding: const EdgeInsets.all(14),
          child: _plain(),
        );
      case QuestionKind.field:
      case QuestionKind.robot:
      case QuestionKind.text:
        return _plain();
    }
  }

  Widget _plain() => QuestionView(
        question: question,
        answers: answers,
        onChanged: onChanged,
        red: red,
        team: team,
      );

  Widget _withHint(BuildContext context, Widget child) => question.hint.isEmpty
      ? child
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            child,
            const SizedBox(height: 4),
            Text(
              question.hint.shown,
              style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13),
            ),
          ],
        );

  Widget _chipCard(
    BuildContext context, {
    String? note,
    required bool Function(String value) picked,
    required ValueChanged<FormOption> onTap,
  }) {
    final q = question;
    final under = [
      if (!q.hint.isEmpty) q.hint.shown,
      if (note != null) note,
    ];
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(q.title, style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final line in under) ...[
            const SizedBox(height: 4),
            Text(
              line,
              style: TextStyle(fontSize: 12, color: Elysium.mutedOf(context)),
            ),
          ],
          const SizedBox(height: 10),
          AnswerChips(
            options: [for (final o in q.options) (o.value, o.shown)],
            isSelected: picked,
            onTap: (value) => onTap(q.option(value)!),
          ),
        ],
      ),
    );
  }
}
