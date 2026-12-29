import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../theme/elysium_theme.dart';

/// A picture that is saved to the phone and sent to the team (V3.1.2). It is
/// drawn off the screen for the width of a phone: always light, in the app's
/// own font. A long event is split over several pictures.
abstract class SavedPicture {
  final String title;

  /// Under the title; several pictures also get "1/2" there.
  final String subtitle;
  final bool rtl;

  const SavedPicture({
    required this.title,
    required this.subtitle,
    required this.rtl,
  });

  static const width = 1080.0;
  static const edge = 32.0;
  static const inner = width - edge * 2;

  /// No side is longer than this, in pixels: phones cannot open more.
  static const maxSide = 4096;

  /// People go on in another picture when one would be higher than this.
  static const maxHeight = 3200.0;

  static TextStyle style({
    double size = 30,
    FontWeight weight = FontWeight.w400,
    Color color = Elysium.text,
  }) =>
      TextStyle(
        fontFamily: Elysium.font,
        fontSize: size,
        height: 1.2,
        fontWeight: weight,
        color: color,
      );

  TextPainter text(
    String value,
    TextStyle style,
    double room, {
    int? lines,
    TextAlign align = TextAlign.start,
  }) =>
      TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        textAlign: align,
        maxLines: lines,
        ellipsis: lines == null ? null : '\u2026',
      )..layout(minWidth: room, maxWidth: room);

  /// Where something [w] wide goes when it starts at [start], from the right
  /// in Hebrew.
  double left(double start, double w) => rtl ? width - start - w : start;

  Future<List<Uint8List>> draw();

  /// The title and the line under it; returns where the rest begins.
  double heading(Canvas canvas, String title, int page, int pages) {
    final big =
        text(title, style(size: 46, weight: FontWeight.w600), inner, lines: 2)
          ..paint(canvas, const Offset(edge, edge));
    final small = text(
      pages == 1 ? subtitle : '$subtitle · \u2066$page/$pages\u2069',
      style(size: 28, color: Elysium.muted),
      inner,
      lines: 2,
    )..paint(canvas, Offset(edge, edge + big.height + 6));
    final y = edge + big.height + 6 + small.height + 22;
    big.dispose();
    small.dispose();
    return y;
  }

  /// [paint] draws on an endless page and returns where it ended.
  static Future<Uint8List> page(double Function(Canvas canvas) paint) async {
    final recorder = ui.PictureRecorder();
    final height = paint(Canvas(recorder));
    final content = recorder.endRecording();

    // A bit more than the width of a phone, so it is also sharp when zoomed.
    final scale = math.min(1.2, maxSide / height);
    final w = (width * scale).round();
    final h = math.min(maxSide, (height * scale).ceil());
    final whole = ui.PictureRecorder();
    Canvas(whole)
      ..drawRect(
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Paint()..color = const Color(0xFFFFFFFF),
      )
      ..scale(scale)
      ..drawPicture(content);
    final picture = whole.endRecording();
    final image = await picture.toImage(w, h);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    content.dispose();
    picture.dispose();
    image.dispose();
    return bytes!.buffer.asUint8List();
  }

  static Paint line([double thick = 1.5]) => Paint()
    ..color = Elysium.border
    ..strokeWidth = thick;
}

/// A robot in the [PeopleGridPicture].
class GridRobot {
  /// 0: Super Scouting without a set robot.
  final int team;
  final String name;

  /// Its alliance (null: it does not play in this match).
  final bool? red;
  final bool isSuper;
  const GridRobot({
    required this.team,
    this.name = '',
    this.red,
    this.isSuper = false,
  });
}

/// The matches of one picture.
class GridPart {
  final String title;

  /// Over the names, for example "Qualification".
  final String corner;
  final List<({String number, String time})> matches;

  /// For every person what they do in each match (empty: a break).
  final List<List<List<GridRobot>>> cells;

  /// The robots of each match that nobody scouts.
  final List<List<GridRobot>> nobody;
  const GridPart({
    required this.title,
    required this.corner,
    required this.matches,
    required this.cells,
    required this.nobody,
  });
}

/// Who scouts which robot: a row for every person, a column for every match.
/// Normal scouting is light, Super Scouting is dark and says so.
class PeopleGridPicture extends SavedPicture {
  final List<String> people;
  final List<GridPart> parts;
  final String normalLabel;
  final String superLabel;
  final String superMark;
  final String nobodyLabel;

