import 'package:flutter/material.dart';

import '../services/locale_service.dart';

/// "Person filling out the form: Dana", for a list of forms and the top of
/// an opened form.
/// The marks keep an English name in place in a Hebrew line.
String filledByLine(String name) => LocaleService.instance
    .text('Person filling out the form: {name}')
    .replaceAll('{name}',
        '\u2068${name.trim().isEmpty ? '?' : personName(name.trim())}\u2069');

/// A scout's name as it is shown. The forms of a deleted account have no name
/// any more (V3.1).
String personName(String name) =>
    name == 'Deleted account' ? LocaleService.instance.text(name) : name;

/// The same as its own line of text.
class FilledByLine extends StatelessWidget {
  final String name;
  final TextStyle? style;
  const FilledByLine(this.name, {super.key, this.style});

  @override
  Widget build(BuildContext context) => Text(filledByLine(name), style: style);
}
