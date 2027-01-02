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

  /// The breaks go on in another picture when one would be higher than this.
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
  /// in Hebrew. [page] is how wide the picture is.
  double left(double start, double w, [double page = width]) =>
      rtl ? page - start - w : start;

  Future<List<Uint8List>> draw();

  /// The title and the line under it; returns where the rest begins.
  double heading(Canvas canvas, String title, int page, int pages,
      [double wide = width]) {
    final room = wide - edge * 2;
    final big =
        text(title, style(size: 46, weight: FontWeight.w600), room, lines: 2)
          ..paint(canvas, const Offset(edge, edge));
    final small = text(
      pages == 1 ? subtitle : '$subtitle · \u2066$page/$pages\u2069',
      style(size: 28, color: Elysium.muted),
      room,
      lines: 2,
    )..paint(canvas, Offset(edge, edge + big.height + 6));
    final y = edge + big.height + 6 + small.height + 22;
    big.dispose();
    small.dispose();
    return y;
  }

  /// [paint] draws on an endless page, [wide] wide, and returns where it ended.
  static Future<Uint8List> page(double Function(Canvas canvas) paint,
      [double wide = width]) async {
    final recorder = ui.PictureRecorder();
    final height = paint(Canvas(recorder));
    final content = recorder.endRecording();

    // A bit more than the width of a phone, so it is also sharp when zoomed.
    final scale = math.min(1.2, maxSide / math.max(height, wide));
    final w = math.min(maxSide, (wide * scale).round());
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
  /// 0: Super Scouting without a set robot. Only [name] is written then.
  final int team;
  final String name;

  /// Its alliance (null: it does not play in this match).
  final bool? red;
  const GridRobot({required this.team, this.name = '', this.red});
}

/// The matches of one picture.
class GridPart {
  final String title;

  /// Over the matches, for example "Qualification".
  final String corner;
  final List<({String number, String time})> matches;

  /// For every match what each person does in it (empty: a break).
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

/// Who scouts which robot (V3.2): a row for every match, a column for every
/// scout. Many scouts make the picture wider, for a phone on its side.
class PeopleGridPicture extends SavedPicture {
  final List<String> people;
  final List<GridPart> parts;
  final String nobodyLabel;

  const PeopleGridPicture({
    required super.title,
    required super.subtitle,
    required super.rtl,
    required this.people,
    required this.parts,
    required this.nobodyLabel,
  });

  static const _matches = 176.0;

  /// A column is at least this wide, for a name and the name of a robot.
  static const _narrow = 130.0;
  static const _pad = 9.0;
  static const _red = Color(0xFFD32F2F);
  static const _blue = Color(0xFF1E5BD8);
  static const _lightRed = Color(0xFFFBE3E3);
  static const _lightBlue = Color(0xFFE0E9FA);