  const PeopleGridPicture({
    required super.title,
    required super.subtitle,
    required super.rtl,
    required this.people,
    required this.parts,
    required this.normalLabel,
    required this.superLabel,
    required this.superMark,
    required this.nobodyLabel,
  });

  static const _names = 176.0;
  static const _pad = 9.0;
  static const _white = Color(0xFFFFFFFF);
  static const _red = Color(0xFFD32F2F);
  static const _blue = Color(0xFF1E5BD8);
  static const _lightRed = Color(0xFFFBE3E3);
  static const _lightBlue = Color(0xFFE0E9FA);

  static Color _fill(GridRobot robot) => switch (robot.red) {
        true => robot.isSuper ? _red : _lightRed,
        false => robot.isSuper ? _blue : _lightBlue,
        null => robot.isSuper ? Elysium.muted : const Color(0xFFECEEF1),
      };

  /// A bit smaller when a word would be cut in the middle.
  double _fit(String value, double size, double room) {
    var widest = 0.0;
    for (final word in value.split(RegExp(r'\s+'))) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: SavedPicture.style(size: size)),
        textDirection: TextDirection.ltr,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest < room ? size : math.max(18, size * (room - 1) / widest);
  }

  List<TextPainter> _robot(GridRobot robot, double room, {bool plain = false}) {
    final color = plain
        ? (robot.red == true ? _red : _blue)
        : robot.isSuper
            ? _white
            : Elysium.text;
    final nameStyle = SavedPicture.style(
      size: _fit(robot.name, 27, room),
      color: plain ? Elysium.muted : color,
    );
    TextPainter centered(String value, TextStyle style, int lines) =>
        text(value, style, room, lines: lines, align: TextAlign.center);
    return [
      if (robot.team > 0)
        centered(
          '\u2066${robot.team}\u2069',
          SavedPicture.style(size: 32, weight: FontWeight.w600, color: color),
          1,
        ),
      if (robot.name.isNotEmpty)
        centered(_short(robot.name, nameStyle, room), nameStyle, 2),
      if (robot.isSuper)
        centered(
          superMark,
          SavedPicture.style(size: 27, weight: FontWeight.w600, color: color),
          1,
        ),
    ];
  }

  /// [name] in two lines; a longer one ends after a whole word.
  static String _short(String name, TextStyle style, double room) {
    final words = name.trim().split(RegExp(r'\s+'));
    for (var n = words.length; n > 0; n--) {
      // Signs left at the end say nothing ("Glue Gun &").
      while (n > 1 &&
          !RegExp(r'[\p{L}\d]', unicode: true).hasMatch(words[n - 1])) {
        if (n == words.length) break;
        n--;
      }
      final some = words.take(n).join(' ');
      final value = '\u2068$some${n < words.length ? '\u2026' : ''}\u2069';
      final painter = TextPainter(
        text: TextSpan(text: value, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 2,
      )..layout(maxWidth: room);
      final fits = !painter.didExceedMaxLines;
      painter.dispose();
      if (fits || n == 1) return value;
    }
    return name;
  }

  static double _tall(List<TextPainter> texts) =>
      texts.fold(0.0, (sum, t) => sum + t.height);

  /// The people of each picture of a part, as from and to. Several pictures
  /// get about the same height.
  static List<(int, int)> _split(List<double> heights, double room) {
    final once = _cut(heights, room);
    if (once.length == 1) return once;
    final all = heights.fold(0.0, (a, b) => a + b);
    final even = _cut(
      heights,
      math.min(room, all / once.length + heights.reduce(math.max) / 2),
    );
    return even.length == once.length ? even : once;
  }

  static List<(int, int)> _cut(List<double> heights, double room) {
    final parts = <(int, int)>[];
    var from = 0;
    var used = 0.0;
    for (final (i, height) in heights.indexed) {
      if (i > from && used + height > room) {
        parts.add((from, i));
        from = i;
        used = 0;
      }
      used += height;
    }
    return parts..add((from, heights.length));
  }

  @override
  Future<List<Uint8List>> draw() async {
    // First how high everything is, to know how many pictures there are.
    final pages = <({GridPart part, List<double> heights, int from, int to})>[];
    for (final part in parts) {
      final heights = [
        for (var i = 0; i < people.length; i++) _heightOf(part, i),
      ];
      final split = _split(heights, SavedPicture.maxHeight - 700);
      for (final (from, to) in split) {
        pages.add((part: part, heights: heights, from: from, to: to));
      }
    }
    return [
      for (final (i, page) in pages.indexed)
        await SavedPicture.page(
          (canvas) => _paint(
            canvas,
            page.part,
            page.heights,
            page.from,
            page.to,
            page: i + 1,
            pages: pages.length,
          ),
        ),
    ];
  }

  double _column(GridPart part) =>
      (SavedPicture.inner - _names) / part.matches.length;

  TextPainter _name(String name) => text(
        '\u2068$name\u2069',
        SavedPicture.style(size: _fit(name, 30, _names - 14)),
        _names - 14,
        lines: 2,
      );

  double _heightOf(GridPart part, int person) {
    final room = _column(part) - _pad;
    final name = _name(people[person]);
    var height = math.max(64.0, name.height + _pad * 2);
    name.dispose();
    for (final cell in part.cells[person]) {
      var all = 0.0;
      for (final robot in cell) {
        final texts = _robot(robot, room);
        all += _tall(texts) + _pad * 2;
        for (final t in texts) {
          t.dispose();
        }
      }
      height = math.max(height, all);
    }
    return height;
  }

  double _paint(
    Canvas canvas,
    GridPart part,
    List<double> heights,
    int from,
    int to, {
    required int page,
    required int pages,
  }) {
    var y = heading(canvas, part.title, page, pages);
    y = _legend(canvas, y);
    final column = _column(part);
    final room = column - _pad;
    double columnStart(int i) => SavedPicture.edge + _names + column * i;

    void put(TextPainter t, double start, double y) {
      t
        ..paint(canvas, Offset(left(start, t.width), y))
        ..dispose();
    }

    void across([double thick = 1.5]) => canvas.drawLine(
          Offset(SavedPicture.edge, y),
          Offset(SavedPicture.width - SavedPicture.edge, y),
          SavedPicture.line(thick),
        );

    final top = y;
    across();
    // The matches.
    put(
      text(part.corner, SavedPicture.style(size: 28, color: Elysium.muted),
          _names - 14),
      SavedPicture.edge,
      y + 26,
    );
    for (final (i, match) in part.matches.indexed) {
      put(
        text('\u2066${match.number}\u2069',
            SavedPicture.style(size: 34, weight: FontWeight.w600), column,
            align: TextAlign.center),
        columnStart(i),
        y + (match.time.isEmpty ? 24 : 6),
      );
      if (match.time.isEmpty) continue;
      put(
        text('\u2066${match.time}\u2069',
            SavedPicture.style(size: 27, color: Elysium.muted), column,
            align: TextAlign.center),
        columnStart(i),
        y + 47,
      );
    }
    y += 88;
    across();

    // The people.
    for (var person = from; person < to; person++) {
      final height = heights[person];
      final name = _name(people[person]);
      put(name, SavedPicture.edge, y + (height - name.height) / 2);
      for (final (i, cell) in part.cells[person].indexed) {
        var cellY = y;
        for (final (n, robot) in cell.indexed) {
          final texts = _robot(robot, room);
          final tall = n == cell.length - 1
              ? y + height - cellY
              : _tall(texts) + _pad * 2;
          canvas.drawRect(
            Rect.fromLTWH(left(columnStart(i), column), cellY, column, tall),
            Paint()..color = _fill(robot),
          );
          var textY = cellY + (tall - _tall(texts)) / 2;
          for (final t in texts) {
            final h = t.height;
            put(t, columnStart(i) + _pad / 2, textY);
            textY += h;
          }
          cellY += tall;
        }
      }
      y += height;
      across();
    }

    // The robots that nobody scouts.
    if (to == people.length && part.nobody.any((robots) => robots.isNotEmpty)) {
      canvas.drawLine(
        Offset(SavedPicture.edge, y),
        Offset(SavedPicture.width - SavedPicture.edge, y),
        Paint()
          ..color = Elysium.text
          ..strokeWidth = 3,
      );
      put(
        text(nobodyLabel, SavedPicture.style(size: 28, weight: FontWeight.w600),
            _names - 14),
        SavedPicture.edge,
        y + 14,
      );
      var bottom = y + 90;
      for (final (i, robots) in part.nobody.indexed) {
        var textY = y + 12;
        for (final robot in robots) {
          for (final t in _robot(robot, room, plain: true)) {
            final h = t.height;
            put(t, columnStart(i) + _pad / 2, textY);
            textY += h;
          }
          textY += 12;
        }
        bottom = math.max(bottom, textY);
      }
      y = bottom;
      across();
    }

    for (var i = 0; i < part.matches.length; i++) {
      final x = left(columnStart(i), 0);
      canvas.drawLine(Offset(x, top), Offset(x, y), SavedPicture.line());
    }
    return y + SavedPicture.edge;
  }

  /// Light: normal scouting. Dark: Super Scouting.
  double _legend(Canvas canvas, double y) {
    var start = SavedPicture.edge;
    for (final (label, red, blue) in [
      (normalLabel, _lightRed, _lightBlue),
      (superLabel, _red, _blue),
    ]) {
      for (final color in [red, blue]) {
        canvas.drawRect(
          Rect.fromLTWH(left(start, 30), y + 3, 30, 30),
          Paint()..color = color,
        );
        start += 30;
      }
      start += 12;
      final t = TextPainter(
        text: TextSpan(text: label, style: SavedPicture.style(size: 28)),
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      )..layout();
      t.paint(canvas, Offset(left(start, t.width), y));
      start += t.width + 40;
      t.dispose();
    }
    return y + 54;
  }
}

