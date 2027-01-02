import 'package:flutter/services.dart';

final _notEnglish = RegExp(r'[^\x20-\x7E\r\n]', unicode: true);

/// Whether [text] has only English letters, digits, common signs and line
/// breaks (printable ASCII).
bool isEnglish(String text) => !_notEnglish.hasMatch(text);

/// Signs that the keyboard of a phone puts in by itself.
const _plain = {
  '\u2018': "'",
  '\u2019': "'",
  '\u201C': '"',
  '\u201D': '"',
  '\u2013': '-',
  '\u2014': '-',
  '\u2026': '...',
  '\u00A0': ' ',
};
final _fancy = RegExp('[${_plain.keys.join()}]');

/// A text field in English (V3.2): a change that adds another letter is not
/// taken, and the app says why. Text that already has other letters keeps
/// them and can be changed around them.
class EnglishOnly extends TextInputFormatter {
  const EnglishOnly();

  /// Says "English only". Set where the app has its messages.
  static void Function()? onRefused;

  static int _others(String text) => _notEnglish.allMatches(text).length;

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    if (_others(newValue.text) <= _others(oldValue.text)) return newValue;
    final value = _withPlainSigns(newValue);
    if (_others(value.text) <= _others(oldValue.text)) return value;
    onRefused?.call();
    return oldValue;
  }

  static TextEditingValue _withPlainSigns(TextEditingValue value) {
    String plain(String s) =>
        s.replaceAllMapped(_fancy, (m) => _plain[m.group(0)]!);
    final text = plain(value.text);
    if (text == value.text) return value;
    final end = value.selection.extentOffset;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
          offset: end < 0
              ? text.length
              : plain(value.text.substring(0, end)).length),
    );
  }
}
