import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/services/game_words.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/widgets/localized_text.dart'
    show isEnglishSentence;
import 'package:shared_preferences/shared_preferences.dart';

/// V3.2: game and match words are English in the Hebrew app too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('no Hebrew text has a game word in Hebrew', () {
    final wrong = <String>[];
    LocaleService.hebrewTexts.forEach((english, hebrew) {
      for (final word in hebrewGameWords(hebrew)) {
        wrong.add('$english: $hebrew ($word)');
      }
    });
    expect(wrong, isEmpty);
  });

  test('the words are found with every small word before them', () {
    for (final text in ['באוטונומי', 'והטיפוס', 'משחקי הפלייאוף', 'ה-פיול']) {
      expect(hebrewGameWords(text), isNotEmpty, reason: text);
    }
    for (final text in ['סיום', 'נגמר', 'המשחק נגמר', 'ב-AUTO']) {
      expect(hebrewGameWords(text), isEmpty, reason: text);
    }
  });

  test('names of matches are English in Hebrew', () async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('he'));
    addTearDown(() => LocaleService.instance.setLocale(const Locale('en')));
    final t = LocaleService.instance.text;
    for (final word in [
      'AUTO',
      'Teleop',
      'Endgame',
      'Climb',
      'Practice',
      'Playoffs',
      'Final',
    ]) {
      expect(t(word), word);
    }
    expect(t('Practice 3'), 'Practice 3');
  });

  test('parts of a Hebrew line stay together', () async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => LocaleService.instance.setLocale(const Locale('en')));
    const parts = ['Climb L3', 'הועבר 42', 'Fuel ב-AUTO 16'];
    await LocaleService.instance.setLocale(const Locale('en'));
    expect(parts.inLine(), parts.join(' · '));
    await LocaleService.instance.setLocale(const Locale('he'));
    expect(
      parts.inLine(', '),
      '\u2066Climb L3\u2069, \u2067הועבר 42\u2069, '
      '\u2067Fuel ב-AUTO 16\u2069',
    );
  });

  test('an English sentence on a Hebrew page reads from the left', () async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => LocaleService.instance.setLocale(const Locale('en')));
    await LocaleService.instance.setLocale(const Locale('he'));
    expect(isEnglishSentence('Talk to them about the climb.'), isTrue);
    expect(isEnglishSentence('1690 — Orbit'), isFalse);
    expect(isEnglishSentence('לבדוק את ה-Climb.'), isFalse);
    expect(isEnglishSentence('12.5.'), isFalse);
  });

  test('the FTC match form differs from the one before only in Hebrew', () {
    FormFile file(String name) => FormFile.tryDecode(
        File('assets/forms/ftc-2026-match$name.json').readAsStringSync())!;
    final before = file('-v2'), now = file('-v3');
    expect((now.version, now.season, now.program), (3, 2026, 'ftc'));
    expect(now.questions.length, before.questions.length);
    for (final (i, q) in now.questions.indexed) {
      final old = before.questions[i];
      expect(q.label.en, old.label.en);
      expect(q.copyWith(label: old.label).toJson(), old.toJson());
      for (final text in [q.label.he, for (final o in q.options) o.label.he]) {
        expect(hebrewGameWords(text), isEmpty, reason: text);
      }
    }
  });
}
