import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';

import '../models/form_file.dart';
import '../models/robot_spot.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'question_view.dart';

/// The robot of a red or blue alliance on the field.
Color robotColor(bool red) =>
    red ? const Color(0xFFD32F2F) : const Color(0xFF2B4FC7);

/// The field is shown turned a quarter to the right (V3.1.2): red's side is on
/// the left and blue's on the right. Only what is on the screen turns; the
/// saved places are still those of the picture itself, [height] pixels high.
Offset _onScreen(Offset place, double height) =>
    Offset(height - place.dy, place.dx);
Offset _onPicture(Offset shown, double height) =>
    Offset(shown.dy, height - shown.dx);

/// The picture of the field, turned like [_onScreen].
class _TurnedField extends StatelessWidget {
  final String image;
  const _TurnedField(this.image);

  @override
  Widget build(BuildContext context) =>
      RotatedBox(quarterTurns: 1, child: FieldPicture(image));
}

/// The starting position (V3, FTC): the robot is a box that is dragged
/// around the field, or put somewhere with a tap. It slides along the walls
/// of its own side and never stands in a place that is not allowed.
class RobotSpotPicker extends StatefulWidget {
  final FormQuestion question;
  final String picked;
  final ValueChanged<String> onPicked;

  /// The alliance of the robot (null: not known, so it is asked).
  final bool? red;
  final int team;

  /// Only show it.
  final bool readOnly;

  const RobotSpotPicker({
    super.key,
    required this.question,
    required this.picked,
    required this.onPicked,
    this.red,
    this.team = 0,
    this.readOnly = false,
  });

  @override
  State<RobotSpotPicker> createState() => _RobotSpotPickerState();
}

class _RobotSpotPickerState extends State<RobotSpotPicker> {
  bool? _asked;

  /// Between the finger and the middle of the robot while dragging, in
  /// pixels of the picture.
  Offset _grip = Offset.zero;

  RobotSpot? get _spot => RobotSpot.parse(widget.picked);
  bool? get _red => _spot?.red ?? widget.red ?? _asked;

  void _put(Offset point, bool red) {
    final spot = RobotSpot.closest(widget.question, point, red: red).toString();
    if (spot != widget.picked) widget.onPicked(spot);
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.question;
    final red = _red, spot = _spot;
    final width = max(1.0, q.imageWidth), height = max(1.0, q.imageHeight);
    // Before it was placed: next to the middle of its alliance wall.
    final shown = spot ??
        (red == null
            ? null
            : RobotSpot.closest(q, Offset(width / 2, red ? height : 0),
                red: red));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.red == null && !widget.readOnly) ...[
          // Red on the left like on the field, also in Hebrew.
          Row(textDirection: TextDirection.ltr, children: [
            for (final (side, label) in [
              (true, 'Red alliance'),
              (false, 'Blue alliance'),
            ]) ...[
              if (!side) const SizedBox(width: 6),
              Expanded(
                child: AnswerBlock(
                  label: label,
                  on: red == side,
                  color: robotColor(side),
                  onTap: () {
                    setState(() => _asked = side);
                    if (spot != null && spot.red != side) widget.onPicked('');
                  },
                ),
              ),
            ],
          ]),
          const SizedBox(height: 10),
        ],
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: AspectRatio(
              aspectRatio: height / width,
              child: LayoutBuilder(builder: (context, box) {
                final scale = box.maxWidth / height;
                final size = q.robot * scale;
                final middle = shown == null
                    ? null
                    : Offset(shown.x * width, shown.y * height);
                final at = middle == null ? null : _onScreen(middle, height);
                final field = ClipRRect(
                  borderRadius: BorderRadius.circular(Elysium.radius),
                  child: ColoredBox(
                    color: Colors.white,
                    child: Stack(children: [
                      Positioned.fill(child: _TurnedField(q.image)),
                      if (at != null && red != null)
                        Positioned(
                          left: at.dx * scale - size / 2,
                          top: at.dy * scale - size / 2,
                          width: size,
                          height: size,
                          child: Opacity(
                            opacity: spot == null ? 0.5 : 1,
                            child: RobotBox(red: red, team: widget.team),
                          ),
                        ),
                    ]),
                  ),
                );
                if (widget.readOnly || red == null || middle == null) {
                  return field;
                }
                Offset touched(Offset local) =>
                    _onPicture(local / scale, height);
                bool onRobot(Offset local) {
                  final d = touched(local) - middle;
                  // A bit more than the box: fingers are wide.
                  final reach = q.robot / 2 + 14 / scale;
                  return d.dx.abs() <= reach && d.dy.abs() <= reach;
                }

                return RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  gestures: {
                    _RobotDrag:
                        GestureRecognizerFactoryWithHandlers<_RobotDrag>(
                      _RobotDrag.new,
                      (drag) => drag
                        ..grabs = onRobot
                        ..dragStartBehavior = DragStartBehavior.down
                        ..onStart = (d) {
                          _grip = middle - touched(d.localPosition);
                          HapticFeedback.selectionClick();
                          // It stands in the right place already: touching
                          // it is enough.
                          if (spot == null) _put(middle, red);
                        }
                        ..onUpdate =
                            (d) => _put(touched(d.localPosition) + _grip, red),
                    ),
                    TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<
                        TapGestureRecognizer>(
                      TapGestureRecognizer.new,
                      (tap) => tap
                        ..onTapUp = (d) => _put(touched(d.localPosition), red),
                    ),
                  },
                  child: field,
                );
              }),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          spot != null
              ? spot.wall
              : red == null
                  ? 'Choose the alliance of the robot first.'
                  : 'Drag the robot to where it starts.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: spot == null ? null : FontWeight.w600,
            color: spot == null ? Elysium.mutedOf(context) : null,
          ),
        ),
      ],
    );
  }
}

