import 'dart:math';

import 'package:flutter/material.dart';

import '../services/pit_map_service.dart';
import '../theme/elysium_theme.dart';

/// A Nexus pit map (V1.5), drawn to fit its space; pinch to zoom. Each pit
/// shows its team number. Tapping a pit with a team calls [onTeam]. Teams in
/// [done] are green; [highlight] gets a red circle.
class PitMapView extends StatelessWidget {
  final PitMap map;
  final ValueChanged<int>? onTeam;
  final Set<int> done;
  final int? highlight;

  const PitMapView({
    super.key,
    required this.map,
    this.onTeam,
    this.done = const {},
    this.highlight,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final colors = _MapColors(
      pit: dark ? Elysium.darkRaisedNow : Colors.white,
      pitBorder: Elysium.mutedOf(context),
      done: Elysium.success.withValues(alpha: dark ? 0.45 : 0.25),
      text: theme.colorScheme.onSurface,
      muted: Elysium.mutedOf(context),
      area: Elysium.primary.withValues(alpha: 0.10),
      wall: theme.colorScheme.onSurface.withValues(alpha: 0.55),
      highlight: const Color(0xFFE53935),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : width * map.size.height / map.size.width;
        final scale = min(width / map.size.width, height / map.size.height);
        final canvas = Size(map.size.width * scale, map.size.height * scale);
        return InteractiveViewer(
          maxScale: 6,
          child: SizedBox(
            width: width,
            height: height,
            child: Center(
              child: GestureDetector(
                onTapUp: onTeam == null
                    ? null
                    : (details) {
                        final pit = map.pitAt(details.localPosition / scale);
                        final team = pit?.team;
                        if (team != null) onTeam!(team);
                      },
                child: CustomPaint(
                  size: canvas,
                  painter: _PitMapPainter(
                    map: map,
                    scale: scale,
                    colors: colors,
                    done: done,
                    highlight: highlight,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MapColors {
  final Color pit;
  final Color pitBorder;
  final Color done;
  final Color text;
  final Color muted;
  final Color area;
  final Color wall;
  final Color highlight;

  const _MapColors({
    required this.pit,
    required this.pitBorder,
    required this.done,
    required this.text,
    required this.muted,
    required this.area,
    required this.wall,
    required this.highlight,
  });
}

class _PitMapPainter extends CustomPainter {
  final PitMap map;
  final double scale;
  final _MapColors colors;
  final Set<int> done;
  final int? highlight;

  _PitMapPainter({
    required this.map,
    required this.scale,
    required this.colors,
    required this.done,
    required this.highlight,
  });

  Rect _r(Rect r) => Rect.fromLTWH(
        r.left * scale,
        r.top * scale,
        r.width * scale,
        r.height * scale,
      );

  void _text(
    Canvas canvas,
    String text,
    Rect box,
    Color color, {
    FontWeight weight = FontWeight.w600,
    bool number = false,
  }) {
    if (text.isEmpty) return;
    TextPainter layout(double fontSize) => TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(
              fontFamily: Elysium.font,
              color: color,
              fontSize: fontSize,
              fontWeight: weight,
            ),
          ),
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          maxLines: number ? 1 : 2,
        )..layout(
            // Names ("Pit admin", "Field") may be wider than their box, so
            // they stay readable on a small map.
            maxWidth: number ? double.infinity : max(box.width - 2, 70),
          );
    var fontSize = number
        ? (min(box.width, box.height) * 0.36).clamp(5.0, 15.0)
        : (min(box.width, box.height) * 0.3).clamp(9.0, 13.0);
    var painter = layout(fontSize);
    // A team number always fits on one line: smaller text for 5 digits.
    if (number && painter.width > box.width - 4) {
      fontSize = max(4.0, fontSize * (box.width - 4) / painter.width);
      painter = layout(fontSize);
    }
    painter.paint(
      canvas,
      box.center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint();
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (final area in map.areas) {
      final r = _r(area.rect);
      canvas.drawRect(r, fill..color = colors.area);
      canvas.drawRect(r, stroke..color = colors.muted);
      _text(canvas, area.label, r, colors.muted);
    }
    for (final wall in map.walls) {
      canvas.drawRect(_r(wall.rect), fill..color = colors.wall);
    }
    for (final label in map.labels) {
      _text(canvas, label.label, _r(label.rect), colors.muted,
          weight: FontWeight.w700);
    }
    for (final pit in map.pits) {
      final r = _r(pit.rect).deflate(0.5);
      final rounded = RRect.fromRectAndRadius(r, const Radius.circular(2));
      final team = pit.team;
      canvas.drawRRect(
        rounded,
        fill
          ..color =
              team != null && done.contains(team) ? colors.done : colors.pit,
      );
      canvas.drawRRect(rounded, stroke..color = colors.pitBorder);
      _text(canvas, team == null ? '' : '$team', r, colors.text, number: true);
    }
    final target = highlight == null ? null : map.pitOf(highlight!);
    if (target != null) {
      final r = _r(target.rect);
      canvas.drawCircle(
        r.center,
        max(r.width, r.height) * 0.85,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = colors.highlight,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PitMapPainter old) =>
      old.map != map ||
      old.scale != scale ||
      old.highlight != highlight ||
      old.done.length != done.length ||
      old.colors.pit != colors.pit;
}
