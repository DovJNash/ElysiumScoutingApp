import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/form_drafts.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_clock.dart';
import 'package:frc_scouting_app/services/match_timer.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/match_form.dart';
import 'package:frc_scouting_app/widgets/step_frame.dart';
import 'package:shared_preferences/shared_preferences.dart';

FormFile file(String name) =>
    FormFile.tryDecode(File('assets/forms/$name.json').readAsStringSync())!;

final frc = file('frc-2026-match');
final ftc = file('ftc-2026-match-v2');

/// V3.1.2: the clock shows what the timer on the field shows.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Duration s(int seconds) => Duration(seconds: seconds);

  // The font of the app: the one of the tests is much wider.
  setUpAll(() async {
    final rubik = FontLoader('Rubik');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      rubik.addFont(File('assets/fonts/rubik/Rubik-$weight.ttf')
          .readAsBytes()
          .then(ByteData.sublistView));
    }
    await rubik.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    await FormDrafts.instance.debugReset();
    FormSettingsService.instance.debugSet({});
    FormLibrary.instance.debugSet([frc, ftc]);
  });

  /// Seconds after the start of the match, and what the field shows then.
  const frcField = {
    0: '0:20',
    19: '0:01',
    20: '0:03',
    22: '0:01',
    23: '2:20',
    133: '0:30',
    162: '0:01',
    163: '0:00',
    400: '0:00',
  };
  const ftcField = {
    0: '2:30',
    29: '2:01',
    30: '0:08',
    37: '0:01',
    38: '2:00',
    98: '1:00',
    157: '0:01',
    158: '0:00',
    400: '0:00',
  };

  test('the forms have the times of the manuals', () {
    final a = frc.timing, b = ftc.timing;
    expect((a.auto, a.pause, a.teleop, a.endgame), (20, 3, 140, 30));
    expect((b.auto, b.pause, b.teleop), (30, 8, 120));
  });

  test('FRC counts each period, like the field', () {
    final start = DateTime(2026, 12, 24, 10);
    final timer = MatchTimer(frc.timing)..start(start);
    frcField.forEach((second, text) {
      expect(MatchClock.format(MatchClock.shown(s(second))), text,
          reason: '$second');
      expect(
          MatchTimer.format(
              timer.shown(start.add(s(second)), wholeMatch: false)),
          text,
          reason: '$second');
    });
  });

  test('FTC counts the whole match, and the pause from 0:08', () {
    final start = DateTime(2026, 12, 24, 10);
    final timer = MatchTimer(ftc.timing)..start(start);
    ftcField.forEach((second, text) {
      expect(
          MatchTimer.format(
              timer.shown(start.add(s(second)), wholeMatch: true)),
          text,
          reason: '$second');
    });
  });

  test('the pause is between Autonomous and Teleop', () {
    expect(MatchClock.teleopStart, s(23));
    expect([
      for (final n in [19, 20, 22, 23]) MatchClock.inPause(s(n))
    ], [
      false,
      true,
      true,
      false
    ]);
    final start = DateTime(2026, 12, 24, 10);
    final timer = MatchTimer(ftc.timing);
    expect(timer.inPause(start.add(s(33))), isFalse, reason: 'not started');
    timer.start(start);
    expect([
      for (final n in [29, 30, 37, 38]) timer.inPause(start.add(s(n)))
    ], [
      false,
      true,
      true,
      false
    ]);
    // What was shot at the end of Autonomous is tapped in the pause.
    expect(timer.partAt(start.add(s(37))), autoPeriod);
    expect(timer.partAt(start.add(s(38))), teleopPeriod);
  });

  test('"Teleop starts now" sets the clock, until 15 s into Teleop', () {
    final start = DateTime(2026, 12, 24, 10);
    DateTime at(int second) => start.add(s(second));
    final timer = MatchTimer(ftc.timing);
    expect(timer.canSetTeleop(start), isFalse, reason: 'not started');
    timer.start(start);
    expect([
      for (final n in [0, 38, 52, 53]) timer.canSetTeleop(at(n))
    ], [
      true,
      true,
      true,
      false
    ]);
    timer.teleopStarted(at(20));
    expect(timer.shown(at(20), wholeMatch: true), s(120));
    expect(timer.periodAt(at(20)), MatchPeriod.teleop);
    expect(timer.inPause(at(20)), isFalse);
  });

  group('The match form', () {
    /// The form on the Autonomous page; the match began [since] seconds ago
    /// (null: the clock was not started).
    Future<void> open(WidgetTester tester, FormFile form, int? since,
        {double width = 390}) async {
      tester.view.physicalSize = Size(width, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final event = form == ftc ? '2627-ILSOM1' : '2026test';
      final started = since == null ? null : DateTime.now().subtract(s(since));
      await tester.pumpWidget(MaterialApp(
        theme: Elysium.theme(),
        home: Scaffold(
          body: MatchForm(
            competition: CompetitionInfo(id: event, name: 'E', teams: const []),
            team: const TeamInfo(number: 254, name: 'Poofs', logoUrl: ''),
            match: const (level: 'qm', set: 1, number: 12),
            red: true,
            form: FormLibrary.instance.withOwnQuestions(form),
            preview: true,
            draft: FormDraft(
              kind: FormKind.match,
              competition: event,
              level: 'qm',
              set: 1,
              number: 12,
              team: 254,
              formRef: form.ref,
              answers: FormAnswers(),
              page: '1',
              timer: MatchTimer(form.timing, startedAt: started).toJson(),
            ),
            onLeave: () {},
            onSubmitted: () {},
          ),
        ),
      ));
      await tester.pump();
    }

    Finder onClock(String text) => find.descendant(
        of: find.byType(MatchClockBar), matching: find.text(text));

    testWidgets('only the button starts the clock', (tester) async {
      await open(tester, ftc, null);
      expect(find.text('Did the robot move in Autonomous?'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      final start = find.text('The match started: start the timer');
      expect(start, findsOneWidget);

      await tester.tap(start);
      await tester.pump();
      expect(start, findsNothing);
      expect(onClock('2:30'), findsOneWidget);
      expect(onClock('Autonomous'), findsOneWidget);

      await tester.tap(find.byTooltip('Stop the timer'));
      await tester.pump(const Duration(seconds: 3));
      expect(start, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('one tap sets the clock to the start of Teleop',
        (tester) async {
      for (final (form, second, before, after) in [
        (ftc, 33, '0:05', '2:00'),
        (frc, 21, '0:02', '2:20'),
      ]) {
        await open(tester, form, second);
        expect(onClock('Teleop next'), findsOneWidget);
        expect(onClock(before), findsOneWidget);
        await tester.tap(find.text('Teleop starts now'));
        await tester.pump();
        expect(onClock(after), findsOneWidget);
        expect(onClock('Teleop'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the clock fits on a narrow phone', (tester) async {
      for (final language in ['en', 'he']) {
        await LocaleService.instance.setLocale(Locale(language));
        // In the pause the texts are the longest.
        await open(tester, ftc, 33, width: 360);
        expect(tester.takeException(), isNull, reason: language);
        final button = find.descendant(
            of: find.byType(MatchClockBar), matching: find.byType(TextButton));
        final bar = tester.getRect(find.byType(MatchClockBar));
        expect(bar.contains(tester.getCenter(button)), isTrue);
        final stop = find.descendant(
            of: find.byType(MatchClockBar), matching: find.byType(IconButton));
        expect(bar.contains(tester.getCenter(stop)), isTrue);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('later in the match there is nothing to correct',
        (tester) async {
      await open(tester, ftc, 60);
      expect(onClock('Teleop'), findsOneWidget);
      expect(find.text('Teleop starts now'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
