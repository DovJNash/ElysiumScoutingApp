import 'dart:math';
import 'dart:ui';

import 'form_file.dart';

/// Where a robot starts on the field (V3, FTC): a box that is dragged on
/// the field picture. It always stands in a legal place: against a wall, on
/// the side of its own alliance, and not touching the marked places of the
/// question (the Garden, the Flowers, the parking area).
///
/// The picture has red's side at the bottom and blue's at the top; blue's
/// side is red's turned around. The screen shows it turned a quarter to the
/// right; the places here are always those of the picture itself.
class RobotSpot {
  /// The middle of the robot, as a part (0..1) of the picture.
  final double x;
  final double y;
  const RobotSpot(this.x, this.y);

  bool get red => y >= 0.5;

  /// What is saved in the form: "0.064,0.900".
  @override
  String toString() => '${x.toStringAsFixed(3)},${y.toStringAsFixed(3)}';

  static RobotSpot? parse(String text) {
    final parts = text.split(',');
    if (parts.length != 2) return null;
    final x = double.tryParse(parts[0]), y = double.tryParse(parts[1]);
    if (x == null || y == null || x < 0 || x > 1 || y < 0 || y > 1) return null;
    return RobotSpot(x, y);
  }

  /// The same place seen from red's side, to compare the starts of a robot
  /// in both alliances.
  RobotSpot get asRed => red ? this : RobotSpot(1 - x, 1 - y);

  /// The wall it stands at, as its drivers see it.
  String get wall {
    final spot = asRed;
    final left = spot.x, right = 1 - spot.x, near = 1 - spot.y;
    if (near <= left && near <= right) return 'Alliance wall';
    return left <= right ? 'Left wall' : 'Right wall';
  }

  /// The legal place closest to [point] (in picture pixels).
  static RobotSpot closest(FormQuestion q, Offset point, {required bool red}) {
    final width = q.imageWidth, height = q.imageHeight, half = q.robot / 2;
    Offset? best;
    for (final (from, to) in _walls(q, red)) {
      final place = Offset(
        point.dx.clamp(from.dx, to.dx),
        point.dy.clamp(from.dy, to.dy),
      );
      if (best == null ||
          (place - point).distanceSquared < (best - point).distanceSquared) {
        best = place;
      }
    }
    best ??= Offset(width / 2, red ? height - half : half);
    return RobotSpot(best.dx / width, best.dy / height);
  }

  /// Whether the box may stand here.
  static bool isLegal(FormQuestion q, RobotSpot spot) {
    final at = Offset(spot.x * q.imageWidth, spot.y * q.imageHeight);
    final near = closest(q, at, red: spot.red);
    return (Offset(near.x * q.imageWidth, near.y * q.imageHeight) - at)
            .distance <
        1.5;
  }

  /// The lines the middle of the robot may be on.
  static List<(Offset, Offset)> _walls(FormQuestion q, bool red) {
    final width = q.imageWidth, height = q.imageHeight, half = q.robot / 2;
    final top = red ? height / 2 + half : half;
    final bottom = red ? height - half : height / 2 - half;
    final blocked = [
      for (final o in q.options)
        if (o.area case final a?) Rect.fromLTRB(a[0], a[1], a[2], a[3]),
    ];

    // The free parts of a line from [from] to [to]: without the places that
    // the box would touch. [hits] is the part of the line a place covers.
    List<(double, double)> free(
        double from, double to, (double, double)? Function(Rect) hits) {
      var parts = [(from, to)];
      for (final place in blocked) {
        final hit = hits(place);
        if (hit == null) continue;
        final (start, end) = (hit.$1 - half - 1, hit.$2 + half + 1);
        parts = [
          for (final (a, b) in parts) ...[
            if (min(b, start) >= a) (a, min(b, start)),
            if (max(a, end) <= b) (max(a, end), b),
          ],
        ];
      }
      return parts;
    }

    List<(Offset, Offset)> sideways(double x) => [
          for (final (a, b) in free(
              top,
              bottom,
              (r) => r.left <= x + half && r.right >= x - half
                  ? (r.top, r.bottom)
                  : null))
            (Offset(x, a), Offset(x, b)),
        ];
    final wall = red ? height - half : half;
    return [
      ...sideways(half),
      ...sideways(width - half),
      for (final (a, b) in free(
          half,
          width - half,
          (r) => r.top <= wall + half && r.bottom >= wall - half
              ? (r.left, r.right)
              : null))
        (Offset(a, wall), Offset(b, wall)),
    ];
  }
}
