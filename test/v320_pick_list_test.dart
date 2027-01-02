import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/pick_list_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/pick_list_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'v230_strategy_test.dart' show FakeServer, event, form, signIn;

/// V3.2: a pick list starts empty, and a tap on a team adds it to the end of
/// our order. Phones with V3.1 share the same list.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final list = PickListService.instance;
  late FakeServer server;

  /// The fields of a row, as V3.1 reads them.
  const fields = {
    'robot',
    'position',
    'do_not_pick',
    'taken',
    'notes',
    'removed',
  };

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    BlobStore.debugInstance = MemoryBlobStore();
    FormLibrary.instance.debugSet([
      FormFile.tryDecode(
          File('assets/forms/frc-2026-match.json').readAsStringSync())!,
    ]);
    // Best to worst: 1690, 5951, 254, 2230. Nobody saw 3075 and 4590.
    DataRepository.instance.scouting = [
      form(1690, 1, teleop: 50),
      form(5951, 1, teleop: 40),
      form(254, 1, teleop: 30),
      form(2230, 1, teleop: 4),
    ];
    EventNumbers.instance.debugOpen(event);
    server = FakeServer();
    list.debugReset();
    list.debugCall = server.pickList;
    await signIn('Strategy');
  });

  tearDown(() {
    for (final change in server.received) {
      expect(fields.containsAll(change.keys), isTrue, reason: '$change');
    }
  });
  tearDownAll(() => DataRepository.instance.scouting = []);

  void size(WidgetTester tester, double width, double height) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> show(WidgetTester tester, {ThemeData? theme}) async {
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      builder: (_, child) => Directionality(
        textDirection: LocaleService.instance.isHebrew
            ? TextDirection.rtl
            : TextDirection.ltr,
        child: child!,
      ),
      home: const Scaffold(body: PickListView(competition: event)),
    ));
    await tester.pumpAndSettle();
  }

  Finder team(int number) => find.textContaining('$number\u2069 — ');

  /// The teams from top to bottom, as they are on the screen.
  List<int> shown(WidgetTester tester) {
    final found = <(double, int)>[
      for (final number in [1690, 5951, 254, 2230, 3075, 4590, 1937])
        for (final e in team(number).evaluate())
          (tester.getTopLeft(find.byWidget(e.widget)).dy, number),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, number) in found) number];
  }

  /// The teams of our order: the ones that can be dragged.
  int ours() => find.byIcon(Icons.drag_handle_rounded).evaluate().length;

  void listed(List<int> robots, {Map<String, Object> also = const {}}) {
    for (final (i, robot) in robots.indexed) {
      server.change({'robot': robot, 'position': i + 1.0, ...also}, by: 'Dana');
    }
  }

  Future<void> add(WidgetTester tester, int number) async {
    await tester.tap(team(number));
    await tester.pumpAndSettle();
  }

  Future<void> fromMenu(WidgetTester tester, String item) async {
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item));
    await tester.pumpAndSettle();
  }

  testWidgets('a new list is empty, with every team below by our data',
      (tester) async {
    size(tester, 375, 900);
    await show(tester);
    expect(find.text('Our selected order (0)'), findsOneWidget);
    expect(ours(), 0);
    expect(find.text('Not on the list (6)'), findsOneWidget);
    expect(shown(tester), [1690, 5951, 254, 2230, 3075, 4590]);
    expect(server.received, isEmpty, reason: 'looking changes nothing');
    expect(server.order, isEmpty);
  });

  testWidgets('a tap adds a team at the end, and then it is dragged',
      (tester) async {
    size(tester, 375, 900);
    await show(tester);
    await add(tester, 254);
    await add(tester, 4590);
    await add(tester, 1690);
    expect(server.order, [254, 4590, 1690]);
    expect(ours(), 3);
    expect(find.text('Our selected order (3)'), findsOneWidget);
    // The ones that are left stay in the order of our data.
    expect(shown(tester), [254, 4590, 1690, 5951, 2230, 3075]);

    final drag = await tester.startGesture(
        tester.getCenter(find.byIcon(Icons.drag_handle_rounded).at(2)));
    for (var i = 0; i < 12; i++) {
      await drag.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await tester.pumpAndSettle();
    expect(server.order, [1690, 254, 4590]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Undo takes the team back out, and closes by itself',
      (tester) async {
    size(tester, 375, 900);
    listed([254]);
    server.change({'robot': 2230, 'removed': true, 'notes': 'Fast'});
    await show(tester);
    await add(tester, 2230);
    expect(server.order, [254, 2230]);
    expect(find.text('Fast'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(server.order, [254]);
    expect(server.picks[2230]!['notes'], 'Fast');
    expect(shown(tester), [254, 1690, 5951, 2230, 3075, 4590]);

    await add(tester, 5951);
    expect(find.text('Undo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    expect(server.order, [254, 5951]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no team can be removed', (tester) async {
    size(tester, 375, 900);
    listed([254, 1690]);
    await show(tester);
    await tester.tap(team(254));
    await tester.pumpAndSettle();
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Remove from the list'), findsNothing);
    expect(find.textContaining('Delete'), findsNothing);
  });

  testWidgets('a list from V3.1 keeps its order', (tester) async {
    size(tester, 375, 900);
    // V3.1 put every team on the list.
    listed([2230, 254, 1690, 5951, 4590, 3075]);
    server.change({'robot': 254, 'position': 2.5});
    server.change({'robot': 1690, 'do_not_pick': true, 'notes': 'Tips over'});
    server.received.clear();
    await show(tester);
    expect(shown(tester), [2230, 254, 5951, 4590, 3075, 1690]);
    expect(ours(), 5);
    expect(find.text('Do not pick'), findsOneWidget);
    expect(find.text('Tips over'), findsOneWidget);
    expect(find.textContaining('Not on the list'), findsNothing);
    expect(server.received, isEmpty, reason: 'opening it changes nothing');
  });

  testWidgets('"Sort by our data again" sorts only the teams we chose',
      (tester) async {
    size(tester, 375, 900);
    listed([2230, 254, 1690]);
    await show(tester);
    await fromMenu(tester, 'Sort by our data again');
    await tester.tap(find.text('Sort again'));
    await tester.pumpAndSettle();
    expect(server.order, [1690, 254, 2230]);
  });

  testWidgets('"Start an empty list" asks, and keeps notes and "do not pick"',
      (tester) async {
    size(tester, 375, 900);
    listed([2230, 254, 1690, 5951]);
    server.change({'robot': 254, 'notes': 'Broke twice', 'taken': true});
    server.change({'robot': 1690, 'do_not_pick': true, 'notes': 'Tips over'});
    final before = {
      for (final e in server.picks.entries) e.key: Map.of(e.value),
    };
    await show(tester);

    await fromMenu(tester, 'Start an empty list');
    expect(find.text('Start an empty list?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(server.picks, before);

    await fromMenu(tester, 'Start an empty list');
    await tester.tap(find.text('Start over'));
    await tester.pumpAndSettle();
    expect(ours(), 0);
    // Also on the older phones, which show the rows that are not removed.
    expect(server.order, [1690]);
    expect(server.picks[1690]!['do_not_pick'], isTrue);
    expect(server.picks[1690]!['notes'], 'Tips over');
    expect(server.picks[254]!['notes'], 'Broke twice');
    expect(find.text('Do not pick'), findsOneWidget);
    expect(shown(tester), [1690, 5951, 254, 2230, 3075, 4590]);

    await add(tester, 2230);
    await add(tester, 254);
    expect(find.text('Broke twice'), findsOneWidget);
    expect(server.picks[254]!['taken'], isFalse);
    // A team that may be picked again does not go before the new order.
    await tester.tap(team(1690));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(server.order, [2230, 254, 1690]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('changes of an older phone land in the right place',
      (tester) async {
    size(tester, 375, 900);
    await show(tester);
    await add(tester, 254);
    await add(tester, 1690);
    await add(tester, 5951);

    Future<void> older(List<Map<String, dynamic>> changes) async {
      for (final change in changes) {
        server.change(change, by: 'Dana');
      }
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    }

    // V3.1 drags 5951 between the two others.
    await older([
      {'robot': 5951, 'position': 1.5},
    ]);
    expect(shown(tester).take(3), [254, 5951, 1690]);
    // It adds a team after the last one, and removes another.
    await older([
      {'robot': 3075, 'position': 4.0, 'removed': false},
      {'robot': 254, 'removed': true},
    ]);
    expect(ours(), 3);
    expect(shown(tester), [5951, 1690, 3075, 254, 2230, 4590]);
    // A note about a team changes nothing about its place.
    await older([
      {'robot': 1690, 'notes': 'New arm'},
    ]);
    expect(find.text('New arm'), findsOneWidget);
    expect(ours(), 3);
    // Ours go after theirs.
    await add(tester, 254);
    expect(server.order, [5951, 1690, 3075, 254]);
    // V3.1 creates the list from its data: every team is on it.
    await older([
      for (final (i, robot) in [1690, 5951, 254, 2230, 3075, 4590].indexed)
        {'robot': robot, 'position': i + 1.0, 'removed': false},
    ]);
    expect(ours(), 6);
    expect(shown(tester), [1690, 5951, 254, 2230, 3075, 4590]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('"do not pick" stays visible after an older phone removed it',
      (tester) async {
    size(tester, 375, 900);
    listed([254, 1690]);
    server.change({'robot': 1690, 'do_not_pick': true, 'removed': true});
    await show(tester);
    expect(find.text('Do not pick'), findsOneWidget);
    expect(shown(tester).take(2), [254, 1690]);
    expect(find.text('Not on the list (4)'), findsOneWidget);
    // It may be picked again: then it waits with the others.
    await tester.tap(team(1690));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(server.order, [254]);
  });

  testWidgets('an empty list can be started without internet', (tester) async {
    size(tester, 375, 900);
    await list.open(event.id);
    // The app starts again at the event, where there is no connection.
    final saved = BlobStore.instance;
    list.debugReset();
    BlobStore.debugInstance = saved;
    server.down = true;
    list.debugCall = server.pickList;
    await show(tester);
    await add(tester, 254);
    expect(ours(), 1);
    server.down = false;
    await list.sync();
    expect(server.order, [254]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('all of the teams can be added, and taken back', (tester) async {
    size(tester, 375, 900);
    listed([2230]);
    await show(tester);
    await tester.tap(find.text('Add all'));
    await tester.pumpAndSettle();
    expect(server.order, [2230, 1690, 5951, 254, 3075, 4590]);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(server.order, [2230]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('alliance selection with an empty order', (tester) async {
    size(tester, 375, 900);
    await show(tester);
    await tester.tap(find.text('Alliance selection'));
    await tester.pumpAndSettle();
    expect(find.text('Best teams left (0)'), findsOneWidget);
    expect(find.text('No pick list yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits a small phone and a wide window, in both languages',
      (tester) async {
    listed([254, 1690]);
    server.change({'robot': 1690, 'do_not_pick': true});
    for (final language in ['en', 'he']) {
      await LocaleService.instance.setLocale(Locale(language));
      final t = LocaleService.instance.text;
      for (final theme in [Elysium.theme(), Elysium.darkTheme()]) {
        for (final width in [360.0, 1400.0]) {
          size(tester, width, 1000);
          await tester.pumpWidget(const SizedBox());
          await show(tester, theme: theme);
          expect(find.text('${t('Our selected order')} (1)'), findsOneWidget);
          await add(tester, 5951);
          expect(tester.takeException(), isNull, reason: '$language $width');
          await tester.tap(find.text(t('Undo')));
          await tester.pumpAndSettle();
          expect(server.order, [254, 1690]);
          await tester.tap(find.byTooltip(t('More')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(t('Start an empty list')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$language $width');
          await tester.tap(find.text(t('Cancel')));
          await tester.pumpAndSettle();
        }
      }
    }
    await tester.pumpWidget(const SizedBox());
  });
}
