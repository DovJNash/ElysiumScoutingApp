import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/robot_spot.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/widgets/question_view.dart';
import 'package:frc_scouting_app/widgets/robot_spot_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The field of the FTC starting position is shown turned a quarter to the
/// right (V3.1.2): red on the left, blue on the right. The saved places are the same as before.
final startPos = FormFile.tryDecode(
        File('assets/forms/ftc-2026-match.json').readAsStringSync())!
    .question('startPos')!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  late String picked;

  Future<void> show(
    WidgetTester tester, {
    String start = '',
    bool red = true,
    bool readOnly = false,
  }) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    picked = start;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ListView(children: [
            RobotSpotPicker(
              question: startPos,
              picked: picked,
              red: red,
              team: 9662,
              readOnly: readOnly,
              onPicked: (v) => setState(() => picked = v),
            ),
            const SizedBox(height: 1500),
          ]),
        ),
      ),
    ));
  }

  Rect field(WidgetTester tester) => tester.getRect(find.byType(FieldPicture));

  /// Where [robot] is, as a part (0..1) of what is shown.
  Offset place(WidgetTester tester, Finder robot) {
    final all = field(tester), at = tester.getCenter(robot) - all.topLeft;
    return Offset(at.dx / all.width, at.dy / all.height);
  }

  Matcher near(double x, double y) => within<Offset>(
      distance: 0.005, from: Offset(x, y), distanceFunction: _distance);

  testWidgets('the picture is turned a quarter to the right', (tester) async {
    await show(tester);
    final box = tester.renderObject<RenderBox>(find.byType(FieldPicture));
    final all = field(tester), size = box.size;
    // Red's side, the bottom of the picture, is on the left.
    expect(box.localToGlobal(Offset(size.width / 2, size.height)).dx,
        closeTo(all.left, .01));
    // Its left side is at the top.
    expect(box.localToGlobal(Offset(0, size.height / 2)).dy,
        closeTo(all.top, .01));
  });

  testWidgets('the alliances are on the same sides as on the field',
      (tester) async {
    for (final direction in TextDirection.values) {
      await tester.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: Scaffold(
            body: ListView(children: [
              RobotSpotPicker(question: startPos, picked: '', onPicked: (_) {}),
            ]),
          ),
        ),
      ));
      expect(
        tester.getCenter(find.text('Red alliance')).dx,
        lessThan(tester.getCenter(find.text('Blue alliance')).dx),
        reason: direction.name,
      );
    }
  });

  testWidgets('a saved place is shown where it is on the picture',
      (tester) async {
    await show(tester, start: '0.533,0.936');
    expect(place(tester, find.byType(RobotBox)), near(.064, .533));
    await show(tester, start: '0.467,0.064', red: false);
    expect(place(tester, find.byType(RobotBox)), near(.936, .467));
    // The number of the team stands upright.
    final number = tester.renderObject<RenderBox>(find.text('9662'));
    final across = number.localToGlobal(Offset(number.size.width, 0)) -
        number.localToGlobal(Offset.zero);
    expect(across.dx, greaterThan(0));
    expect(across.dy, closeTo(0, .01));
  });

  testWidgets('it goes along the left wall with the finger', (tester) async {
    await show(tester, start: '0.533,0.936');
    final all = field(tester);
    final before = tester.getCenter(find.byType(RobotBox));
    await tester.drag(find.byType(RobotBox), const Offset(0, 15));
    await tester.pump();
    expect(
        tester.getCenter(find.byType(RobotBox)).dy, closeTo(before.dy + 15, 1));
    var spot = RobotSpot.parse(picked)!;
    expect(spot.x, closeTo(.533 + 15 / all.height, .003));
    expect(spot.y, closeTo(.936, .001));
    expect(spot.wall, 'Alliance wall');
    await tester.drag(find.byType(RobotBox), const Offset(0, -40));
    await tester.pump();
    expect(
        tester.getCenter(find.byType(RobotBox)).dy, closeTo(before.dy - 25, 1));
    spot = RobotSpot.parse(picked)!;
    expect(spot.x, closeTo(.533 - 25 / all.height, .003));
    // The page did not scroll under the finger.
    expect(
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
        0);
  });

  testWidgets('a finger next to the robot still holds it', (tester) async {
    await show(tester, start: '0.533,0.936');
    final box = tester.getRect(find.byType(RobotBox));
    // Just above it, so the robot must not jump to the finger.
    await tester.dragFrom(
        box.topCenter - const Offset(0, 8), const Offset(0, -15));
    await tester.pump();
    expect(tester.getCenter(find.byType(RobotBox)).dy,
        closeTo(box.center.dy - 15, 1));
  });

  testWidgets('a tap puts it there', (tester) async {
    await show(tester);
    final all = field(tester);
    // The left wall, between the Flower and the Garden.
    await tester.tapAt(all.topLeft + Offset(all.width * .05, all.height * .8));
    await tester.pump();
    expect(place(tester, find.byType(RobotBox)), near(.064, .8));
    expect(RobotSpot.parse(picked)!.x, closeTo(.8, .003));
    // The top wall is the left one of the red drivers.
    await tester.tapAt(all.topLeft + Offset(all.width * .2, all.height * .03));
    await tester.pump();
    expect(place(tester, find.byType(RobotBox)), near(.2, .064));
    expect(RobotSpot.parse(picked)!.wall, 'Left wall');
    expect(RobotSpot.isLegal(startPos, RobotSpot.parse(picked)!), isTrue);
  });

  testWidgets('it stays on its own side', (tester) async {
    await show(tester);
    final all = field(tester);
    await tester.tapAt(all.topLeft + Offset(all.width * .9, all.height * .03));
    await tester.pump();
    expect(RobotSpot.parse(picked)!.red, isTrue);
    expect(place(tester, find.byType(RobotBox)).dx, lessThan(.5));
    await show(tester, red: false);
    await tester.tapAt(all.topLeft + Offset(all.width * .1, all.height * .03));
    await tester.pump();
    expect(RobotSpot.parse(picked)!.red, isFalse);
    expect(place(tester, find.byType(RobotBox)).dx, greaterThan(.5));
  });

  testWidgets('in a sent form it does not move', (tester) async {
    await show(tester, start: '0.533,0.936', readOnly: true);
    await tester.drag(find.byType(RobotBox), const Offset(0, -30),
        warnIfMissed: false);
    await tester.tapAt(field(tester).center);
    await tester.pump();
    expect(picked, '0.533,0.936');
    expect(place(tester, find.byType(RobotBox)), near(.064, .533));
  });

  testWidgets('the starts of all matches are shown on the side of red',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RobotSpotsView(question: startPos, spots: const [
          RobotSpot(.533, .936),
          RobotSpot(.6, .064), // blue
        ]),
      ),
    ));
    final robots = find.byType(RobotBox);
    expect(robots, findsNWidgets(2));
    expect(place(tester, robots.at(0)), near(.064, .533));
    expect(place(tester, robots.at(1)), near(.064, .4));
  });
}

double _distance(Offset a, Offset b) => (a - b).distance;
