import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every text on the screen names the app's own font. On the website the
/// fonts of the device cannot be used, so without internet the Hebrew of any
/// other text is drawn as boxes.
void expectOwnFont() {
  final others = <String>{};
  void look(InlineSpan span, String? inherited) {
    if (span is! TextSpan) return;
    final family = span.style?.fontFamily ?? inherited;
    final text = span.text ?? '';
    if (text.trim().isNotEmpty &&
        family != 'Rubik' &&
        family != 'MaterialIcons') {
      others.add('$text ($family)');
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      look(child, family);
    }
  }

  for (final element in find.byType(RichText).evaluate()) {
    look((element.widget as RichText).text, null);
  }
  expect(others, isEmpty, reason: 'not in the font of the app');
}
