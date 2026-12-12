import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/auth_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:io';

import 'package:image/image.dart' as img;
import 'package:frc_scouting_app/services/ftc_logo_service.dart';
import 'package:frc_scouting_app/widgets/ftc_team_badge.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/pit_alert_service.dart';
import 'package:frc_scouting_app/services/toa_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';

void main() {
  group('FRC and FTC accounts (V2.0)', () {
    test('an account saved before V2.0 is FRC', () {
      final user = UserModel.fromMap(const {
        'id': 'a',
        'name': 'Dana',
        'role': 'Leader',
        'teamNumber': 1937,
        'teamName': 'Elysium',
      });
      expect(user.program, Program.frc);
      expect(user.isFtc, isFalse);
    });

    test('the program is kept on the device', () {
      const user = UserModel(
        id: 'b',
        name: 'Noa',
        role: UserRole.scouter,
        teamNumber: 13452,
        teamName: 'BTJ',
        program: Program.ftc,
      );
      expect(UserModel.fromMap(user.toMap()).isFtc, isTrue);
    });

    test('app_login_any says which program the account is in', () {
      final row = {
        'program': 'ftc',
        'user_id': 'c',
        'user_name': 'Lior',
        'user_role': 'Leader',
        'team_number': 13452,
        'team_name': 'BTJ',
      };
      expect(UserModel.fromRpc(row).isFtc, isTrue);
      expect(UserModel.fromRpc({...row, 'program': 'frc'}).isFtc, isFalse);
      // Rows without a program (app_login, ftc_signup) use the one given.
      final noProgram = Map<String, dynamic>.from(row)..remove('program');
      expect(UserModel.fromRpc(noProgram).isFtc, isFalse);
      expect(
        UserModel.fromRpc(noProgram, program: Program.ftc).isFtc,
        isTrue,
      );
    });

    test('FTC Leaders get no FRC pit alerts', () {
      const frc = UserModel(id: 'd', name: 'A', role: UserRole.leader);
      const ftc = UserModel(
        id: 'e',
        name: 'B',
        role: UserRole.leader,
        program: Program.ftc,
      );
      expect(PitAlertService.receives(frc), isTrue);
      expect(PitAlertService.receives(ftc), isFalse);
    });
  });

  group('The Orange Alliance teams', () {
    test('short name first, then long name, then the number', () {
      expect(
        FtcTeam.fromToa(const {
          'team_key': '13452',
          'team_number': 13452,
          'team_name_short': 'BTJ',
          'team_name_long': 'Technion & Boys Town Jerusalem',
          'city': 'Jerusalem',
        }).name,
        'BTJ',
      );
      expect(
        FtcTeam.fromToa(const {'team_key': '777', 'team_name_long': 'Long'})
            .name,
        'Long',
      );
      final bare = FtcTeam.fromToa(const {'team_key': '555'});
      expect(bare.number, 555);
      expect(bare.name, 'Team 555');
    });

    test('the sign-up list is FIRST\'s Israeli list (110 teams)', () {
      final source = File('assets/ftc_israel_teams.json').readAsStringSync();
      final teams = ToaService.parseTeamList(source);
      expect(teams.length, 110);
      expect(teams.first.number, 9662);
      final btj = teams.firstWhere((t) => t.number == 13452);
      expect([btj.name, btj.city], ['BTJ', 'Jerusalem']);
      expect(teams.map((t) => t.number).toSet().length, 110);
    });

    test('a saved team reads back the same', () {
      const team = FtcTeam(number: 13452, name: 'BTJ', city: 'Jerusalem');
      final back = FtcTeam.fromJson(team.toJson());
      expect([back.number, back.name, back.city], [13452, 'BTJ', 'Jerusalem']);
    });
  });

  group('Elysium × BTJ theme', () {
    test('FTC: orange buttons, black bar with a red edge', () {
      final light = Elysium.ftcTheme();
      expect(light.colorScheme.primary, Elysium.ftcOrange);
      expect(light.appBarTheme.backgroundColor, Elysium.ftcDarkBg);
      final edge = light.appBarTheme.shape as Border;
      expect(edge.bottom.color, Elysium.btjRed);
      expect(Elysium.ftcDarkTheme().scaffoldBackgroundColor, Elysium.ftcDarkBg);
    });

    test('FRC keeps the Elysium blue', () {
      expect(Elysium.theme().appBarTheme.backgroundColor, Elysium.primary);
      expect(Elysium.theme().appBarTheme.shape, isNull);
      expect(Elysium.darkTheme().appBarTheme.backgroundColor, Elysium.primary);
    });

    testWidgets('both logos and the name show', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: FtcLogo(named: true))),
      ));
      await tester.pump();
      expect(find.text('Elysium × BTJ'), findsOneWidget);
      expect(find.byType(BtjLogo), findsOneWidget);
      expect(find.byType(ElysiumLogo), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('new FTC text has Hebrew', () async {
    final service = LocaleService.instance;
    await service.setLocale(const Locale('he'));
    for (final text in [
      'FRC or FTC?',
      'Coming soon',
      'Upcoming forms',
      'Made by team 1937 for FRC and FTC teams in Israel.',
      'Israeli FTC teams — 2026/27 season',
      'Change name or password',
    ]) {
      expect(service.text(text), isNot(text), reason: text);
    }
  });

  testWidgets('FTC sign-up: a team typed in, Scouter and Leader only',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: AuthScreen()));
    expect(
      find.text('Made by team 1937 for FRC and FTC teams in Israel.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('FTC'));
    await tester.pumpAndSettle();
    expect(find.text('Israeli FTC teams — 2026/27 season'), findsOneWidget);
    await tester.tap(find.text('Enter team manually'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '13452');
    await tester.enterText(find.byType(TextField).at(1), 'BTJ');
    await tester.tap(find.text('Continue with this team'));
    await tester.pumpAndSettle();
    expect(find.text('What is your role?'), findsOneWidget);
    expect(find.text('Scouter'), findsOneWidget);
    expect(find.text('Leader'), findsOneWidget);
    expect(find.text('Strategy'), findsNothing);
    expect(find.text('Elysium × BTJ'), findsOneWidget);
  });

  group('FTC team logos', () {
    test('a picked image becomes a small square PNG', () {
      final wide = img.Image(width: 600, height: 300);
      final png = FtcLogoService.squarePng(
        Uint8List.fromList(img.encodeJpg(wide)),
      )!;
      final back = img.decodePng(png)!;
      expect([back.width, back.height], [160, 160]);
      expect(FtcLogoService.squarePng(Uint8List.fromList([1, 2, 3])), isNull);
    });

    test('saved logos read back by team number', () {
      final logos = FtcLogoService.decodeAll({
        '13452': base64Encode([1, 2, 3]),
        'x': 'AAAA',
        '777': '%%%',
      });
      expect(logos.keys, [13452]);
      expect(logos[13452], [1, 2, 3]);
    });

    testWidgets('a team without a logo shows its number', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: FtcTeamBadge(teamNumber: 11192)),
      ));
      expect(find.text('11192'), findsOneWidget);
    });
  });
}
