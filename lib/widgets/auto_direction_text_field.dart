import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/english_only.dart';

/// Right-to-left for text that starts with Hebrew or Arabic, left-to-right
/// for text that starts with Latin letters, null (the screen's direction)
/// while there is no letter yet.
TextDirection? textDirectionOf(String text) {
  for (final rune in text.runes) {
    if ((rune >= 0x0590 && rune <= 0x08FF) ||
        (rune >= 0xFB1D && rune <= 0xFDFF) ||
        (rune >= 0xFE70 && rune <= 0xFEFF)) {
      return TextDirection.rtl;
    }
    if ((rune >= 0x41 && rune <= 0x5A) ||
        (rune >= 0x61 && rune <= 0x7A) ||
        (rune >= 0xC0 && rune <= 0x24F)) {
      return TextDirection.ltr;
    }
  }
  return null;
}

/// A text box whose writing direction follows what is typed in it (V1.4.7).
///
/// In the Hebrew app every box was right-to-left, so English answers
/// ("MK4i, 2 motors.") came out scrambled: the punctuation and numbers
/// jumped to the wrong end. Now a box that starts with English is
/// left-to-right and one that starts with Hebrew is right-to-left.
class AutoDirectionTextField extends StatefulWidget {
  final TextEditingController controller;
  final InputDecoration decoration;
  final int? minLines;
  final int? maxLines;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final bool readOnly;

  /// Only the Hebrew of a form is not typed in English (V3.2).
  final bool englishOnly;

  const AutoDirectionTextField({
    super.key,
    required this.controller,
    this.decoration = const InputDecoration(),
    this.minLines,
    this.maxLines = 1,
    this.keyboardType,
    this.inputFormatters,
    this.textCapitalization = TextCapitalization.sentences,
    this.textInputAction,
    this.readOnly = false,
    this.englishOnly = true,
  });

  @override
  State<AutoDirectionTextField> createState() => _AutoDirectionTextFieldState();
}

class _AutoDirectionTextFieldState extends State<AutoDirectionTextField> {
  TextDirection? _direction;

  @override
  void initState() {
    super.initState();
    _direction = textDirectionOf(widget.controller.text);
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant AutoDirectionTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
      _direction = textDirectionOf(widget.controller.text);
    }
  }

  void _onText() {
    final next = textDirectionOf(widget.controller.text);
    if (next != _direction && mounted) setState(() => _direction = next);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final multiline = (widget.maxLines ?? 2) > 1;
    return TextField(
      controller: widget.controller,
      decoration: widget.decoration,
      minLines: widget.minLines,
      maxLines: widget.maxLines,
      keyboardType: widget.keyboardType ??
          (multiline ? TextInputType.multiline : TextInputType.text),
      inputFormatters: [
        if (widget.englishOnly) const EnglishOnly(),
        ...?widget.inputFormatters,
      ],
      textCapitalization: widget.textCapitalization,
      textInputAction: widget.textInputAction,
      readOnly: widget.readOnly,
      textDirection: _direction,
      // Keep the text at the start of its own direction.
      textAlign: TextAlign.start,
    );
  }
}