/// A name in each row and next to it short texts, such as the breaks "4–5".
class NumbersPicture extends SavedPicture {
  /// The groups have a name when there is more than one ("Playoffs").
  final List<
      ({
        String name,
        List<({String label, List<String> numbers})> groups,
      })> rows;

  /// For a group without numbers.
  final String none;

  const NumbersPicture({
    required super.title,
    required super.subtitle,
    required super.rtl,
    required this.rows,
    required this.none,
  });

  static const _names = 270.0;
  static const _perLine = 5;
  static const _lineHeight = 46.0;
  static const _pad = 14.0;

  static int _lines(({String label, List<String> numbers}) group) =>
      (group.label.isEmpty ? 0 : 1) +
      math.max(1, (group.numbers.length / _perLine).ceil());

  static double _height(int row, List<List<int>> lines) =>
      lines[row].fold(0, (sum, n) => sum + n) * _lineHeight + _pad * 2;

  @override
  Future<List<Uint8List>> draw() async {
    final lines = [
      for (final row in rows) [for (final g in row.groups) _lines(g)],
    ];
    final split = PeopleGridPicture._split(
      [for (var i = 0; i < rows.length; i++) _height(i, lines)],
      SavedPicture.maxHeight - 300,
    );
    return [
      for (final (page, (from, to)) in split.indexed)
        await SavedPicture.page((canvas) {
          var y = heading(canvas, title, page + 1, split.length);
          void across() => canvas.drawLine(
                Offset(SavedPicture.edge, y),
                Offset(SavedPicture.width - SavedPicture.edge, y),
                SavedPicture.line(),
              );
          void put(TextPainter t, double start, double y) => t
            ..paint(canvas, Offset(left(start, t.width), y))
            ..dispose();

          across();
          const slot = (SavedPicture.inner - _names) / _perLine;
          for (var i = from; i < to; i++) {
            var textY = y + _pad;
            put(
              text('\u2068${rows[i].name}\u2069', SavedPicture.style(size: 34),
                  _names - 16,
                  lines: 1),
              SavedPicture.edge,
              textY,
            );
            for (final group in rows[i].groups) {
              const start = SavedPicture.edge + _names;
              const all = SavedPicture.inner - _names;
              if (group.label.isNotEmpty) {
                put(
                  text(group.label,
                      SavedPicture.style(size: 28, color: Elysium.muted), all),
                  start,
                  textY + 6,
                );
                textY += _lineHeight;
              }
              if (group.numbers.isEmpty) {
                put(
                  text(none, SavedPicture.style(size: 32, color: Elysium.muted),
                      all),
                  start,
                  textY,
                );
                textY += _lineHeight;
              }
              for (final (n, number) in group.numbers.indexed) {
                put(
                  text(number, SavedPicture.style(size: 34), slot),
                  start + slot * (n % _perLine),
                  textY + n ~/ _perLine * _lineHeight,
                );
              }
              textY += (group.numbers.length / _perLine).ceil() * _lineHeight;
            }
            y += _height(i, lines);
            across();
          }
          return y + SavedPicture.edge;
        }),
    ];
  }
}