  static Color _fill(GridRobot robot) => switch (robot.red) {
        true => _lightRed,
        false => _lightBlue,
        null => const Color(0xFFECEEF1),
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

  /// The number and the name of a robot. [plain]: only the number, in the
  /// color of its alliance.
  List<TextPainter> _robot(GridRobot robot, double room, {bool plain = false}) {
    final nameStyle = SavedPicture.style(size: _fit(robot.name, 27, room));
    TextPainter centered(String value, TextStyle style, int lines) =>
        text(value, style, room, lines: lines, align: TextAlign.center);
    return [
      if (robot.team > 0)
        centered(
          '\u2066${robot.team}\u2069',
          SavedPicture.style(
            size: 32,
            weight: FontWeight.w600,
            color: !plain
                ? Elysium.text
                : robot.red == true
                    ? _red
                    : _blue,
          ),
          1,
        ),
      if (robot.name.isNotEmpty && !plain)
        centered(_short(robot.name, nameStyle, room), nameStyle, 2),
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

  /// The people of each picture, as from and to. Several pictures get about
  /// the same size.
  static List<(int, int)> _split(List<double> sizes, double room) {
    final once = _cut(sizes, room);
    if (once.length == 1) return once;
    final all = sizes.fold(0.0, (a, b) => a + b);
    final even = _cut(
      sizes,
      math.min(room, all / once.length + sizes.reduce(math.max) / 2),
    );
    return even.length == once.length ? even : once;
  }

  static List<(int, int)> _cut(List<double> sizes, double room) {
    final parts = <(int, int)>[];
    var from = 0;
    var used = 0.0;
    for (final (i, size) in sizes.indexed) {
      if (i > from && used + size > room) {
        parts.add((from, i));
        from = i;
        used = 0;
      }
      used += size;
    }
    return parts..add((from, sizes.length));
  }

  /// The scouts, and at the end the robots that nobody scouts.
  int _columns(GridPart part) =>
      people.length + (part.nobody.any((robots) => robots.isNotEmpty) ? 1 : 0);

  @override
  Future<List<Uint8List>> draw() async {
    // First how many pictures there are.
    const room = SavedPicture.maxSide - SavedPicture.edge * 2 - _matches;
    final pages = [
      for (final part in parts)
        for (final (from, to)
            in _split(List.filled(_columns(part), _narrow), room))
          (part: part, from: from, to: to),
    ];
    return [
      for (final (i, page) in pages.indexed)
        await _draw(page.part, page.from, page.to, i + 1, pages.length),
    ];
  }

  Future<Uint8List> _draw(
      GridPart part, int from, int to, int page, int pages) {
    final wide = math.max(
      SavedPicture.width,
      SavedPicture.edge * 2 + _matches + _narrow * (to - from),
    );
    return SavedPicture.page(
      (canvas) => _paint(canvas, part, from, to, page, pages, wide),
      wide,
    );
  }

  /// The robots in a column of a match, each with its texts.
  List<(GridRobot, List<TextPainter>)> _cell(
      GridPart part, int match, int column, double room) {
    final nobody = column == people.length;
    return [
      for (final robot
          in nobody ? part.nobody[match] : part.cells[match][column])
        (robot, _robot(robot, room, plain: nobody)),
    ];
  }

  double _paint(Canvas canvas, GridPart part, int from, int to, int page,
      int pages, double wide) {
    var y = heading(canvas, part.title, page, pages, wide);
    final column =
        (wide - SavedPicture.edge * 2 - _matches) / math.max(1, to - from);
    final room = column - _pad;
    double columnStart(int i) =>
        SavedPicture.edge + _matches + column * (i - from);

    void put(TextPainter t, double start, double y) {
      t
        ..paint(canvas, Offset(left(start, t.width, wide), y))
        ..dispose();
    }

    void across() => canvas.drawLine(
          Offset(SavedPicture.edge, y),
          Offset(wide - SavedPicture.edge, y),
          SavedPicture.line(),
        );

    final top = y;
    across();
    // The scouts.
    final names = [
      for (var i = from; i < to; i++)
        if (i < people.length)
          text(
            '\u2068${people[i]}\u2069',
            SavedPicture.style(
                size: _fit(people[i], 28, room), weight: FontWeight.w600),
            room,
            lines: 2,
            align: TextAlign.center,
          )
        else
          text(
            nobodyLabel,
            SavedPicture.style(
                size: _fit(nobodyLabel, 28, room), color: Elysium.muted),
            room,
            lines: 2,
            align: TextAlign.center,
          ),
    ];
    final corner = text(
      part.corner,
      SavedPicture.style(
          size: _fit(part.corner, 28, _matches - 14), color: Elysium.muted),
      _matches - 14,
    );
    final head =
        names.fold(corner.height, (h, t) => math.max(h, t.height)) + _pad * 2;
    put(corner, SavedPicture.edge, y + (head - corner.height) / 2);
    for (final (i, name) in names.indexed) {
      put(name, columnStart(from + i) + _pad / 2, y + (head - name.height) / 2);
    }
    y += head;
    across();

    // The matches.
    for (final (row, match) in part.matches.indexed) {
      final cells = [
        for (var i = from; i < to; i++) _cell(part, row, i, room),
      ];
      var height = 88.0;
      for (final cell in cells) {
        height = math.max(
          height,
          cell.fold(0.0, (sum, robot) => sum + _tall(robot.$2) + _pad * 2),
        );
      }
      final number = text(
        '\u2066${match.number}\u2069',
        SavedPicture.style(size: 34, weight: FontWeight.w600),
        _matches - 14,
      );
      final time = match.time.isEmpty
          ? null
          : text(
              '\u2066${match.time}\u2069',
              SavedPicture.style(size: 27, color: Elysium.muted),
              _matches - 14,
            );
      final middle = y + (height - number.height - (time?.height ?? 0)) / 2;
      if (time != null) put(time, SavedPicture.edge, middle + number.height);
      put(number, SavedPicture.edge, middle);

      for (final (i, cell) in cells.indexed) {
        final start = columnStart(from + i);
        var cellY = y;
        for (final (n, (robot, texts)) in cell.indexed) {
          final tall = n == cell.length - 1
              ? y + height - cellY
              : _tall(texts) + _pad * 2;
          if (from + i < people.length) {
            canvas.drawRect(
              Rect.fromLTWH(left(start, column, wide), cellY, column, tall),
              Paint()..color = _fill(robot),
            );
          }
          var textY = cellY + (tall - _tall(texts)) / 2;
          for (final t in texts) {
            final h = t.height;
            put(t, start + _pad / 2, textY);
            textY += h;
          }
          cellY += tall;
        }
      }
      y += height;
      across();
    }

    for (var i = from; i < to; i++) {
      final x = left(columnStart(i), 0, wide);
      canvas.drawLine(Offset(x, top), Offset(x, y), SavedPicture.line());
    }
    return y + SavedPicture.edge;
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
