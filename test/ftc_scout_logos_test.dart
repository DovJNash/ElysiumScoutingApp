import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:frc_scouting_app/services/ftc_data_service.dart';
import 'package:frc_scouting_app/services/ftc_logo_service.dart';
import 'package:frc_scouting_app/widgets/ftc_team_badge.dart';
import 'package:frc_scouting_app/widgets/logo_plate.dart';
import 'package:frc_scouting_app/widgets/network_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _png(int red) {
  final picture = img.Image(width: 4, height: 4);
  img.fill(picture, color: img.ColorRgb8(red, 0, 0));
  return Uint8List.fromList(img.encodePng(picture));
}

const _cdn = 'https://cdn.ftcscout.org/avatars';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = FtcLogoService.instance;
  final scoutLogo = _png(10);
  final uploaded = _png(200);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service.debugReset();
    FtcOfflineBundle.debugSet({
      'teams': [
        {'number': 9662, 'name': 'Apollo', 'avatar': '$_cdn/9662_a.png'},
        {'number': 11744, 'name': 'No logo', 'avatar': null},
      ],
      'scout_logos': {'9662': base64Encode(scoutLogo)},
    });
  });
  tearDown(() {
    FtcOfflineBundle.debugSet(null);
    service.debugReset();
  });

  Future<void> show(WidgetTester tester, int team) => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: FtcTeamBadge(teamNumber: team))),
      );

  Uint8List shown(WidgetTester tester) =>
      (tester.widget<Image>(find.byType(Image)).image as MemoryImage).bytes;

  test('the logo address comes with the team; anything else is no logo', () {
    String url(Object? avatar) =>
        FtcTeam.fromScout({'number': 1, 'name': 'A', 'avatar': avatar}).logoUrl;
    expect(url('$_cdn/1_a.png'), '$_cdn/1_a.png');
    expect(url(null), '');
    expect(url('null'), '');
    expect(url('http://example.com/a.png'), '');
  });

  test('offline: the logos built into the app, and nothing to download',
      () async {
    await service.loadScoutLogos();
    expect(service.scoutLogoOf(9662), scoutLogo);
    expect(service.scoutLogoOf(11744), isNull);
    expect(service.newScoutUrlOf(9662), isNull);
    expect(service.logoOf(9662), isNull, reason: 'not an uploaded logo');
  });

  testWidgets('a team without an uploaded logo shows its FTCScout logo',
      (tester) async {
    await service.loadScoutLogos();
    await show(tester, 9662);
    expect(shown(tester), scoutLogo);
    expect(find.text('9662'), findsNothing);
    // The plate comes with the picture, which is read in the background.
    for (var i = 0; i < 20 && find.byType(LogoPlate).evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(
      find.ancestor(
          of: find.byType(RawImage), matching: find.byType(LogoPlate)),
      findsWidgets,
      reason: 'readable in dark mode',
    );
  });

  testWidgets('a logo the Leader uploaded comes first', (tester) async {
    service.debugReset(uploaded: {9662: uploaded});
    await service.loadScoutLogos();
    service.setScoutUrls(now: {9662: '$_cdn/9662_b.png'}, bundled: const {});
    await show(tester, 9662);
    expect(shown(tester), uploaded);
    expect(find.byType(NetworkAvatar), findsNothing);
  });

  testWidgets('a team without any logo shows its number', (tester) async {
    await service.loadScoutLogos();
    await show(tester, 11744);
    expect(find.text('11744'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  test('only a new or changed logo is loaded from the internet', () async {
    await service.loadScoutLogos();
    const bundled = {9662: '$_cdn/9662_a.png'};
    service.setScoutUrls(now: bundled, bundled: bundled);
    expect(service.newScoutUrlOf(9662), isNull);
    service.setScoutUrls(
      now: {9662: '$_cdn/9662_b.png', 11744: '$_cdn/11744_a.png'},
      bundled: bundled,
    );
    expect(service.newScoutUrlOf(9662), '$_cdn/9662_b.png');
    expect(service.newScoutUrlOf(11744), '$_cdn/11744_a.png');
  });

  test('every logo in the real built-in data is an image', () {
    final data = json.decode(
      File('assets/offline/ftc_snapshot.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final logos =
        FtcLogoService.decodeAll(data['scout_logos'] as Map<String, dynamic>);
    final withAddress = [
      for (final row in data['teams'] as List)
        if (row['avatar'] != null) row['number'] as int,
    ];
    // FIRST's own list has a few logos that FTCScout's teams do not have.
    expect(logos.keys, containsAll(withAddress));
    expect(logos, isNotEmpty);
    for (final e in logos.entries) {
      expect(img.decodePng(e.value), isNotNull, reason: '${e.key}');
    }
  });
}
