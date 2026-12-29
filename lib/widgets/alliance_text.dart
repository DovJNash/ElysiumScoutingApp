import 'dart:math';

import 'package:flutter/material.dart';

import '../services/current_event.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';

/// The colors of the alliances as text (null: not known).
Color allianceColor(BuildContext context, bool? red) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (red) {
    true => dark ? AllianceText.redColorDark : AllianceText.redColor,
    false => dark ? AllianceText.blueColorDark : AllianceText.blueColor,
    null => Elysium.mutedOf(context),
  };
}

/// The name of a team, small, under its number (V3.1.1).
class TeamNameText extends StatelessWidget {
  final String name;
  final int maxLines;
  final TextAlign? textAlign;
  final Color? color;
  const TeamNameText(
    this.name, {
    super.key,
    this.maxLines = 1,
    this.textAlign,
    this.color,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final (:size, :fits) = _size(context, box.maxWidth);
          return Text(
            name,
            // A word that is too long even then ends in "…", and does not go
            // on in the next line (V3.1.4).
            maxLines: fits ? maxLines : 1,
            softWrap: fits,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: TextStyle(
              fontSize: size,
              // It would not get smaller with the letters.
              letterSpacing: 0,
              height: 1.2,
              color: color ?? Elysium.mutedOf(context),
            ),
          );
        },
      );

  /// A bit smaller when a word would be cut in the middle ("Steampu-nk").
  ({double size, bool fits}) _size(BuildContext context, double room) {
    const normal = 11.0, smallest = 7.5;
    if (!room.isFinite) return (size: normal, fits: true);
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    );
    var widest = 0.0;
    for (final word in name.split(RegExp(r'\s+'))) {
      painter
        ..text = TextSpan(
          text: word,
          style: DefaultTextStyle.of(context)
              .style
              .merge(const TextStyle(fontSize: normal, letterSpacing: 0)),
        )
        ..layout();
      widest = max(widest, painter.width);
    }
    painter.dispose();
    // Half a pixel less, for rounding.
    if (widest <= room) return (size: normal, fits: true);
    final size = normal * (room - 0.5) / widest;
    return (size: max(size, smallest), fits: size >= smallest);
  }
}

/// "1937 2 3  vs  4 5 6" with the red and blue alliances in their colors,
/// and the names of the teams under their numbers.
/// Surrogates get a star; [highlight] (for example your robot) is underlined.
class AllianceText extends StatelessWidget {
  final List<int> red;
  final List<int> blue;
  final List<int> surrogates;
  final int? highlight;
  final double size;

  const AllianceText({
    super.key,
    required this.red,
    required this.blue,
    this.surrogates = const [],
    this.highlight,
    this.size = 14,
  });

  static const redColor = Color(0xFFD32F2F);
  static const blueColor = Color(0xFF1E5BD8);
  static const redColorDark = Color(0xFFFF7A7A);
  static const blueColorDark = Color(0xFF7FA8FF);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CurrentEvent.instance,
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // No robots known (a source that lists only the scores):
    // say so instead of a lone "vs".
    if (red.isEmpty && blue.isEmpty) {
      return Text(
        LocaleService.instance.text('Teams not listed'),
        style: TextStyle(fontSize: 13, color: Elysium.mutedOf(context)),
      );
    }
    final redNow = dark ? redColorDark : redColor;
    final blueNow = dark ? blueColorDark : blueColor;
    TextSpan number(int team, Color color) => TextSpan(
          text: '$team${surrogates.contains(team) ? '*' : ''}',
          style: TextStyle(
            color: color,
            fontWeight: team == highlight ? FontWeight.w700 : FontWeight.w600,
            decoration: team == highlight
                ? TextDecoration.underline
                : TextDecoration.none,
            decorationThickness: 2,
          ),
        );
    final vsStyle = TextStyle(
      color: Elysium.mutedOf(context).fade(0.8),
      fontWeight: FontWeight.w600,
      fontSize: 12,
    );
    final nameOf = CurrentEvent.instance.teamName;
    if ([...red, ...blue].any((team) => nameOf(team).isNotEmpty)) {
      Widget robot(int team, Color color) => Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text.rich(
                      number(team, color),
                      maxLines: 1,
                      style: TextStyle(fontSize: size, height: 1.3),
                    ),
                  ),
                  if (nameOf(team) case final name when name.isNotEmpty)
                    TeamNameText(name, maxLines: 2),
                ],
              ),
            ),
          );
      return Align(
        alignment: AlignmentDirectional.centerStart,
        heightFactor: 1,
        child: ConstrainedBox(
          // Not spread over a whole laptop.
          constraints:
              BoxConstraints(maxWidth: 30.0 + 92 * (red.length + blue.length)),
          // Red is on the left in Hebrew too.
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final team in red) robot(team, redNow),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 2, 8, 0),
                  child: Text('vs', style: vsStyle),
                ),
                for (final team in blue) robot(team, blueNow),
              ],
            ),
          ),
        ),
      );
    }
    List<InlineSpan> side(List<int> teams, Color color) => [
          for (final (i, team) in teams.indexed) ...[
            if (i > 0) const TextSpan(text: '  '),
            number(team, color),
          ],
        ];
    final numbers = Text.rich(
      // Team numbers read left to right in Hebrew too; without this the
      // "vs" ends up at the edge instead of between the alliances.
      textDirection: TextDirection.ltr,
      maxLines: 1,
      TextSpan(
        style: TextStyle(fontSize: size, height: 1.3),
        children: [
          ...side(red, redNow),
          TextSpan(text: '   vs   ', style: vsStyle),
          ...side(blue, blueNow),
        ],
      ),
    );
    // Always one line: on a narrow phone the numbers get a little smaller.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: numbers,
    );
  }
}
