import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/question_list.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/ftc_data_service.dart';
import 'package:frc_scouting_app/services/last_season.dart';
import 'package:frc_scouting_app/services/offline_bundle.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/widgets/team_numbers_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// V3.2: last season (FRC 2026 and FTC 2025/26) is not in the app any more,
/// and the next one starts without a new version of the app.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final library = FormLibrary.instance;
  FormFile file(String name) =>
      FormFile.tryDecode(File('assets/forms/$name.json').readAsStringSync())!;
  final old = [
    for (final kind in ['match', 'super', 'pit']) file('frc-2026-$kind'),
  ];
  final starter = readQuestionList(
          File('tool/forms/frc-2027-starter.txt').readAsStringSync())
      .forms;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    library.debugSet(old);
  });

  group('The new game', () {
    test('has the questions of 2026 until its form is published', () {
      for (final kind in FormKind.values) {
        final form = library.formFor(kind, '2027isde1')!.shared;
        expect((form.season, form.kind), (2026, kind));
      }
    });

    test('has its own form after that, and no page of 2026', () {
      library.debugSet([...old, ...starter]);
      for (final kind in FormKind.values) {
        final form = library.formFor(kind, '2027isde1')!.shared;
        expect((form.season, form.kind), (2027, kind));
        expect(isFrc2026Match(form), isFalse);
      }
      final match = starter.firstWhere((f) => f.kind == FormKind.match);
      final asked = [
        for (final q in match.questions)
          if (q.data) q.key,
      ];
      expect(asked, isNotEmpty);
      final numbers = TeamMetric.of(match).map((m) => m.id.split('.').first);
      expect(numbers, containsAll(asked));
    });

    test('a form of 2026 still opens', () {
      library.debugSet([...old, ...starter]);
      for (final form in old) {
        expect(library.byRef(form.ref)!.encode(), form.encode());
      }
    });

    /// Prints every place that does not know the season.
    test('is known everywhere', () {
      final season = CompetitionRepository.seasons.last;
      final missing = <String>[
        if (SupabaseConfig.season != season) 'lib/config/supabase_config.dart',
        for (final name in ['nexus-proxy', 'match13-proxy'])
          if (!RegExp('allowedEventKey = .*$season').hasMatch(
              File('supabase/functions/$name/index.ts').readAsStringSync()))
            'supabase/functions/$name/index.ts',
        if (!File('tool/ftc_offline_snapshot.py')
            .readAsStringSync()
            .contains('SEASONS = ($season,)'))
          'tool/ftc_offline_snapshot.py',
      ];
      expect(missing, isEmpty);
    });
  });

  group('Last season', () {
    test('is not a season of the app', () {
      expect(CompetitionRepository.seasons, [2027]);
      expect(CurrentEvent.instance.year, 2027);
    });

    test('is not in the data that comes with the app', () async {
      Map<String, dynamic> read(String name) => Map<String, dynamic>.from(
          json.decode(File('assets/offline/$name').readAsStringSync()) as Map);
      final frc = read('tba_snapshot.json'), ftc = read('ftc_snapshot.json');
      expect((frc['events'] as Map).keys, ['2027']);
      expect((ftc['events'] as Map).keys, ['2027']);
      for (final (data, part, last) in [
        (frc, 'rosters', '2026'),
        (frc, 'matches', '2026'),
        (ftc, 'event_teams', '2526'),
        (ftc, 'event_matches', '2526'),
      ]) {
        final keys = (data[part] as Map).keys.cast<String>();
        expect(keys.where((k) => k.startsWith(last)), isEmpty, reason: part);
      }
      // The current one stays.
      expect(ftc['events']['2027'] as List, isNotEmpty);
      expect((ftc['teams'] as List).length, greaterThan(100));

      OfflineBundle.debugSet(frc);
      addTearDown(() => OfflineBundle.debugSet(null));
      final events = await TbaService.instance.cachedIsraeliEvents(year: 2027);
      expect(events, isNotEmpty);
      expect(events.every((e) => e.key.startsWith('2027')), isTrue);
    });

    test('cannot be opened, also not from an old choice', () async {
      const now = CompetitionInfo(id: '2027isde1', name: 'One', teams: []);
      CurrentEvent.instance.debugSet([now], null);
      addTearDown(() => CurrentEvent.instance.debugSet([], null));
      for (final id in ['2026iscmp', '2026isios', '2526-ILCMP']) {
        expect(await CurrentEvent.instance.openById(id), isFalse);
        expect(CurrentEvent.instance.competition, isNull);
      }
      expect(CurrentEvent.instance.year, 2027);
      expect(await CurrentEvent.instance.openById(now.id), isTrue);
    });

    test('leaves the device, but nothing that was not sent', () async {
      final store = MemoryBlobStore();
      BlobStore.debugInstance = store;
      final list = json.encode({'rows': [], 'waiting': {}});
      store.values.addAll({
        'pick_list_1937_2026isde1': list,
        'pick_list_1937_2026isios': json.encode({
          'rows': [],
          'waiting': {
            '254': {'notes': 'fast'},
          },
        }),
        'pick_list_1937_2027isde1': list,
        'pick_list_1690_2026isde1': list,
        'robot_photos_2026isde1': json.encode({
          'teams': [254],
        }),
        'robot_photo_2026isde1_254': 'AAAA',
        'robot_photos_2026isios': json.encode({
          'teams': [118],
        }),
        'robot_photo_2026isios_118': 'BBBB',
        'robot_photos_2027isde1': json.encode({
          'teams': [254],
        }),
        'robot_photo_2027isde1_254': 'CCCC',
        'robot_photos_waiting': json.encode(['2026isios|118']),
      });
      await forgetLastSeason(1937);
      expect(store.values.keys, [
        'pick_list_1937_2026isios',
        'pick_list_1937_2027isde1',
        'pick_list_1690_2026isde1',
        'robot_photos_2026isios',
        'robot_photo_2026isios_118',
        'robot_photos_2027isde1',
        'robot_photo_2027isde1_254',
        'robot_photos_waiting',
      ]);
    });

    test('does not take the FTC game of now with it', () {
      expect(CurrentEvent.yearOfKey('2627-ILSOM1'), 2027);
      expect(FtcDataService.isFtcEventKey('2627-ILSOM1'), isTrue);
      final bundled = File('lib/services/form_library.dart').readAsStringSync();
      for (final name in [
        'ftc-2026-match',
        'ftc-2026-match-v2',
        'ftc-2026-match-v3',
      ]) {
        expect(File('assets/forms/$name.json').existsSync(), isTrue);
        expect(bundled, contains('assets/forms/$name.json'));
      }
    });
  });
}