/// Where a robot started in each of its matches, all turned to the red side
/// so the matches can be compared.
class RobotSpotsView extends StatelessWidget {
  final FormQuestion question;
  final List<RobotSpot> spots;
  const RobotSpotsView({
    super.key,
    required this.question,
    required this.spots,
  });

  @override
  Widget build(BuildContext context) {
    final width = max(1.0, question.imageWidth);
    final height = max(1.0, question.imageHeight);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: AspectRatio(
        aspectRatio: height / width,
        child: LayoutBuilder(builder: (context, box) {
          final scale = box.maxWidth / height;
          final size = question.robot * scale;
          return ClipRRect(
            borderRadius: BorderRadius.circular(Elysium.radius),
            child: ColoredBox(
              color: Colors.white,
              child: Stack(children: [
                Positioned.fill(child: _TurnedField(question.image)),
                for (final at in spots.map((s) => s.asRed).map((s) =>
                    _onScreen(Offset(s.x * width, s.y * height), height)))
                  Positioned(
                    left: at.dx * scale - size / 2,
                    top: at.dy * scale - size / 2,
                    width: size,
                    height: size,
                    child: const Opacity(
                      opacity: 0.55,
                      child: RobotBox(red: true),
                    ),
                  ),
              ]),
            ),
          );
        }),
      ),
    );
  }
}

/// Takes a touch that begins on the robot at once, so the page does not
/// scroll instead. Anywhere else on the field the page still scrolls.
class _RobotDrag extends PanGestureRecognizer {
  bool Function(Offset local) grabs = (_) => false;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      grabs(event.localPosition) && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

/// A robot on the field: a box in the color of its alliance.
class RobotBox extends StatelessWidget {
  final bool red;
  final int team;
  const RobotBox({super.key, required this.red, this.team = 0});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: robotColor(red),
          border: Border.all(color: Colors.black87, width: 1.5),
          borderRadius: BorderRadius.circular(3),
        ),
        child: team == 0
            ? null
            : Padding(
                padding: const EdgeInsets.all(3),
                child: FittedBox(
                  child: m.Text(
                    '$team',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
      );
}
