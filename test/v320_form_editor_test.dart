import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/loaded_form.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/network_service.dart';
import 'package:frc_scouting_app/widgets/field_places_page.dart';
import 'package:frc_scouting_app/widgets/form_editor.dart';
import 'package:frc_scouting_app/widgets/question_editor.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Answers the "open a file" window.
class _Files extends FileSelectorPlatform {
  String text = '';

  @override
  Future<XFile?> openFile({
    List<XTypeGroup>? acceptedTypeGroups,
    String? initialDirectory,
    String? confirmButtonText,
  }) async =>
      XFile.fromData(Uint8List.fromList(utf8.encode(text)), name: 'form.txt');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FormFile file(String kind) => FormFile.tryDecode(
      File('assets/forms/frc-2026-$kind.json').readAsStringSync())!;
  final starter = File('tool/forms/frc-2027-starter.txt').readAsStringSync();
  final files = _Files();

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        UserModel(
                id: 'me', name: 'Noa', role: UserRole.leader, teamNumber: 1937)
            .toMap(),
      ),
    });
    await AuthService.instance.restoreSession();
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    FormSettingsService.instance.debugSet({});
    NetworkService.instance.debugSetAdmin(false);
    FormLibrary.instance
        .debugSet([file('match'), file('super'), file('pit')], team: 1937);
    FileSelectorPlatform.instance = files;
    typesHebrew.value = null;
  });

  group('A loaded form', () {
    (FormFile?, List<String>) load(String text,
            {FormKind kind = FormKind.match, int season = 2027}) =>
        loadedForm(text, kind: kind, season: season);

    test('comes from a list or from a form file', () {
      for (final kind in FormKind.values) {
        final (form, problems) = load(starter, kind: kind);
        expect(problems, isEmpty);
        expect(form!.kind, kind);
        final (again, _) = load(form.encode(), kind: kind);
        expect(again!.encode(), form.encode());
      }
    });

    test('has to be of this season and kind', () {
      expect(load(starter, season: 2026).$1, isNull);
      expect(load(starter, season: 2026).$2.single, contains('FRC 2027'));
      expect(load(file('pit').encode(), season: 2026).$1, isNull);
      expect(load(file('pit').encode(), season: 2026).$2, hasLength(1));
    });

    test('of one team, or broken, is not taken', () {
      final own = file('super').copyWith(team: 254);
      for (final text in [
        own.encode(),
        '{broken',
        '{}',
        '',
        starter.replaceFirst('| yesNo |', '| yesno2 |'),
      ]) {
        final (form, problems) =
            load(text, kind: FormKind.superScouting, season: 2026);
        expect(form, isNull);
        expect(problems, isNotEmpty);
      }
    });

    test('never loses a question without saying so', () {
      final raw = json.decode(file('super').encode()) as Map;
      (raw['questions'] as List).add({'key': 'x', 'kind': 'hologram'});
      final (form, problems) =
          load(json.encode(raw), kind: FormKind.superScouting, season: 2026);
      expect(form, isNull);
      expect(problems, hasLength(1));
    });
  });

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(420, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
  }

  const editor = Scaffold(body: FormEditor());

  testWidgets('an admin loads a form, and publishes it like any other',
      (tester) async {
    NetworkService.instance.debugSetAdmin(true);
    files.text = starter;
    await open(tester, editor);
    expect(find.text('No form for 2027 yet'), findsOneWidget);
    await tester.tap(find.text('Load from file'));
    await tester.pumpAndSettle();
    expect(find.text('BIOCORE'), findsOneWidget);
    expect(find.text('Moved in AUTO'), findsOneWidget);
    expect(find.text('Your changes are not published yet.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Publish'))
          .onPressed,
      isNotNull,
    );
  });

  testWidgets('a file with a mistake says where, and changes nothing',
      (tester) async {
    NetworkService.instance.debugSetAdmin(true);
    files.text = starter.replaceFirst('| yesNo |', '| yesno2 |');
    await open(tester, editor);
    await tester.tap(find.text('Load from file'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Line '), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('No form for 2027 yet'), findsOneWidget);
  });

  testWidgets('a Leader cannot load a form, and sees a blue * and no lock',
      (tester) async {
    await open(tester, editor);
    expect(find.text('Load from file'), findsNothing);
    expect(find.byIcon(Icons.lock_outline_rounded), findsNothing);
    final fixed = find.textContaining('*', findRichText: true);
    expect(fixed, findsWidgets);
    expect(find.textContaining('Those with a blue *'), findsOneWidget);
  });

  testWidgets('one box changes the language of every field', (tester) async {
    QuestionEdit? edit;
    await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => edit = await Navigator.of(context).push(
            MaterialPageRoute<QuestionEdit>(
              builder: (_) => const QuestionEditorPage(
                question: FormQuestion(
                  key: 'q',
                  kind: QuestionKind.choice,
                  label: FormText('Where?', 'איפה?'),
                  options: [
                    FormOption('Left', label: FormText('Left', 'שמאל')),
                    FormOption('Right', label: FormText('Right', 'ימין')),
                  ],
                ),
                isNew: false,
                form: FormKind.superScouting,
                ownTeam: false,
                earlier: [],
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(TypingLanguage), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Where?'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'איפה?'), findsNothing);

    await tester.tap(find.text('Hebrew').first);
    await tester.pumpAndSettle();
    for (final text in ['איפה?', 'שמאל', 'ימין']) {
      expect(find.widgetWithText(TextField, text), findsOneWidget);
    }
    expect(find.widgetWithText(TextField, 'Where?'), findsNothing);

    await tester.tap(find.text('English').first);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Where?'), 'Which side?');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(edit!.question!.label, const FormText('Which side?', 'איפה?'));
    expect(edit!.question!.options.first.label.he, 'שמאל');
  });

  testWidgets('places of a loaded form keep their names', (tester) async {
    List<FormOption>? places;
    await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () async => places = await Navigator.of(context).push(
            MaterialPageRoute<List<FormOption>>(
              builder: (_) => const FieldPlacesPage(
                image: 'asset:assets/images/start_position_field.png',
                width: 400,
                height: 400,
                options: [
                  FormOption('Left', label: FormText('Left', 'שמאל')),
                  FormOption('Right', label: FormText('Right', 'ימין')),
                ],
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    for (final name in ['Left', 'Right']) {
      expect(find.text('Mark this place: $name'), findsOneWidget);
      final corner = tester.getTopLeft(find.byType(PlacesPicture));
      await tester.timedDragFrom(
        corner + Offset(name == 'Left' ? 20 : 220, 40),
        const Offset(120, 120),
        const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Mark this place'), findsNothing);
    await tester.tap(find.textContaining('Done'));
    await tester.pumpAndSettle();
    expect(places!.map((p) => p.label.he), ['שמאל', 'ימין']);
    expect(places!.every((p) => p.area != null), isTrue);
  });
}
