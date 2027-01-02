import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/pit_scouting_entry.dart';
import 'package:frc_scouting_app/models/scouting_entry.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/analytics_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/pit_scouting_service.dart';
import 'package:frc_scouting_app/services/robot_photo_service.dart';
import 'package:frc_scouting_app/widgets/filled_form_page.dart';
import 'package:frc_scouting_app/widgets/pit_data_view.dart';
import 'package:frc_scouting_app/widgets/team_numbers_view.dart';

/// V3.2: the picture of the robot opens where its data is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const event = CompetitionInfo(id: '2026test', name: 'Event', teams: [
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
    TeamInfo(number: 254, name: 'The Cheesy Poofs', logoUrl: ''),
  ]);
  final photos = RobotPhotoService.instance;
  final picture =
      Uint8List.fromList(img.encodePng(img.Image(width: 8, height: 8)));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    FormLibrary.instance.debugSet([
      for (final kind in ['match', 'pit'])
        FormFile.tryDecode(
            File('assets/forms/frc-2026-$kind.json').readAsStringSync())!,
    ]);
    // Only 1690 has a picture.
    final store = MemoryBlobStore();
    BlobStore.debugInstance = store;
    await photos.open('another event');
    store.values['robot_photos_${event.id}'] = json.encode({
      'teams': [1690],
    });
    store.values['robot_photo_${event.id}_1690'] = base64Encode(picture);
    await photos.open(event.id);
    PitScoutingService.instance.entries.clear();
  });
  tearDownAll(() => PitScoutingService.instance.entries.clear());

  FormStamp stamp(int team) => FormStamp(
        id: '$team',
        uniqueKey: '$team',
        competition: event.id,
        scouterId: 's',
        scouterName: 'Dana',
        team: team,
        seconds: 100,
        createdAt: '2026-12-24T10:00:00Z',
      );
  PitScoutingEntry pit(int team) => pitEntry(
        FormLibrary.instance.formFor(FormKind.pit, event.id)!,
        FormAnswers(),
        stamp(team),
      );
  ScoutingEntry match(int team) => matchEntry(
        FormLibrary.instance.formFor(FormKind.match, event.id)!,
        FormAnswers()..setCount('shot', 5, teleopPeriod),
        stamp(team),
        (level: 'qm', set: 1, number: 1),
      );

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(key: UniqueKey(), home: page));
    await tester.pumpAndSettle();
  }

  final small = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'Picture of the robot');

  /// A tap opens the picture large.
  Future<void> opens(WidgetTester tester, Finder thumb) async {
    expect(thumb, findsOneWidget);
    await tester.tap(thumb);
    await tester.pumpAndSettle();
    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  Widget form(int team) => Builder(
        builder: (context) => TextButton(
          onPressed: () => FilledFormPage.openPit(context, pit(team)),
          child: const Text('open'),
        ),
      );

  testWidgets('from the submitted pit form', (tester) async {
    await show(tester, form(1690));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await opens(tester, small);

    await show(tester, form(254));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('254'), findsWidgets);
    expect(small, findsNothing);
  });

  testWidgets('from Data > Pit', (tester) async {
    PitScoutingService.instance.entries.addAll([pit(1690), pit(254)]);
    await show(tester, const Scaffold(body: PitDataView(competition: event)));
    expect(find.text('Orbit'), findsOneWidget);
    expect(find.text('The Cheesy Poofs'), findsOneWidget);
    await opens(tester, small);
  });

  testWidgets("from the team's page", (tester) async {
    final teams = AnalyticsService.computeTeamStandings(
      competition: event,
      scoutingEntries: [match(1690), match(254)],
      superEntries: const [],
    );
    TeamStandingSummary team(int n) => teams.firstWhere((t) => t.teamNum == n);
    await show(tester, TeamNumbersPage(team(254), event: teams));
    expect(small, findsNothing);
    await show(tester, TeamNumbersPage(team(1690), event: teams));
    await opens(tester, small);
  });
}
