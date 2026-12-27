import 'package:flutter/material.dart';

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

/// "1937 2 3  vs  4 5 6" with the red and blue alliances in their colors.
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
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // No robots known (a source that lists only the scores):
    // say so instead of a lone "vs".
    if (red.isEmpty && blue.isEmpty) {
      return Text(
        LocaleService.instance.text('Teams not listed'),
        style: TextStyle(fontSize: 13, color: Elysium.mutedOf(context)),
      );
    }
    List<InlineSpan> side(List<int> teams, Color color) => [
          for (var i = 0; i < teams.length; i++) ...[
            if (i > 0) const TextSpan(text: '  '),
            TextSpan(
              text: '${teams[i]}${surrogates.contains(teams[i]) ? '*' : ''}',
              style: TextStyle(
                color: color,
                fontWeight:
                    teams[i] == highlight ? FontWeight.w700 : FontWeight.w600,
                decoration: teams[i] == highlight
                    ? TextDecoration.underline
                    : TextDecoration.none,
                decorationThickness: 2,
              ),
            ),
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
          ...side(red, dark ? redColorDark : redColor),
          TextSpan(
            text: '   vs   ',
            style: TextStyle(
              color: Elysium.muted.fade(0.8),
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
          ...side(blue, dark ? blueColorDark : blueColor),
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
