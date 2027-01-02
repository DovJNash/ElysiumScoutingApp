import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/form_file.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'question_editor.dart';
import 'question_form.dart';
import 'question_view.dart';

const _yellow = Color(0xFFFFD166);

/// The picture of a field question with its places marked on it.
class PlacesPicture extends StatelessWidget {
  final String image;
  final double width;
  final double height;
  final List<FormOption> options;
  final FormOption? selected;

  /// The place that is being drawn, in pixels of the picture.
  final Rect? drawing;

  const PlacesPicture({
    super.key,
    required this.image,
    required this.width,
    required this.height,
    required this.options,
    this.selected,
    this.drawing,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final x = box.maxWidth / max(1, width);
          final y = box.maxHeight / max(1, height);
          Widget mark(Rect r, String label, bool strong) => Positioned(
                left: r.left * x,
                top: r.top * y,
                width: r.width * x,
                height: r.height * y,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _yellow.withAlpha(strong ? 130 : 60),
                    border: Border.all(color: _yellow, width: strong ? 3 : 1.5),
                  ),
                  child: FittedBox(
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: m.Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          shadows: [Shadow(blurRadius: 3)],
                        ),
                      ),
                    ),
                  ),
                ),
              );
          return ClipRect(
            child: Stack(children: [
              Positioned.fill(child: FieldPicture(image)),
              for (final o in options)
                if (o.area case final a?)
                  mark(Rect.fromLTRB(a[0], a[1], a[2], a[3]), o.shown,
                      identical(o, selected)),
              if (drawing case final r?) mark(r, '', true),
            ]),
          );
        },
      );
}

/// Marking the places of a field question: drag a rectangle on the picture
/// and name it.
class FieldPlacesPage extends StatefulWidget {
  final String image;
  final double width;
  final double height;
  final List<FormOption> options;

  const FieldPlacesPage({
    super.key,
    required this.image,
    required this.width,
    required this.height,
    required this.options,
  });

  @override
  State<FieldPlacesPage> createState() => _FieldPlacesPageState();
}

class _FieldPlacesPageState extends State<FieldPlacesPage> {
  late final List<FormOption> _places = [...widget.options];
  FormOption? _selected;
  Offset? _from;
  Rect? _drawing;

  Future<FormText?> _askName(FormText now) async {
    final he = TextEditingController(text: now.he);
    final en = TextEditingController(text: now.en);
    final name = await showDialog<FormText>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name of the place'),
        content: SizedBox(width: 420, child: TextPair(he: he, en: en)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context)
                .pop(FormText(en.text.trim(), he.text.trim())),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(seconds: 1), () {
      he.dispose();
      en.dispose();
    });
    return name == null || name.isEmpty ? null : name;
  }

  /// A place that has a name but was not marked yet (a loaded form).
  FormOption? get _waiting => _places.where((o) => o.area == null).firstOrNull;

  Future<void> _add(Rect r) async {
    if (_waiting case final place?) {
      setState(() {
        _drawing = null;
        _places[_places.indexOf(place)] = place.copyWith(area: [
          for (final v in [r.left, r.top, r.right, r.bottom]) v.roundToDouble(),
        ]);
      });
      return;
    }
    final name = await _askName(FormText.empty);
    if (!mounted) return;
    setState(() => _drawing = null);
    if (name == null) return;
    final base = name.en.isNotEmpty ? name.en : name.he;
    var value = base;
    for (var n = 2; _places.any((o) => o.value == value); n++) {
      value = '$base $n';
    }
    setState(() {
      _selected = null;
      _places.add(FormOption(value, label: name, area: [
        for (final v in [r.left, r.top, r.right, r.bottom]) v.roundToDouble(),
      ]));
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: TopBar(title: const Text('Mark places')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: _waiting == null
                ? Text(
                    'Drag on the picture to mark a place. Tap a place to '
                    'change it.',
                    style: TextStyle(color: Elysium.mutedOf(context)),
                  )
                : m.Text(
                    LocaleService.instance
                        .text('Mark this place: {name}')
                        .replaceAll('{name}', _waiting!.shown),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Center(
                child: AspectRatio(
                  aspectRatio: max(1, widget.width) / max(1, widget.height),
                  child: LayoutBuilder(builder: (context, box) {
                    Offset inPicture(Offset p) => Offset(
                          (p.dx / box.maxWidth * widget.width)
                              .clamp(0, widget.width),
                          (p.dy / box.maxHeight * widget.height)
                              .clamp(0, widget.height),
                        );
                    return GestureDetector(
                      onPanStart: (d) => setState(() {
                        _from = inPicture(d.localPosition);
                        _selected = null;
                      }),
                      onPanUpdate: (d) => setState(() => _drawing =
                          Rect.fromPoints(_from!, inPicture(d.localPosition))),
                      onPanEnd: (_) {
                        final r = _drawing;
                        if (r == null ||
                            min(r.width, r.height) < widget.width * 0.015) {
                          setState(() => _drawing = null);
                        } else {
                          _add(r);
                        }
                      },
                      onTapUp: (d) {
                        final p = inPicture(d.localPosition);
                        setState(() => _selected = _places
                            .where((o) =>
                                o.area != null &&
                                Rect.fromLTRB(o.area![0], o.area![1],
                                        o.area![2], o.area![3])
                                    .contains(p))
                            .lastOrNull);
                      },
                      child: PlacesPicture(
                        image: widget.image,
                        width: widget.width,
                        height: widget.height,
                        options: _places,
                        selected: _selected,
                        drawing: _drawing,
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
          FormBottomBar(children: [
            if (_selected case final place?)
              Row(children: [
                Expanded(
                  child: m.Text(place.shown,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                TextButton(
                  onPressed: () async {
                    final name = await _askName(place.label);
                    if (name == null || !mounted) return;
                    setState(() {
                      final i = _places.indexOf(place);
                      _places[i] = _selected = place.copyWith(label: name);
                    });
                  },
                  child: const Text('Rename'),
                ),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Elysium.danger),
                  onPressed: () => setState(() {
                    _places.remove(place);
                    _selected = null;
                  }),
                  child: const Text('Remove'),
                ),
              ])
            else
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(_places),
                  child: m.Text(
                    '${LocaleService.instance.text('Done')} (${_places.length})',
                  ),
                ),
              ),
          ]),
        ]),
      );
}
