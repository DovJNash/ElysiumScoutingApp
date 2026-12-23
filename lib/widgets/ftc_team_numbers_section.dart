import 'package:flutter/material.dart' hide Text;

import '../models/ftc_team_numbers.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'team_numbers_view.dart' show shortNumber, warningOf;

String _t(String key, [Map<String, Object> values = const {}]) {
  var text = LocaleService.instance.text(key);
  values.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}

/// An official number the FTC teams can be sorted by.
enum FtcMetric {
  points(
    'OPR',
    'How many points the robot adds to its alliance in a match, worked out '
        'from the results. Without fouls.',
  ),
  auto('Auto OPR', 'How many points the robot adds in Autonomous.'),
  teleop('Teleop OPR', 'How many points the robot adds in Teleop.'),
  alliance(
    'Average alliance score',
    'How many points the robot\'s alliance gets in a match, on average. '
        'Without fouls.',
  );

  final String label;
  final String meaning;
  const FtcMetric(this.label, this.meaning);

  double? of(FtcTeamNumbers t) => switch (this) {
        points => t.adds,
        auto => t.addsAuto,
        teleop => t.addsTeleop,
        alliance => t.average,
      };
}

/// The official numbers of one FTC team: what it adds, what the robot does
/// itself, and how its alliances score.
class FtcTeamNumbersSection extends StatelessWidget {
  final FtcTeamNumbers team;
  const FtcTeamNumbersSection(this.team, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = team;
    final muted = TextStyle(color: Elysium.mutedOf(context));

    Widget line(String label, String value) => Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: Text(label)),
              const SizedBox(width: 16),
              Expanded(
                flex: 2,
                child: Text(value,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );

    // A section of the numbers there are; nothing when there are none.
    List<Widget> section(
        String title, String subtitle, List<(String, String?)> lines) {
      final known = [
        for (final (label, value) in lines)
          if (value != null) line(label, value),
      ];
      if (known.isEmpty) return const [];
      return [
        const SizedBox(height: 24),
        SectionTitle(title, subtitle: subtitle),
        const SizedBox(height: 4),
        ...known,
      ];
    }

    String? number(double? v) => v == null ? null : shortNumber(v);
    String? outOf(double? v, int most) => v == null
        ? null
        : _t('{points} of {max} points',
            {'points': shortNumber(v), 'max': most});

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (t.played == 1)
          Text(
            'Only 1 official match, so these numbers can change a lot.',
            style: TextStyle(
                color: warningOf(context), fontWeight: FontWeight.w600),
          )
        else
          Text(_t('Averages of {n} official matches.', {'n': t.played}),
              style: muted),
        const SizedBox(height: 8),
        ...section(
          'What the robot adds to its alliance',
          'Worked out from the results of all its matches, not counted.',
          [
            ('OPR', number(t.adds)),
            ('Auto OPR', number(t.addsAuto)),
            ('Hive in Autonomous', number(t.hiveAuto)),
            ('Artifacts in Autonomous', number(t.artifactsAuto)),
            ('Teleop OPR', number(t.addsTeleop)),
            ('Hive in Teleop', number(t.hiveTeleop)),
            ('Artifacts in Teleop', number(t.artifactsTeleop)),
          ],
        ),
        ...section(
          'What the robot did itself',
          'Recorded for each robot, average per match.',
          [
            ('Leaving in Autonomous', outOf(t.leave, FtcTeamNumbers.leaveMax)),
            (
              'Parking in Autonomous',
              outOf(t.autoPark, FtcTeamNumbers.autoParkMax)
            ),
            ('Parking at the end', outOf(t.endPark, t.endParkMax)),
          ],
        ),
        ...section(
          'Its alliance\'s scores',
          'Both robots together, without fouls.',
          [
            ('Average', number(t.average)),
            ('Best match', number(t.best)),
            ('Worst match', number(t.worst)),
            (
              'Distance from the average',
              number(t.change),
            ),
          ],
        ),
      ],
    );
  }
}
