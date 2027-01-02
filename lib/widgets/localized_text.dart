import 'package:flutter/material.dart' as material;

import '../services/locale_service.dart';

/// An English sentence on a Hebrew page (V3.2): it reads from the left, so its
/// full stop comes at its end, and stays at the right side of the page.
bool isEnglishSentence(String text) =>
    LocaleService.instance.isHebrew &&
    RegExp(r'[A-Za-z][^\u0590-\u05FF\u2066-\u2069]*[.!?]\s*$').hasMatch(text) &&
    !RegExp(r'[\u0590-\u05FF\u2066-\u2069]').hasMatch(text);

class Text extends material.StatelessWidget {
  final String data;
  final material.TextStyle? style;
  final material.TextAlign? textAlign;
  final material.TextOverflow? overflow;
  final int? maxLines;
  final bool? softWrap;
  final material.TextDirection? textDirection;

  const Text(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.overflow,
    this.maxLines,
    this.softWrap,
    this.textDirection,
  });

  @override
  material.Widget build(material.BuildContext context) =>
      material.ListenableBuilder(
        listenable: LocaleService.instance,
        builder: (context, _) {
          final text = LocaleService.instance.text(data);
          final english = textDirection == null &&
              isEnglishSentence(text) &&
              material.Directionality.of(context) == material.TextDirection.rtl;
          return material.Text(
            text,
            style: style,
            textAlign: textAlign ?? (english ? material.TextAlign.right : null),
            overflow: overflow,
            maxLines: maxLines,
            softWrap: softWrap,
            textDirection: english ? material.TextDirection.ltr : textDirection,
          );
        },
      );
}
