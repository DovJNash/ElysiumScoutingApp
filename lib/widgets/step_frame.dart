import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/team_model.dart';
import '../services/locale_service.dart';
import '../services/match_clock.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'robot_photo.dart';
import 'team_picker.dart';

/// The match form around its questions: the robot, the step bar, the match
/// clock and the buttons. FRC and FTC use the same one (V3), so the two forms
/// look and work alike and only the questions differ.
class StepFrame extends StatelessWidget {
  final TeamInfo team;

  /// The event, to show the picture of the robot ('' : without it).
  final String event;

  /// "Match 12" (null: not chosen yet).
  final String? matchLine;
  final List<String> titles;
  final int step;

  /// The furthest step that was reached: the step bar can jump back to it.
  final int maxStep;
  final ValueChanged<int> onJump;

  /// The match clock, or null when there is none (reading a form).
  final Widget? clock;
  final Widget body;

  /// "Send to Pit Scouting", on the last step.
  final Widget? extra;

  final VoidCallback onBack;
  final String backLabel;

  /// null: busy.
  final VoidCallback? onNext;
  final String nextLabel;
  final IconData nextIcon;

  const StepFrame({
    super.key,
    required this.team,
    this.event = '',
    this.matchLine,
    required this.titles,
    required this.step,
    required this.maxStep,
    required this.onJump,
    this.clock,
    required this.body,
    this.extra,
    required this.onBack,
    required this.backLabel,
    required this.onNext,
    required this.nextLabel,
    required this.nextIcon,
  });

  @override
  Widget build(BuildContext context) {
    // Again when the keyboard opens or closes: the room changes.
    return LayoutBuilder(builder: (context, _) => _frame(context));
  }

