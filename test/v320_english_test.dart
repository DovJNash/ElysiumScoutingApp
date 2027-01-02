import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/services/english_only.dart';
import 'package:frc_scouting_app/widgets/auto_direction_text_field.dart';

void main() {
  TextEditingValue at(String text) => TextEditingValue(
      text: text, selection: TextSelection.collapsed(offset: text.length));

  var refused = 0;
  setUp(() {
    refused = 0;
    EnglishOnly.onRefused = () => refused++;
  });
  tearDown(() => EnglishOnly.onRefused = null);

  /// What is in the field after [now] was typed over [before].
  String typed(String before, String now) =>
      const EnglishOnly().formatEditUpdate(at(before), at(now)).text;

  test('English, digits, signs and line breaks are taken', () {
    for (final text in ['Dana 12', 'fast, but tips! (L2) 100% #1', 'a\nb']) {
      expect(typed('', text), text);
      expect(isEnglish(text), isTrue);
    }
    expect(refused, 0);
  });

  test('other letters are not taken, and the app says why', () {
    for (final text in ['fast ד', 'дом', 'é', 'ok 👍']) {
      expect(typed('fast ', text), 'fast ');
      expect(isEnglish(text), isFalse);
    }
    expect(refused, 4);
  });

  test('signs of a phone keyboard become common ones', () {
    expect(typed('', 'didn\u2019t'), "didn't");
    expect(typed('a', 'a \u2013 \u201Cb\u201D\u2026'), 'a - "b"...');
    expect(refused, 0);
  });

  test('text from before keeps its letters', () {
    const old = 'רובוט מהיר';
    expect(typed(old, 'רובוט'), 'רובוט');
    expect(typed(old, '$old, tips'), '$old, tips');
    expect(typed(old, '$old מאוד'), old);
    expect(refused, 1);
  });

  testWidgets('notes are typed in English', (tester) async {
    final notes = TextEditingController();
    addTearDown(notes.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AutoDirectionTextField(controller: notes)),
    ));
    await tester.enterText(find.byType(TextField), 'שלום');
    expect(notes.text, '');
    await tester.enterText(find.byType(TextField), 'Hello');
    expect(notes.text, 'Hello');
  });

  /// Every field is English only, numbers only, or on this list.
  test('no text field was forgotten', () {
    const allowed = {
      // The form is written in both languages.
      'lib/widgets/question_editor.dart',
      'lib/widgets/auto_direction_text_field.dart',
    };
    // Passwords and codes may have other letters. Names stay open while
    // accounts still have Hebrew names.
    final open = RegExp(r'obscureText|[pP]assword|[cC]ode\b|// Hebrew too');
    final numbers =
        RegExp(r'FilteringTextInputFormatter|TextInputType\.number');
    final forgotten = <String>[];
    for (final file in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final path = file.path.replaceAll('\\', '/');
      if (allowed.contains(path)) continue;
      final code = file.readAsStringSync();
      for (final start
          in RegExp(r'(?<!\w)Text(Form)?Field\(').allMatches(code)) {
        var end = start.end;
        for (var open = 1; open > 0; end++) {
          if (code[end] == '(') open++;
          if (code[end] == ')') open--;
        }
        final field = code.substring(start.start, end);
        if (field.contains('EnglishOnly()') ||
            open.hasMatch(field) ||
            numbers.hasMatch(field)) {
          continue;
        }
        final line = '\n'.allMatches(code.substring(0, start.start)).length + 1;
        forgotten.add('$path:$line');
      }
    }
    expect(forgotten, isEmpty);
  });
}
