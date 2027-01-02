import 'dart:math';
import 'dart:ui' show ClipOp;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';

/// How high each bar is in [space]. null is a gap: nobody saw it, which is
/// not the same as 0, and a 0 still shows a small bar.
List<double?> barHeights(
  List<double?> values, {
  required double top,
  required double space,
}) =>
    [
      for (final v in values)
        v == null
            ? null
            : top <= 0
                ? 2
                : (v / top * space).clamp(min(2.0, space), space),
    ];

/// A graph with one bar for each team or match (V3.2), and a line for an
/// average. A tap on a bar (or the mouse over it) shows its number; a screen
/// reader hears all of them.
class BarsChart extends StatefulWidget {
  /// The name under each bar, and its number (null: not known).
  final List<(String, double?)> bars;
  final double? line;
  final String Function(num) format;

  /// Above the bars, until one is chosen.
  final String title;
  final String lineLabel;

  /// Something to say about a bar ("Only 1 match scouted").
  final String? Function(int bar)? note;

  /// The end of the scale (null: the highest bar).
  final double? top;
  final double height;

  /// The numbers stand on the bars, when they fit.
  final bool values;

  const BarsChart({
    super.key,
    required this.bars,
    this.line,
    required this.format,
    this.title = '',
    this.lineLabel = '',
    this.note,
    this.top,
    this.height = 110,
    this.values = false,
  });

  @override
  State<BarsChart> createState() => _BarsChartState();
}

class _BarsChartState extends State<BarsChart> {
  int? _picked;

  static String _t(String key) => LocaleService.instance.text(key);

  String _said(int i, {bool note = true}) {
    final (name, value) = widget.bars[i];
    final more = note ? widget.note?.call(i) : null;
    return '$name: ${value == null ? _t('No data') : widget.format(value)}'
        '${more == null ? '' : ' (${_t(more)})'}';
  }

  @override
  void didUpdateWidget(BarsChart old) {
    super.didUpdateWidget(old);
    if (old.bars.length != widget.bars.length) _picked = null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: LocaleService.instance,
        builder: (context, _) =>
            widget.bars.isEmpty ? const SizedBox.shrink() : _chart(context),
      );