  Widget _frame(BuildContext context) {
    final theme = Theme.of(context);
    // While writing, the steps and the buttons make room for the text
    // (V3.1.4). They are back when the keyboard closes.
    final writing = View.of(context).viewInsets.bottom > 0;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TeamLogo(team: team, size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        m.Text(
                          '${LocaleService.instance.text('Team')} ${team.number}'
                          '${team.name.isEmpty || team.name.endsWith('${team.number}') ? '' : ' · ${team.name}'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        if (matchLine case final line?)
                          m.Text(
                            line,
                            style: TextStyle(
                              color: Elysium.mutedOf(context),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (event.isNotEmpty)
                    RobotPhotoThumb(event: event, team: team),
                  const SizedBox(width: 6),
                  m.Text(
                    '${step + 1}/${titles.length}',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (!writing) ...[
                const SizedBox(height: 10),
                // The steps: tap one you already reached to jump back to it.
                Row(
                  children: [
                    for (var i = 0; i < titles.length; i++)
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: i <= maxStep && i != step
                              ? () => onJump(i)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 6,
                            ),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              height: 6,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                color: i == step
                                    ? theme.colorScheme.primary
                                    : i <= maxStep
                                        ? theme.colorScheme.primary.fade(0.4)
                                        : theme.dividerColor,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  titles[step],
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              if (clock case final clock?) ...[
                const SizedBox(height: 8),
                clock,
              ],
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            // Every step starts at its top.
            key: ValueKey(step),
            padding: const EdgeInsets.all(16),
            child: body,
          ),
        ),
        if (!writing)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(top: BorderSide(color: theme.dividerColor)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (extra case final extra?) ...[
                    extra,
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 50,
                          child: OutlinedButton.icon(
                            onPressed: onBack,
                            icon: Icon(
                              step > 0
                                  ? Icons.arrow_back_rounded
                                  : Icons.swap_horiz_rounded,
                            ),
                            // One line on narrow phones (shrinks instead of wrapping).
                            label: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(backLabel, maxLines: 1),
                            ),
                            style: OutlinedButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              textStyle: const TextStyle(
                                fontFamily: Elysium.font,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 50,
                          child: ElevatedButton.icon(
                            onPressed: onNext,
                            icon: Icon(nextIcon),
                            label: Text(
                              nextLabel,
                              style: const TextStyle(fontSize: 16),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// V1.5: ask Strategy / Leaders to visit this robot's pit.
class SendToPitButton extends StatelessWidget {
  final bool sent;
  final VoidCallback onSend;
  const SendToPitButton({super.key, required this.sent, required this.onSend});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: 46,
        child: OutlinedButton.icon(
          onPressed: sent ? null : onSend,
          icon: Icon(sent ? Icons.check_rounded : Icons.build_circle_outlined),
          label: Text(sent ? 'Sent to Pit Scouting' : 'Send to Pit Scouting'),
        ),
      );
}

/// The match clock: a start button before the match, then the time left and
/// the period.
class MatchClockBar extends StatelessWidget {
  /// The time left (null: the clock was not started).
  final Duration? left;

  /// "Teleop · 0:42", already translated.
  final String period;

  /// "Starts in about 3:20", before the match.
  final String? countdown;
  final VoidCallback onStart;
  final VoidCallback onStop;

  /// Sets the clock to the start of Teleop, when it runs behind or ahead of
  /// the field (null: too late for that).
  final VoidCallback? onTeleop;

  const MatchClockBar({
    super.key,
    required this.left,
    required this.period,
    this.countdown,
    required this.onStart,
    required this.onStop,
    this.onTeleop,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final left = this.left;
    if (left == null) {
      final button = SizedBox(
        height: 44,
        child: OutlinedButton.icon(
          onPressed: onStart,
          icon: const Icon(Icons.timer_outlined),
          label: const Text('The match started: start the timer'),
        ),
      );
      final countdown = this.countdown;
      if (countdown == null) return button;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Icon(Icons.schedule_rounded,
                    size: 18, color: Elysium.mutedOf(context)),
                const SizedBox(width: 6),
                Expanded(
                  child: m.Text(
                    countdown,
                    style: TextStyle(
                      color: Elysium.mutedOf(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          button,
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? Elysium.darkRaisedNow
            : Elysium.surface2,
        borderRadius: BorderRadius.circular(Elysium.radius),
      ),
      child: Row(
        children: [
          Icon(Icons.timer_outlined,
              size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          m.Text(
            MatchClock.format(left),
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: m.Text(
              period,
              style: TextStyle(color: Elysium.mutedOf(context)),
            ),
          ),
          if (onTeleop != null)
            TextButton(
              onPressed: onTeleop,
              child: const Text('Teleop starts now'),
            ),
          IconButton(
            tooltip: LocaleService.instance.text('Stop the timer'),
            visualDensity: VisualDensity.compact,
            onPressed: onStop,
            icon: const Icon(Icons.stop_rounded),
          ),
        ],
      ),
    );
  }
}

/// Chips for a single choice or a multiple choice question.
class AnswerChips extends StatelessWidget {
  /// The value, and the text on the chip.
  final List<(String, String)> options;
  final bool Function(String value) isSelected;
  final ValueChanged<String> onTap;

  const AnswerChips({
    super.key,
    required this.options,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (value, label) in options)
          if (isSelected(value) case final selected)
            ChoiceChip(
              label: Text(label),
              selected: selected,
              selectedColor: theme.colorScheme.primary,
              backgroundColor: dark ? Elysium.darkRaisedNow : Elysium.surface2,
              showCheckmark: false,
              side: BorderSide(
                color: selected
                    ? theme.colorScheme.primary
                    : dark
                        ? Elysium.darkLine
                        : Elysium.border,
              ),
              labelStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: selected
                    ? theme.colorScheme.onPrimary
                    : theme.colorScheme.onSurface,
              ),
              onSelected: (_) => onTap(value),
            ),
      ],
    );
  }
}

/// "How well was the robot driven?": 1 to 5, and what the chosen one means.
class LevelCard extends StatelessWidget {
  final String title;

  /// 0: not answered.
  final int level;
  final List<String> meanings;
  final ValueChanged<int> onChanged;

  const LevelCard({
    super.key,
    required this.title,
    required this.level,
    required this.meanings,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => ElysiumCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            Row(
              children: [
                for (var l = 1; l <= 5; l++) ...[
                  if (l > 1) const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: level == l
                          ? FilledButton(
                              style: FilledButton.styleFrom(
                                padding: EdgeInsets.zero,
                              ),
                              // Tapping the chosen level again clears it.
                              onPressed: () => onChanged(0),
                              child: _number(l),
                            )
                          : OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                padding: EdgeInsets.zero,
                              ),
                              onPressed: () => onChanged(l),
                              child: _number(l),
                            ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              level == 0
                  ? '1 = poor, 5 = excellent.'
                  : level <= meanings.length
                      ? meanings[level - 1]
                      : '$level',
              style: TextStyle(
                color: level == 0
                    ? Elysium.mutedOf(context)
                    : Theme.of(context).colorScheme.primary,
                fontWeight: level == 0 ? null : FontWeight.w700,
              ),
            ),
          ],
        ),
      );

  static Widget _number(int level) => m.Text(
        '$level',
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      );
}
