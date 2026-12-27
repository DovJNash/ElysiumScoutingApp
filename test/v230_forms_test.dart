import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/old_forms.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/form_drafts.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/match_timer.dart';
import 'package:frc_scouting_app/services/network_service.dart';
import 'package:frc_scouting_app/widgets/filled_form_page.dart';
import 'package:frc_scouting_app/widgets/form_editor.dart';
import 'package:frc_scouting_app/widgets/match_form.dart';
import 'package:frc_scouting_app/widgets/question_editor.dart';
import 'package:frc_scouting_app/widgets/question_form.dart';

FormFile fileOf(String kind) => FormFile.tryDecode(
    File('assets/forms/frc-2026-$kind.json').readAsStringSync())!;

final matchFile = fileOf('match');
final superFile = fileOf('super');
final pitFile = fileOf('pit');

Future<void> signIn(String role, {String id = 'me', int team = 1937}) async {
  SharedPreferences.setMockInitialValues({
    'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
      UserModel(id: id, name: 'Noa', role: role, teamNumber: team).toMap(),
    ),
  });
  await AuthService.instance.restoreSession();
}

const event = CompetitionInfo(
  id: '2026test',
  name: 'Event',
  teams: [TeamInfo(number: 254, name: 'Poofs', logoUrl: '')],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    await FormDrafts.instance.debugReset();
    FormSettingsService.instance.debugSet({});
    NetworkService.instance.debugSetAdmin(false);
    FormLibrary.instance.debugSet([matchFile, superFile, pitFile]);
  });

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('The forms that come with the app', () {
    test('can be read, and written again without a change', () {
      for (final file in [matchFile, superFile, pitFile]) {
        expect(FormFile.tryDecode(file.encode())!.encode(), file.encode());
        expect(file.version, 1);
        expect(file.season, 2026);
        final keys = file.questions.map((q) => q.key).toSet();
        expect(keys.length, file.questions.length);
        for (final q in file.questions) {
          expect(questionProblem(q), isNull, reason: q.key);
          expect(q.label.en, isNotEmpty, reason: q.key);
          expect(q.label.he, isNotEmpty, reason: q.key);
          for (final o in q.options) {
            // Names that are the same in both languages have no Hebrew.
            expect(
                o.label.he.isNotEmpty ||
                    const ['Hub', 'L1', 'L2', 'L3', 'NEO', 'Depot', 'Outpost']
                        .contains(o.value),
                isTrue,
                reason: '${q.key} ${o.value}');
          }
          if (q.when case final condition?) {
            expect(keys, contains(condition.key), reason: q.key);
          }
        }
      }
    });

    test('the match questions have the texts the Data page knows', () {
      for (final q in oldMatchForm.questions) {
        expect(matchFile.question(q.key)?.label.en, q.label.en, reason: q.key);
      }
    });
  });

  group('The match timer', () {
    final start = DateTime(2026, 12, 24, 10);
    DateTime at(int seconds) => start.add(Duration(seconds: seconds));
    const timing = FormTiming(auto: 20, teleop: 140, endgame: 30, pause: 3);

    test('decides the part of the match', () {
      final timer = MatchTimer(timing);
      expect(timer.periodAt(at(5)), MatchPeriod.before);
      timer.start(start);
      expect(timer.periodAt(at(5)), MatchPeriod.auto);
      // A shot that lands in the pause still counts for Autonomous.
      expect(timer.partAt(at(22)), autoPeriod);
      expect(timer.partAt(at(23)), teleopPeriod);
      expect(timer.periodAt(at(23)), MatchPeriod.teleop);
      expect(timer.periodAt(at(23 + 111)), MatchPeriod.endgame);
      expect(timer.periodAt(at(23 + 141)), MatchPeriod.over);
      expect(timer.partAt(at(500)), teleopPeriod);
    });

    test('is corrected with one tap when Start was pressed late', () {
      final timer = MatchTimer(timing)..start(start);
      timer.teleopStarted(at(12));
      expect(timer.partAt(at(12)), teleopPeriod);
      expect(timer.left(at(12)), const Duration(seconds: 140));
    });

    test('goes back to Autonomous when Start was pressed early', () {
      final timer = MatchTimer(timing)..start(start);
      expect(timer.canGoBack(at(24)), isTrue);
      expect(timer.canGoBack(at(60)), isFalse);
      timer.backToAuto();
      expect(timer.partAt(at(26)), autoPeriod);
      timer.teleopStarted(at(30));
      expect(timer.partAt(at(30)), teleopPeriod);
    });

    test('goes on after the app was closed', () {
      final timer = MatchTimer(timing)..start(start);
      final saved = json.decode(json.encode(timer.toJson()));
      final again =
          MatchTimer.fromJson(timing, Map<String, dynamic>.from(saved as Map));
      expect(again.periodAt(at(30)), MatchPeriod.teleop);
    });
  });

  group('The match form', () {
    const team = TeamInfo(number: 254, name: 'Poofs', logoUrl: '');
    const match = (level: 'qm', set: 1, number: 12);

    Widget page({
      bool preview = true,
      FormDraft? draft,
      VoidCallback? onLeave,
      VoidCallback? onSubmitted,
      TextDirection direction = TextDirection.ltr,
    }) =>
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: Scaffold(
              body: MatchForm(
                competition: event,
                team: team,
                match: match,
                red: true,
                form: FormLibrary.instance.formFor(FormKind.match, event.id)!,
                draft: draft,
                preview: preview,
                onLeave: onLeave ?? () {},
                onSubmitted: onSubmitted ?? () {},
              ),
            ),
          ),
        );

    /// The Left Bump of the field picture.
    Future<void> pickStart(WidgetTester tester) async {
      final field = find.byType(Image).last;
      await tester.ensureVisible(field);
      await tester.pump();
      Offset spot() {
        final box = tester.getRect(field);
        return box.topLeft +
            Offset(box.width * 294 / 1010, box.height * 1020 / 1557);
      }

      // On a phone held sideways only a part of the field is on the screen.
      final middle = tester.getCenter(find.byType(Scrollable).first).dy;
      if ((spot().dy - middle).abs() > 60) {
        await tester.drag(
            find.byType(Scrollable).first, Offset(0, middle - spot().dy),
            warnIfMissed: false);
        await tester.pump();
      }
      await tester.tapAt(spot());
      await tester.pump();
    }

    Future<void> tap(WidgetTester tester, String text) async {
      final found = find.text(text).first;
      await tester.ensureVisible(found);
      await tester.pump();
      await tester.tap(found);
      await tester.pump();
      await tester.pump();
    }

    for (final (name, width, height) in [
      ('a small phone', 340.0, 600.0),
      ('a phone', 390.0, 780.0),
      ('a phone held sideways', 760.0, 360.0),
      ('a laptop', 1280.0, 720.0),
    ]) {
      testWidgets('has the four steps on $name', (tester) async {
        size(tester, width, height);
        await tester.pumpWidget(page());
        await pickStart(tester);
        for (final step in ['Pre-match', 'Autonomous', 'Teleop', 'Endgame']) {
          expect(find.text(step), findsWidgets);
          expect(tester.takeException(), isNull, reason: step);
          // Back and Next (or Submit) are always on the screen.
          final screen = Offset.zero & Size(width, height);
          final next = find.text(step == 'Endgame' ? 'Submit' : 'Next');
          expect(screen.contains(tester.getCenter(next)), isTrue, reason: step);
          if (step != 'Endgame') await tap(tester, 'Next');
        }
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('needs a starting position, or a robot that did not come',
        (tester) async {
      size(tester, 390, 1200);
      var sent = false;
      await tester.pumpWidget(page(onSubmitted: () => sent = true));
      await tap(tester, 'Next');
      expect(find.text('Starting position'), findsOneWidget);
      expect(find.text('Tap the robot starting position on the field image.'),
          findsOneWidget);
      await tap(tester, 'No');
      await tap(tester, 'Submit');
      expect(sent, isTrue);
    });

    testWidgets('counts Autonomous and Teleop apart', (tester) async {
      size(tester, 390, 1200);
      await tester.pumpWidget(page());
      await pickStart(tester);
      await tap(tester, 'Next');
      await tap(tester, '+5');
      await tap(tester, '+5');
      await tap(tester, '-1');
      expect(find.text('9'), findsOneWidget);
      await tap(tester, 'Next');
      expect(find.text('9'), findsNothing);
      await tap(tester, '+1');
      expect(find.text('1'), findsOneWidget);
      // Back in Autonomous, nothing is lost.
      await tap(tester, 'Back');
      expect(find.text('9'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('asks about empty answers before sending', (tester) async {
      size(tester, 390, 2400);
      var sent = false;
      await tester.pumpWidget(page(onSubmitted: () => sent = true));
      await pickStart(tester);
      for (var i = 0; i < 3; i++) {
        await tap(tester, 'Next');
      }
      await tap(tester, 'Submit');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('questions have no answer'), findsOneWidget);
      await tap(tester, 'Go back and answer');
      await tester.pump(const Duration(milliseconds: 400));
      expect(sent, isFalse);
      // At the first question without an answer.
      expect(find.text('Moved in Autonomous'), findsOneWidget);
      await tap(tester, 'Next');
      await tap(tester, 'Next');
      await tap(tester, 'Submit');
      await tester.pump(const Duration(milliseconds: 400));
      await tap(tester, "I didn't see it, send anyway");
      await tester.pump(const Duration(milliseconds: 400));
      expect(sent, isTrue);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('saves every change, and goes on where it stopped',
        (tester) async {
      size(tester, 390, 1200);
      // Again inside the test, so its waits run on the time of the test.
      await FormDrafts.instance.debugReset();
      await signIn(UserRole.scouter);
      await FormDrafts.instance.open();
      await tester.pumpWidget(page(preview: false));
      await pickStart(tester);
      await tap(tester, 'Next');
      await tap(tester, '+5');
      await tester.pump(const Duration(seconds: 1));
      final key = FormDraft.keyOf(FormKind.match, event.id, 'qm', 1, 12, 254);
      final draft = FormDrafts.instance[key]!;
      expect(draft.answers.count('shot', autoPeriod), 5);
      expect(draft.answers.textOf('startPos'), 'Left Bump');
      expect(draft.page, '1');
      expect(draft.formRef, matchFile.ref);

      // Read again from the device, as after a restart.
      await tester.pumpWidget(const SizedBox());
      await FormDrafts.instance.flush();
      await FormDrafts.instance.debugReset();
      await FormDrafts.instance.open();
      final again = FormDrafts.instance.of(FormKind.match, event.id).single;
      expect(again.matchTitle, 'Qualification 12');
      await tester.pumpWidget(page(preview: false, draft: again));
      await tester.pump();
      expect(find.text('5'), findsOneWidget);
      expect(find.text('Balls shot'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      // The drafts belong to the person, not to the device.
      await signIn(UserRole.scouter, id: 'other');
      await FormDrafts.instance.open();
      expect(FormDrafts.instance.of(FormKind.match, event.id), isEmpty);
    });

    testWidgets('leaves nothing behind when nothing was entered',
        (tester) async {
      size(tester, 390, 1200);
      // Again inside the test, so its waits run on the time of the test.
      await FormDrafts.instance.debugReset();
      await signIn(UserRole.scouter);
      await FormDrafts.instance.open();
      var left = false;
      await tester.pumpWidget(page(preview: false, onLeave: () => left = true));
      await tap(tester, 'Change robot');
      expect(left, isTrue);
      expect(FormDrafts.instance.of(FormKind.match, event.id), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('A submitted form', () {
    const stamp = FormStamp(
      id: 'id',
      uniqueKey: 'key',
      competition: '2026test',
      scouterId: 's',
      scouterName: 'Noa',
      team: 254,
      seconds: 200,
      createdAt: '2026-12-24T10:00:00Z',
    );
    const match = (level: 'qm', set: 1, number: 12);

    testWidgets('opens with the questions it was filled in with',
        (tester) async {
      size(tester, 500, 1600);
      final form = FormLibrary.instance.formFor(FormKind.match, event.id)!;
      final answers = FormAnswers()
        ..setCount('shot', 12, autoPeriod)
        ..setCount('shot', 30, teleopPeriod)
        ..set('climb', 'L2')
        ..setUnseen('driver', true);
      final entry = ScoutingEntry.fromMap(
          matchEntry(form, answers, stamp, match).toSqliteMap());
      expect(entry.form.isNotEmpty, isTrue);

      // A newer version asks something else now.
      FormLibrary.instance.debugSet([
        matchFile,
        matchFile.copyWith(version: 2, questions: [
          for (final q in matchFile.questions)
            if (q.key != 'climb') q,
        ]),
      ]);
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => FilledFormPage.openMatch(context, entry),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Endgame climb'), findsOneWidget);
      expect(find.text('L2'), findsOneWidget);
      expect(find.text("Didn't see"), findsWidgets);
    });

    test('has the same numbers in the columns every version reads', () {
      final form = FormLibrary.instance.formFor(FormKind.match, event.id)!;
      final entry = matchEntry(
        form,
        FormAnswers()
          ..setCount('shot', 12, autoPeriod)
          ..setCount('shot', 30, teleopPeriod),
        stamp,
        match,
      );
      expect(entry.autoShoot, 12);
      expect(entry.teleopShoot, 30);
      expect(entry.robotShowed, isTrue);
    });
  });

  group('Super and pit forms', () {
    testWidgets('a follow-up question appears after its answer',
        (tester) async {
      size(tester, 420, 6000);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: QuestionForm(
            kind: FormKind.superScouting,
            competition: event,
            team: event.teams.first,
            match: (level: 'qm', set: 1, number: 12),
            form:
                FormLibrary.instance.formFor(FormKind.superScouting, event.id)!,
            preview: true,
            onLeave: () {},
            onSubmit: (_, __) async => true,
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final broke = superFile.question('broke')!;
      final note = superFile.question('brokeNote')!;
      expect(find.text(broke.title), findsOneWidget);
      expect(find.text(note.title), findsNothing);
      final row = tester.getRect(find.text(broke.title));
      // The first Yes below the question.
      final yes = find
          .text('Yes')
          .evaluate()
          .map((e) => tester.getRect(find.byWidget(e.widget)))
          .where((r) => r.top >= row.top)
          .reduce((a, b) => a.top <= b.top ? a : b);
      await tester.tapAt(yes.center);
      await tester.pump();
      expect(find.text(note.title), findsOneWidget);
    });
  });

  group('The form editor', () {
    Widget editor() => const MaterialApp(home: Scaffold(body: FormEditor()));

    testWidgets('a Leader adds a question for the own team', (tester) async {
      size(tester, 420, 2600);
      await signIn(UserRole.leader);
      await tester.pumpWidget(editor());
      await tester.pumpAndSettle();
      expect(find.text('Every team'), findsNothing);
      expect(find.text('Questions of every team'), findsOneWidget);
      // Nothing changed yet.
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, 'Publish'))
            .onPressed,
        isNull,
      );

      await tester.tap(find.text('Add a question'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes or no').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to the form'));
      await tester.pump();
      expect(find.text('Write the question first.'), findsOneWidget);
      await tester.enterText(
          find.widgetWithText(TextField, 'English').first, 'Did it tip over?');
      await tester.tap(find.text('Add to the form'));
      await tester.pumpAndSettle();
      expect(find.text('Did it tip over?'), findsOneWidget);
      expect(find.text('Your changes are not published yet.'), findsOneWidget);

      // Kept on the device until it is published.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(editor());
      await tester.pumpAndSettle();
      expect(find.text('Did it tip over?'), findsOneWidget);

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard').last);
      await tester.pumpAndSettle();
      expect(find.text('Did it tip over?'), findsNothing);
    });

    testWidgets('only an admin edits the questions of every team',
        (tester) async {
      size(tester, 420, 2600);
      NetworkService.instance.debugSetAdmin(true);
      await signIn(UserRole.leader);
      await tester.pumpWidget(editor());
      await tester.pumpAndSettle();
      expect(find.text('Every team gets these questions.'), findsOneWidget);
      // The next season has no form yet.
      expect(find.text('No form for 2027 yet'), findsOneWidget);
      await tester.tap(find.text('2027'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2026').last);
      await tester.pumpAndSettle();
      // The FRC match form of 2026 stays as it was in V2.2.5.
      expect(
        find.textContaining('The FRC match form of 2026 is the same'),
        findsOneWidget,
      );
      expect(find.text('Endgame climb'), findsNothing);
      await tester.tap(find.text('Super'));
      await tester.pumpAndSettle();
      final broke = superFile.question('defense') ?? superFile.questions.last;
      await tester.tap(find.text(broke.title));
      await tester.pumpAndSettle();
      expect(find.text('Edit question'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove').last);
      await tester.pumpAndSettle();
      expect(find.text(broke.title), findsNothing);
      await tester.tap(find.text('Publish'));
      await tester.pumpAndSettle();
      expect(find.text('Removed: ${broke.title}'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('every kind of question can be made', (tester) async {
      size(tester, 420, 3200);
      NetworkService.instance.debugSetAdmin(true);
      await signIn(UserRole.leader);
      for (final kind in QuestionKind.values) {
        await tester.pumpWidget(MaterialApp(
          key: ValueKey(kind),
          home: QuestionEditorPage(
            question: FormQuestion(key: 'q_new', kind: kind),
            isNew: true,
            form: FormKind.match,
            ownTeam: false,
            earlier: matchFile.questions,
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: kind.name);
      }
    });
  });

  test('a question a team left out hides its follow-up too', () {
    final answers = FormAnswers()..set('broke', true);
    bool asks(String key) => FormLibrary.instance
        .formFor(FormKind.superScouting, event.id)!
        .asked(answers)
        .any((q) => q.key == key);
    expect(asks('brokeNote'), isTrue);
    FormSettingsService.instance.debugSet({'super.broke'});
    expect(asks('broke'), isFalse);
    expect(asks('brokeNote'), isFalse);
  });
}