  Widget _chart(BuildContext context) {
    final bars = widget.bars;
    final scheme = Theme.of(context).colorScheme;
    final muted = Elysium.mutedOf(context);
    final average = widget.line == null
        ? ''
        : '${_t(widget.lineLabel)} ${widget.format(widget.line!)}'.trim();
    final title = _t(widget.title);
    final picked = _picked;
    final top = widget.top ??
        [
          for (final (_, v) in bars) v ?? 0.0,
          widget.line ?? 0.0,
        ].reduce(max);
    return Semantics(
      container: true,
      label: [
        if (title.isNotEmpty) title,
        [for (var i = 0; i < bars.length; i++) _said(i)].join(', '),
        if (average.isNotEmpty) average,
      ].join('. '),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: m.Text(
                  picked == null ? title : _said(picked),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: picked == null ? muted : null,
                    fontWeight: picked == null ? null : FontWeight.w600,
                  ),
                ),
              ),
              if (average.isNotEmpty) ...[
                const SizedBox(width: 10),
                CustomPaint(
                  size: const Size(18, 2),
                  painter: _DashPainter(scheme.onSurface),
                ),
                const SizedBox(width: 5),
                m.Text(average, style: TextStyle(fontSize: 13, color: muted)),
              ],
            ]),
            const SizedBox(height: 6),
            LayoutBuilder(builder: (context, box) {
              // A few bars do not spread over a whole laptop.
              final width = min(box.maxWidth, bars.length * 64.0);
              final rtl = Directionality.of(context) == TextDirection.rtl;
              void pick(double x) {
                final at =
                    (x / width * bars.length).floor().clamp(0, bars.length - 1);
                final bar = rtl ? bars.length - 1 - at : at;
                if (bar != _picked) setState(() => _picked = bar);
              }

              final painter = _BarsPainter(
                names: [for (final (name, _) in bars) name],
                values: [for (final (_, v) in bars) v],
                texts: widget.values
                    ? [
                        for (final (_, v) in bars)
                          v == null ? '' : widget.format(v),
                      ]
                    : const [],
                line: widget.line,
                top: top,
                picked: picked,
                rtl: rtl,
                width: width,
                space: widget.height,
                bar: scheme.primary,
                ink: scheme.onSurface,
                base: Theme.of(context).dividerColor,
                text: DefaultTextStyle.of(context).style.copyWith(
                      fontSize: 11,
                      height: 1.1,
                      color: muted,
                      fontWeight: FontWeight.w400,
                    ),
                scaler: MediaQuery.textScalerOf(context),
              );
              return MouseRegion(
                onHover: (e) => pick(e.localPosition.dx),
                onExit: (_) => setState(() => _picked = null),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (e) => pick(e.localPosition.dx),
                  onHorizontalDragUpdate: (e) => pick(e.localPosition.dx),
                  child: CustomPaint(
                    key: const ValueKey('bars'),
                    size: Size(width, painter.height),
                    painter: painter,
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

/// The line of an average: short dashes in the color of the text.
void _dashes(Canvas canvas, double y, double width, Color color) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = 1.5;
  for (var x = 0.0; x < width; x += 10) {
    canvas.drawLine(Offset(x, y), Offset(min(x + 6, width), y), paint);
  }
}

class _DashPainter extends CustomPainter {
  final Color color;
  const _DashPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) =>
      _dashes(canvas, size.height / 2, size.width, color);

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

class _BarsPainter extends CustomPainter {
  final List<String> names;
  final List<double?> values;

  /// The numbers on the bars (empty: none).
  final List<String> texts;
  final double? line;
  final double top;
  final int? picked;
  final bool rtl;
  final double width;

  /// The height of the highest bar.
  final double space;
  final Color bar;
  final Color ink;
  final Color base;
  final TextStyle text;
  final TextScaler scaler;

  late final double _slot = width / names.length;
  late final List<TextPainter> _names = _fitting(names, turn: true);
  late final List<TextPainter> _texts = _fitting(texts, turn: false);

  /// The names stand upright: they are wider than their bar.
  bool _turned = false;

  _BarsPainter({
    required this.names,
    required this.values,
    required this.texts,
    required this.line,
    required this.top,
    required this.picked,
    required this.rtl,
    required this.width,
    required this.space,
    required this.bar,
    required this.ink,
    required this.base,
    required this.text,
    required this.scaler,
  });

  /// The texts when there is room for all of them, otherwise none: a few of
  /// them would look like the only ones.
  List<TextPainter> _fitting(List<String> all, {required bool turn}) {
    final laid = [
      for (final s in all)
        TextPainter(
          text: TextSpan(text: s, style: text),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout(),
    ];
    if (laid.isEmpty) return laid;
    if (laid.every((t) => t.width <= _slot - 4)) return laid;
    if (turn && laid.first.height <= _slot) {
      _turned = true;
      return laid;
    }
    return const [];
  }

  double get _above => _texts.isEmpty ? 2 : _texts.first.height + 3;

  double get _below => _names.isEmpty
      ? 1
      : 5 +
          (_turned
              ? _names.map((t) => t.width).reduce(max)
              : _names.first.height);

  double get height => _above + space + _below;

  @override
  void paint(Canvas canvas, Size size) {
    final floor = _above + space;
    final heights = barHeights(values, top: top, space: space);
    // Two pixels between bars, and never a thick block.
    final thick = min(24.0, max(1.0, _slot > 5 ? _slot - 2 : _slot * 0.7));
    final numbers = <Rect>[];
    for (var i = 0; i < names.length; i++) {
      final at = rtl ? names.length - 1 - i : i;
      final middle = (at + 0.5) * _slot;
      if (heights[i] case final h?) {
        final round = Radius.circular(min(min(4, thick / 2), h));
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(middle - thick / 2, floor - h, thick, h),
            topLeft: round,
            topRight: round,
          ),
          Paint()..color = picked == null || picked == i ? bar : bar.fade(0.4),
        );
        if (_texts.isNotEmpty) {
          final t = _texts[i];
          final place = Offset(middle - t.width / 2, floor - h - t.height - 2);
          t.paint(canvas, place);
          numbers.add((place & t.size).inflate(2));
        }
      }
      if (_names.isEmpty) continue;
      final name = _names[i];
      if (_turned) {
        canvas
          ..save()
          ..translate(middle, floor + 5 + name.width)
          ..rotate(-pi / 2);
        name.paint(canvas, Offset(0, -name.height / 2));
        canvas.restore();
      } else {
        name.paint(canvas, Offset(middle - name.width / 2, floor + 5));
      }
    }
    canvas.drawLine(
      Offset(0, floor + 0.5),
      Offset(size.width, floor + 0.5),
      Paint()
        ..color = base
        ..strokeWidth = 1,
    );
    if (line case final v? when top > 0) {
      // The line does not go through a number.
      canvas.save();
      for (final number in numbers) {
        canvas.clipRect(number, clipOp: ClipOp.difference);
      }
      _dashes(canvas, floor - v / top * space, size.width, ink);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}

/// A thin bar for the number of a team, with a mark where the average of the
/// event is. The numbers stand next to it as text.
class BarWithAverage extends StatelessWidget {
  final double share;
  final double average;
  const BarWithAverage({super.key, required this.share, required this.average});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: CustomPaint(
        size: const Size(double.infinity, 12),
        painter: _AveragePainter(
          share.clamp(0.0, 1.0),
          average.clamp(0.0, 1.0),
          rtl: Directionality.of(context) == TextDirection.rtl,
          bar: scheme.primary,
          track: Theme.of(context).brightness == Brightness.dark
              ? Elysium.darkRaisedNow
              : Elysium.surface2,
          ink: scheme.onSurface,
          behind: Theme.of(context).scaffoldBackgroundColor,
        ),
      ),
    );
  }
}

class _AveragePainter extends CustomPainter {
  final double share;
  final double average;
  final bool rtl;
  final Color bar;
  final Color track;
  final Color ink;
  final Color behind;
  const _AveragePainter(
    this.share,
    this.average, {
    required this.rtl,
    required this.bar,
    required this.track,
    required this.ink,
    required this.behind,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const round = Radius.circular(2);
    void part(double width, Color color) => canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(rtl ? size.width - width : 0, 3, width, 6),
            round,
          ),
          Paint()..color = color,
        );
    part(size.width, track);
    if (share > 0) part(size.width * share, bar);
    final x = (size.width * (rtl ? 1 - average : average))
        .clamp(2.0, max(2.0, size.width - 2));
    canvas
      ..drawRect(
          Rect.fromLTRB(x - 2, 0, x + 2, size.height), Paint()..color = behind)
      ..drawRect(
          Rect.fromLTRB(x - 1, 0, x + 1, size.height), Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_AveragePainter old) =>
      old.share != share ||
      old.average != average ||
      old.rtl != rtl ||
      old.bar != bar ||
      old.ink != ink;
}
