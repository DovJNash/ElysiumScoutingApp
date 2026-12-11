import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frc_scouting_app/services/locale_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('he'));
  });

  String he(String value) => LocaleService.instance.text(value);

  test('form titles', () {
    expect(he('All Submitted Forms (12)'), 'כל הטפסים שנשלחו (12)');
    expect(he('Match 4 • Team 1937'), 'משחק 4 • קבוצה 1937');
    expect(he('Super Scouting • Team 1690'), 'סופר סקאוטינג • קבוצה 1690');
    expect(he('Pit scouting • Team 1574'), 'פיט סקאוטינג • קבוצה 1574');
    expect(he('Pit Scouting • Team 1574'), 'פיט סקאוטינג • קבוצה 1574');
    expect(he('Team 1937 • latest report'), 'קבוצה 1937 • הדוח האחרון');
  });

  test('captured match titles are translated too', () {
    expect(he('Up next: Qualification 12'), 'הבא בתור: קוואל 12');
    expect(
      he('Super Scouting for Team 1937 (Qualification 3) saved & synced!'),
      'הסופר סקאוטינג לקבוצה 1937 (קוואל 3) נשמר וסונכרן!',
    );
  });

  test('leader scouter stats', () {
    expect(
      he('Sessions 5 • Accuracy not verifiable yet • Avg 120s • 3 cross-checked'),
      'מפגשים 5 • דיוק עדיין לא ניתן לאמת • ממוצע 120 שנ׳ • 3 אומתו בהצלבה',
    );
    expect(
      he('Sessions 2 • Accuracy 91.5% • Avg 95s'),
      'מפגשים 2 • דיוק 91.5% • ממוצע 95 שנ׳',
    );
  });

  test('counts and status', () {
    expect(he('Offline (3)'), 'לא מקוון (3)');
    expect(he('Syncing (1)'), 'מסנכרן (1)');
    expect(he('1 cycle completed'), 'סייקל אחד הושלם');
    expect(he('4 cycles completed'), '4 סייקלים הושלמו');
    expect(he('7 matches are on your to-do list'),
        '7 משחקים שצריך לעשות עליהם סקאוט');
    expect(he('Create competition (30 teams, 60 quals)'),
        'יצירת תחרות (30 קבוצות, 60 קוואלים)');
    expect(he('Create competition (30 teams)'), 'יצירת תחרות (30 קבוצות)');
  });

  test('sync error keeps the error and translates the sentence', () {
    expect(
      he('No connection to the server.\n\nYour forms are safe on this device '
          'and will upload automatically once this is fixed.'),
      'אין חיבור לשרת.\n\n'
      'הטפסים שלך שמורים במכשיר ויועלו אוטומטית ברגע שהבעיה תיפתר.',
    );
  });

  test('assigned robot line', () {
    expect(
      he('Red: 1, 2, 3  •  Blue: 4, 5, 6\nAssigned robot: 1937'),
      'אדום: 1, 2, 3  •  כחול: 4, 5, 6\nהרובוט ששובץ: 1937',
    );
  });

  test('delete confirmation', () {
    expect(he('Delete ISR District 1?'), 'למחוק את ISR District 1?');
  });

  test('English stays English', () async {
    await LocaleService.instance.setLocale(const Locale('en'));
    expect(LocaleService.instance.text('Offline (3)'), 'Offline (3)');
  });
}
