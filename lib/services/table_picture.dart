import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../theme/elysium_theme.dart';

/// A column of a [TablePicture].
typedef PictureColumn = ({String label, double width, Color? color});

/// A whole table as PNG pictures (V3), drawn off the screen: always light, in
/// the app's own font. A long table is split over several pictures, because
/// phones cannot open a very large one.
class TablePicture {
  final String title;

  /// Under the title; several pictures also get "1/2" there.
  final String subtitle;
  final List<PictureColumn> columns;

  /// A cell for every column.
  final List<List<TextSpan>> rows;
  final bool rtl;

  const TablePicture({
    required this.title,
    required this.subtitle,
    required this.columns,
    required this.rows,
    required this.rtl,
  });

  /// No side is longer than this, in pixels.
  static const maxSide = 4096;

  /// Sharp enough to zoom in on a phone.
  static const _scale = 2.0;

  static const _edge = 24.0;
  static const _cellX = 8.0;
  static const _cellY = 7.0;

  static TextStyle style({
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color color = Elysium.text,
  }) =>
      TextStyle(
        fontFamily: Elysium.font,
        fontSize: size,
        height: 1.3,
        fontWeight: weight,
        color: color,
      );

  double get _width =>
      _edge * 2 + columns.fold(0.0, (sum, column) => sum + column.width);

  TextPainter _text(InlineSpan span, double width) => TextPainter(
        text: span,
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      )..layout(minWidth: width, maxWidth: width);

  Future<List<Uint8List>> draw() async {
    final width = _width;
    final scale = math.min(_scale, maxSide / width);
    final inner = width - _edge * 2;

    final heading = _text(
      TextSpan(
        text: '\u2068$title\u2069',
        style: style(size: 24, weight: FontWeight.w700),
      ),
      inner,
    );
    final labels = [
      for (final c in columns)
        _text(
          TextSpan(
            text: c.label,
            style: style(
              weight: FontWeight.w700,
              color: c.color ?? Elysium.text,
            ),
          ),
          c.width - _cellX * 2,
        ),
    ];
    final cells = [
      for (final row in rows)
        [
          for (final (i, span) in row.indexed)
            _text(span, columns[i].width - _cellX * 2),
        ],
    ];
    double tallest(List<TextPainter> texts) =>
        texts.fold(0.0, (most, t) => math.max(most, t.height)) + _cellY * 2;
    final labelHeight = tallest(labels);
    final heights = [for (final row in cells) tallest(row)];
    const subtitleHeight = 32.0;
    final top = _edge + heading.height + subtitleHeight + labelHeight;

    // How many rows go in each picture. When there are several, they get
    // about the same height.
    final room = maxSide / scale - top - _edge;
    List<int> split(double limit) {
      final counts = <int>[0];
      var used = 0.0;
      for (final height in heights) {
        if (counts.last > 0 && used + height > limit) {
          counts.add(0);
          used = 0;
        }
        counts.last++;
        used += height;
      }
      return counts;
    }

    var counts = split(room);
    if (counts.length > 1) {
      final all = heights.fold(0.0, (a, b) => a + b);
      final even = all / counts.length + heights.reduce(math.max);
      counts = split(math.min(room, even));
    }

    final pictures = <Uint8List>[];
    var row = 0;
    for (final (page, count) in counts.indexed) {
      final shown = [for (var i = row; i < row + count; i++) i];
      row += count;
      final height =
          top + shown.fold(0.0, (sum, i) => sum + heights[i]) + _edge;
      final w = (width * scale).round();
      final h = math.min(maxSide, (height * scale).ceil());

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawRect(
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          Paint()..color = const Color(0xFFFFFFFF),
        )
        ..scale(scale);
      final line = Paint()
        ..color = Elysium.border
        ..strokeWidth = 1;

      var y = _edge;
      heading.paint(canvas, Offset(_edge, y));
      y += heading.height;
      final under = _text(
        TextSpan(
          text: counts.length == 1
              ? subtitle
              : '$subtitle · \u2066${page + 1}/${counts.length}\u2069',
          style: style(color: Elysium.muted),
        ),
        inner,
      );
      under.paint(canvas, Offset(_edge, y + 2));
      under.dispose();
      y += subtitleHeight;

      void drawRow(List<TextPainter> texts, double height) {
        var x = rtl ? width - _edge : _edge;
        for (final (i, text) in texts.indexed) {
          final column = columns[i].width;
          if (rtl) x -= column;
          text.paint(canvas, Offset(x + _cellX, y + _cellY));
          if (!rtl) x += column;
        }
        y += height;
        canvas.drawLine(Offset(_edge, y), Offset(width - _edge, y), line);
      }

      drawRow(labels, labelHeight);
      for (final i in shown) {
        drawRow(cells[i], heights[i]);
      }

      final picture = recorder.endRecording();
      final image = await picture.toImage(w, h);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      image.dispose();
      pictures.add(bytes!.buffer.asUint8List());
    }

    heading.dispose();
    for (final text in [...labels, for (final r in cells) ...r]) {
      text.dispose();
    }
    return pictures;
  }
}
