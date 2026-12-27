import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/playoffs.dart';
import '../services/auth_service.dart';
import '../services/locale_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'alliance_text.dart';
import 'match_list.dart' show matchClock;

/// The double-elimination bracket (V2.2.5), drawn from left to right in
/// Hebrew too, like every bracket. It scrolls sideways on a phone.
class PlayoffBracket extends StatelessWidget {
  final Playoffs playoffs;
  const PlayoffBracket({super.key, required this.playoffs});

  static const _boxWidth = 204.0;
  static const _boxHeight = 74.0;
  static const _columnWidth = _boxWidth + 30;
  static const _rowHeight = _boxHeight + 14;
  static const _top = 26.0;

  Offset _place(BracketSlot slot) => Offset(
        16 + slot.column * _columnWidth,
        _top + slot.row * _rowHeight,
      );

  @override
  Widget build(BuildContext context) {
    final shape = playoffs.shape!;
    final t = LocaleService.instance.text;
    final muted = Elysium.mutedOf(context);
    // The final: every match of it, one under the other.
    final finals =
        playoffs.finals.isEmpty ? <TbaMatch?>[null] : playoffs.finals;
    final all = [...shape.slots, shape.last];
    final places = {for (final s in all) s.match: _place(s)};
    final bottom = [
      for (final p in places.values) p.dy + _boxHeight,
      places[shape.last.match]!.dy + finals.length * _rowHeight,
    ].reduce((a, b) => a > b ? a : b);
    final width = 16 + shape.last.column * _columnWidth + _boxWidth + 16;

    Widget label(String text, double left, double top) => Positioned(
          left: left,
          top: top,
          child: material.Text(
            t(text),
            style: TextStyle(color: muted, fontSize: 13),
          ),
        );

    return Directionality(
      textDirection: TextDirection.ltr,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: width,
          height: bottom + 8,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _Lines(
                    [
                      for (final s in all)
                        for (final (i, from) in [s.red, s.blue].indexed)
                          if (from.$1 == BracketFrom.winner)
                            (
                              places[from.$2]! +
                                  const Offset(_boxWidth, _boxHeight / 2 + 9),
                              places[s.match]! + Offset(0, i == 0 ? 34 : 58),
                            ),
                    ],
                    Theme.of(context).dividerColor,
                  ),
                ),
              ),
              label('Upper bracket', 16, 2),
              label(
                'Lower bracket',
                16,
                _top + shape.lowerRow * _rowHeight + 2,
              ),
              for (final s in shape.slots)
                Positioned(
                  left: places[s.match]!.dx,
                  top: places[s.match]!.dy,
                  width: _boxWidth,
                  height: _boxHeight,
                  child: _MatchBox(
                    playoffs: playoffs,
                    slot: s,
                    title: '${t('Match')} ${s.match}',
                    match: playoffs.bracket[s.match]?.lastOrNull,
                  ),
                ),
              for (final (i, m) in finals.indexed)
                Positioned(
                  left: places[shape.last.match]!.dx,
                  top: places[shape.last.match]!.dy + i * _rowHeight,
                  width: _boxWidth,
                  height: _boxHeight,
                  child: _MatchBox(
                    playoffs: playoffs,
                    slot: shape.last,
                    title: finals.length == 1
                        ? t('Final')
                        : '${t('Final')} ${i + 1}',
                    match: m,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The lines from a match to the one its winner plays in.
class _Lines extends CustomPainter {
  final List<(Offset, Offset)> lines;
  final Color color;
  _Lines(this.lines, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    for (final (from, to) in lines) {
      final middle = to.dx - 14;
      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..lineTo(middle, from.dy)
          ..lineTo(middle, to.dy)
          ..lineTo(to.dx, to.dy),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Lines old) => old.lines != lines || old.color != color;
}

/// A match of the bracket: its name and time, then red and blue with their
/// scores. The winner is bold.
class _MatchBox extends StatelessWidget {
  final Playoffs playoffs;
  final BracketSlot slot;
  final String title;
  final TbaMatch? match;

  const _MatchBox({
    required this.playoffs,
    required this.slot,
    required this.title,
    required this.match,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = Elysium.mutedOf(context);
    final dark = theme.brightness == Brightness.dark;
    final t = LocaleService.instance.text;
    final red = match?.redScore, blue = match?.blueScore;
    final done = red != null && blue != null;
    final own = AuthService.instance.currentUser?.teamNumber ?? 0;

    Widget side(
      List<int> played,
      (BracketFrom, int) from,
      Color color,
      int? score,
      bool won,
    ) {
      final alliance = played.isEmpty
          ? playoffs.comingFrom(from)
          : playoffs.allianceOf(played);
      final teams = played.isNotEmpty ? played : alliance?.teams ?? const [];
      final known = teams.isNotEmpty;
      final waiting = switch (from.$1) {
        BracketFrom.alliance => '${t('Alliance')} ${from.$2}',
        BracketFrom.winner => '${t('Winner of match')} ${from.$2}',
        BracketFrom.loser => '${t('Loser of match')} ${from.$2}',
      };
      final weight = won ? FontWeight.w700 : FontWeight.w500;
      return SizedBox(
        height: 23,
        child: Row(
          children: [
            SizedBox(
              width: 16,
              child: material.Text(
                known && (alliance?.number ?? 0) > 0
                    ? '${alliance!.number}'
                    : '',
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: known
                    ? material.Text.rich(
                        TextSpan(
                          style: TextStyle(
                            color: color,
                            fontSize: 13,
                            fontWeight: weight,
                          ),
                          children: [
                            for (final (i, team) in teams.indexed) ...[
                              if (i > 0) const TextSpan(text: '  '),
                              TextSpan(
                                text: '$team',
                                style: team == own
                                    ? const TextStyle(
                                        decoration: TextDecoration.underline)
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      )
                    : material.Text(
                        waiting,
                        textDirection: LocaleService.instance.isHebrew
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        style: TextStyle(color: muted, fontSize: 12.5),
                      ),
              ),
            ),
            if (score != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: material.Text(
                  '$score',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: weight,
                    color: won ? null : muted,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final time = match?.shownTime;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(Elysium.radius),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 19,
            child: Row(
              children: [
                Expanded(
                  child: material.Text(
                    title,
                    maxLines: 1,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
                if (time != null)
                  material.Text(
                    matchClock(time),
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
              ],
            ),
          ),
          side(
            match?.redTeams ?? const [],
            slot.red,
            dark ? AllianceText.redColorDark : AllianceText.redColor,
            red,
            done && red > blue,
          ),
          side(
            match?.blueTeams ?? const [],
            slot.blue,
            dark ? AllianceText.blueColorDark : AllianceText.blueColor,
            blue,
            done && blue > red,
          ),
        ],
      ),
    );
  }
}
