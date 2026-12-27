import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/config/supabase_config.dart';
import 'package:frc_scouting_app/models/form_entries.dart';
import 'package:frc_scouting_app/models/form_file.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/models/user_model.dart';
import 'package:frc_scouting_app/screens/leader_home_screen.dart';
import 'package:frc_scouting_app/services/app_settings_service.dart';
import 'package:frc_scouting_app/services/auth_service.dart';
import 'package:frc_scouting_app/services/blob_store.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/data_repository.dart';
import 'package:frc_scouting_app/services/event_now.dart';
import 'package:frc_scouting_app/services/form_drafts.dart';
import 'package:frc_scouting_app/services/form_library.dart';
import 'package:frc_scouting_app/services/ftc_data_service.dart';
import 'package:frc_scouting_app/services/ftc_logo_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/network_service.dart';
import 'package:frc_scouting_app/services/picture_saver.dart';
import 'package:frc_scouting_app/services/pit_scouting_service.dart';
import 'package:frc_scouting_app/services/schedule_service.dart';
import 'package:frc_scouting_app/services/sync_service.dart';
import 'package:frc_scouting_app/services/tba_service.dart';
import 'package:frc_scouting_app/theme/elysium_theme.dart';
import 'package:frc_scouting_app/widgets/admin_tools_page.dart';
import 'package:frc_scouting_app/widgets/analytics_dashboard.dart';
import 'package:frc_scouting_app/widgets/app_back.dart';
import 'package:frc_scouting_app/widgets/assignments_overview.dart';
import 'package:frc_scouting_app/widgets/entry_detail_dialog.dart';
import 'package:frc_scouting_app/widgets/filled_by.dart';
import 'package:frc_scouting_app/widgets/ftc_team_badge.dart';
import 'package:frc_scouting_app/widgets/leader_operations_page.dart';
import 'package:frc_scouting_app/widgets/logo_plate.dart';
import 'package:frc_scouting_app/widgets/my_submissions_sheet.dart';
import 'package:frc_scouting_app/widgets/profile_page.dart';
import 'package:frc_scouting_app/widgets/role_shell.dart';
import 'package:frc_scouting_app/widgets/super_forms_view.dart';
import 'package:frc_scouting_app/widgets/team_event_forms.dart';
import 'package:frc_scouting_app/widgets/team_picker.dart';
import 'package:frc_scouting_app/widgets/what_is_shared_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'own_font.dart';

/// V3: the buttons in the top bar, who filled a form in, what is shared, the
/// white plate behind logos, and the pictures of the assignments (the
/// pictures themselves are in v3_pictures_test.dart).
const event = CompetitionInfo(
  id: '2026test',
  name: 'FIRST Israel District Championship – Hadera',
  teams: [
    TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
    TeamInfo(number: 1690, name: 'Orbit', logoUrl: ''),
  ],
);

TbaMatch qual(int number) => TbaMatch(
      key: '${event.id}_qm$number',
      competitionKey: event.id,
      matchLevel: 'qm',
      matchNumber: number,
      setNumber: 1,
      redTeams: const [1937, 254, 1690],
      blueTeams: const [5951, 2230, 4590],
      scheduledAt: DateTime(2026, 3, 8, 9).add(Duration(minutes: 8 * number)),
      redScore: null,
      blueScore: null,
    );

FormFile fileOf(String kind) => FormFile.tryDecode(
    File('assets/forms/frc-2026-$kind.json').readAsStringSync())!;

FormStamp stamp(String id, String name, {int team = 1690}) => FormStamp(
      id: id,
      uniqueKey: id,
      competition: event.id,
      scouterId: 'me',
      scouterName: name,
      team: team,
      seconds: 100,
      createdAt: '2026-12-24T10:00:00Z',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ScheduleService.instance.watch(() => null);

  setUpAll(() async {
    final rubik = FontLoader('Rubik');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      rubik.addFont(File('assets/fonts/rubik/Rubik-$weight.ttf')
          .readAsBytes()
          .then(ByteData.sublistView));
    }
    await rubik.load();
  });

  Future<void> signIn(String role, {String program = 'frc'}) async {
    SharedPreferences.setMockInitialValues({
      'current_frc_user_v3_${SupabaseConfig.projectRef}': json.encode(
        UserModel(
          id: 'me',
          name: 'Noa',
          role: role,
          teamNumber: 1937,
          program: program,
        ).toMap(),
      ),
      'elysium_offline_credentials': json.encode({'noa': 'only-in-tests'}),
      'tba_matches_${event.id}':
          json.encode([for (var n = 1; n <= 12; n++) qual(n).toJson()]),
      'assignment_overview_v2_${event.id}': json.encode([
        for (final n in [1, 2, 3, 6, 7, 8, 12])
          for (final team in [1937, 254])
            {
              'assigned_to': '$team',
              'user_name': team == 254 ? 'Dana' : 'נועה',
              'match_level': 'qm',
              'set_number': 1,
              'match_number': n,
              'team_number': team,
              'kind': team == 254 ? 'super' : 'scouting',
            },
      ]),
    });
    await AuthService.instance.restoreSession();
  }

  setUp(() async {
    await signIn('Leader');
    await LocaleService.instance.setLocale(const Locale('en'));
    await AppSettingsService.instance.setDarkMode(false);
    BlobStore.debugInstance = MemoryBlobStore();
    FormLibrary.instance
        .debugSet([fileOf('match'), fileOf('super'), fileOf('pit')]);
    await FormDrafts.instance.debugReset();
    DataRepository.instance
      ..scouting = []
      ..superScouting = [];
    PitScoutingService.instance.entries.clear();
    CurrentEvent.instance.debugSet([event], event);
    EventMatches.instance
        .debugSet(event.id, [for (var n = 1; n <= 12; n++) qual(n)]);
    FormFocus.instance.debugReset();
    NetworkService.instance.debugSetAdmin(false);
  });
  tearDown(() => PictureSaver.debugSave = null);

  void phone(WidgetTester tester, [double width = 360, double height = 740]) {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget home) => ListenableBuilder(
        listenable: Listenable.merge(
            [LocaleService.instance, AppSettingsService.instance]),
        builder: (context, _) => MaterialApp(
          theme: Elysium.theme(),
          darkTheme: Elysium.darkTheme(),
          themeMode: AppSettingsService.instance.themeMode,
          builder: (context, child) => Directionality(
            textDirection: LocaleService.instance.isHebrew
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: child!,
          ),
          home: home,
        ),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(app(Scaffold(body: page)));
    await settle(tester);
    expectOwnFont();
  }

  Widget shell() => RoleShell(destinations: [
        for (final label in ['Home', 'Event', 'Data'])
          ShellDestination(
            icon: Icons.circle_outlined,
            selectedIcon: Icons.circle,
            label: label,
            builder: (_) => Text('page $label'),
          ),
      ]);

  Finder inBar(Finder what) =>
      find.descendant(of: find.byType(AppBar), matching: what);

  group('The top bar', () {
    for (final program in ['frc', 'ftc']) {
      for (final language in ['en', 'he']) {
        testWidgets('fits a small phone ($program, $language)', (tester) async {
          phone(tester);
          await signIn('Leader', program: program);
          await LocaleService.instance.setLocale(Locale(language));
          await tester.pumpWidget(app(shell()));
          await settle(tester);
          expect(tester.takeException(), isNull);
          expect(inBar(find.byIcon(Icons.refresh_rounded)), findsOneWidget);
          expect(inBar(find.byIcon(Icons.dark_mode_outlined)), findsOneWidget);
          expect(inBar(find.text(language == 'he' ? 'HEB' : 'ENG')),
              findsOneWidget);
          final account = inBar(find.byType(CircleAvatar));
          expect(account, findsOneWidget);
          for (final icon in [
            inBar(find.byIcon(Icons.refresh_rounded)),
            inBar(find.byIcon(Icons.language_rounded)),
            account,
          ]) {
            final box = tester.getRect(icon);
            expect(box.left, greaterThanOrEqualTo(0));
            expect(box.right, lessThanOrEqualTo(360));
          }
          if (program == 'frc') {
            // The long name is cut, and does not go under the buttons.
            final name = tester.getRect(inBar(find.text(event.name)));
            final refresh =
                tester.getRect(inBar(find.byIcon(Icons.refresh_rounded)));
            expect(name.width, greaterThan(90));
            expect(name.overlaps(refresh), isFalse);
          }
        });
      }
    }

    testWidgets('switches the language and dark mode', (tester) async {
      phone(tester);
      await tester.pumpWidget(app(shell()));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.dark_mode_outlined));
      await settle(tester);
      expect(AppSettingsService.instance.isDarkMode, isTrue);
      expect(find.byTooltip('Light mode'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.light_mode_outlined));
      await settle(tester);
      expect(AppSettingsService.instance.isDarkMode, isFalse);

      await tester.tap(find.text('ENG'));
      await settle(tester);
      expect(LocaleService.instance.isHebrew, isTrue);
      expect(find.text('HEB'), findsOneWidget);
      expect(find.byTooltip('רענון נתוני התחרות'), findsOneWidget);
      await tester.tap(find.text('HEB'));
      await settle(tester);
      expect(LocaleService.instance.isHebrew, isFalse);
    });

    testWidgets('refreshing shows that it is busy, once', (tester) async {
      phone(tester);
      await signIn('Leader', program: 'ftc');
      final answer = Completer<Object?>();
      var asked = 0;
      FtcDataService.debugAnswer = (_) {
        asked++;
        return answer.future;
      };
      addTearDown(() => FtcDataService.debugAnswer = null);
      await tester.pumpWidget(app(shell()));
      await settle(tester);
      asked = 0;
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pump();
      expect(asked, greaterThan(0));
      expect(inBar(find.byType(CircularProgressIndicator)), findsOneWidget);
      expect(find.byIcon(Icons.refresh_rounded), findsNothing);
      // The answer is an empty list; then it reads what comes with the app.
      answer.complete(const []);
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await settle(tester);
      }
      expect(find.byIcon(Icons.refresh_rounded), findsOneWidget);
    });

    testWidgets('the menu and the profile no longer have what moved',
        (tester) async {
      phone(tester);
      await tester.pumpWidget(app(shell()));
      await settle(tester);
      await tester.tap(find.byTooltip('Account and settings'));
      await settle(tester);
      expect(find.text('Profile and sign-in'), findsOneWidget);
      expect(find.text('Log out'), findsOneWidget);
      for (final gone in [
        'Change event',
        'Refresh competition data',
        'Dark mode',
        'Language',
        'What is shared',
      ]) {
        expect(find.text(gone), findsNothing, reason: gone);
      }

      await show(tester, const ProfilePage());
      await tester.drag(find.byType(ListView).first, const Offset(0, -400));
      await settle(tester);
      expect(find.text('Dark mode'), findsNothing);
      expect(find.text('App language'), findsNothing);
      expect(find.text('Log out'), findsOneWidget);
    });
  });

  group('Who filled the form in', () {
    setUp(() {
      final library = FormLibrary.instance;
      DataRepository.instance
        ..scouting = [
          matchEntry(
            library.formFor(FormKind.match, event.id)!,
            FormAnswers(),
            stamp('m', 'Dana'),
            (level: 'qm', set: 1, number: 4),
          ),
        ]
        ..superScouting = [
          superEntry(
            library.formFor(FormKind.superScouting, event.id)!,
            FormAnswers(),
            stamp('s', 'Yoav'),
            (level: 'qm', set: 1, number: 5),
          ),
        ];
      PitScoutingService.instance.entries.add(
        pitEntry(
          library.formFor(FormKind.pit, event.id)!,
          FormAnswers(),
          stamp('p', 'Tamar'),
        ),
      );
    });

    test('is one sentence in both languages', () async {
      expect(filledByLine(' Dana '),
          'Person filling out the form: \u2068Dana\u2069');
      await LocaleService.instance.setLocale(const Locale('he'));
      expect(filledByLine('Dana'), 'הטופס מולא על ידי: \u2068Dana\u2069');
    });

    for (final language in ['en', 'he']) {
      testWidgets('is a line of its own in every list ($language)',
          (tester) async {
        phone(tester);
        await LocaleService.instance.setLocale(Locale(language));
        await show(tester, const SubmittedFormsPage(competition: event));
        expect(find.text(filledByLine('Dana')), findsOneWidget);
        expect(find.text(filledByLine('Yoav')), findsOneWidget);

        await show(
          tester,
          const SingleChildScrollView(
            child: TeamEventForms(eventId: '2026test', team: 1690),
          ),
        );
        for (final name in ['Dana', 'Yoav', 'Tamar']) {
          expect(find.text(filledByLine(name)), findsOneWidget, reason: name);
        }

        await show(
            tester, const MySubmissionsList(superMode: false, all: true));
        expect(find.text(filledByLine('Dana')), findsOneWidget);

        await show(tester, const SuperFormsView(competition: event));
        await tester.tap(find.byType(ListTile));
        await settle(tester);
        expect(find.text(filledByLine('Yoav')), findsOneWidget);

        await show(
          tester,
          const FilledByBanner(name: 'Dana', createdAt: '2026-12-24T10:00:00Z'),
        );
        expect(find.text(filledByLine('Dana')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('a long name is not cut at 340 px', (tester) async {
    phone(tester, 340);
    const name = 'Alexandra Ben-Shitrit Mizrahi';
    final library = FormLibrary.instance;
    DataRepository.instance
      ..scouting = [
        matchEntry(
          library.formFor(FormKind.match, event.id)!,
          FormAnswers(),
          stamp('m', name),
          (level: 'qm', set: 1, number: 4),
        ),
      ]
      ..superScouting = [
        superEntry(
          library.formFor(FormKind.superScouting, event.id)!,
          FormAnswers(),
          stamp('s', name),
          (level: 'qm', set: 1, number: 5),
        ),
      ];
    for (final language in ['en', 'he']) {
      await LocaleService.instance.setLocale(Locale(language));
      for (final page in <Widget>[
        const SubmittedFormsPage(competition: event),
        const SingleChildScrollView(
          child: TeamEventForms(eventId: '2026test', team: 1690),
        ),
        const MySubmissionsList(superMode: false, all: true),
        const FilledByBanner(name: name, createdAt: '2026-12-24T10:00:00Z'),
      ]) {
        await show(tester, page);
        final lines = find.text(filledByLine(name));
        expect(lines, findsWidgets);
        for (final line in lines.evaluate()) {
          final box = tester.getRect(find.byWidget(line.widget));
          expect(box.left, greaterThanOrEqualTo(0));
          expect(box.right, lessThanOrEqualTo(340));
          final text = line.renderObject! as RenderParagraph;
          expect(text.didExceedMaxLines, isFalse);
          expect(text.textSize.width, lessThanOrEqualTo(box.width));
        }
        expect(tester.takeException(), isNull);
      }
    }
  });

  group('What is shared', () {
    for (final language in ['en', 'he']) {
      testWidgets('opens from the Data page ($language)', (tester) async {
        phone(tester);
        await LocaleService.instance.setLocale(Locale(language));
        await show(tester, const AnalyticsDashboard(fixedCompetition: event));
        expect(tester.takeException(), isNull);
        final t = LocaleService.instance.text;
        // Our forms and all forms stay on one line next to it.
        for (final label in ['Our forms', 'All forms', 'What is shared']) {
          expect(tester.getSize(find.text(t(label))).height, lessThan(24),
              reason: label);
        }
        await tester.tap(find.text(t('What is shared')));
        await settle(tester);
        expect(find.byType(WhatIsSharedPage), findsOneWidget);
        expect(
          find.text(
              t('The robot picture from Pit Scouting is seen by all teams.')),
          findsOneWidget,
        );
        expect(find.textContaining('oordinator'), findsNothing);
        expect(find.textContaining('רכזים'), findsNothing);
        expect(find.textContaining('minors'), findsNothing);
        expect(find.textContaining('קטינים'), findsNothing);
      });
    }

    test('logging out removes and keeps what the page says', () async {
      final store = BlobStore.instance;
      final others = 'all_teams_v1_${SupabaseConfig.projectRef}';
      await store.write('${others}_index', json.encode(['${others}_x']));
      await store.write('${others}_x', '{}');
      await store.write('form_drafts_me', '[]');
      DataRepository.instance.scouting = [
        matchEntry(
          FormLibrary.instance.formFor(FormKind.match, event.id)!,
          FormAnswers(),
          stamp('m', 'Dana'),
          (level: 'qm', set: 1, number: 4),
        ),
      ];
      await AuthService.instance.logout();
      expect(AuthService.instance.currentUser, isNull);
      expect(await store.read('${others}_x'), isNull);
      expect(await store.read('form_drafts_me'), '[]');
      expect(DataRepository.instance.scouting, hasLength(1));
    });
  });

  group('The shared plan is gone', () {
    testWidgets('from the Leader tools and the admin tools', (tester) async {
      phone(tester, 900, 2400);
      await show(tester, const LeaderOperationsPage());
      expect(find.text('Shared plan'), findsNothing);
      NetworkService.instance.debugSetAdmin(true);
      await show(tester, const AdminToolsPage());
      expect(find.text('Teams waiting'), findsOneWidget);
      expect(find.text('Event coordinators'), findsNothing);
    });
  });

  group('Logos', () {
    /// A real picture, once it is decoded.
    Future<void> showLogo(WidgetTester tester, Widget logo) async {
      await tester.pumpWidget(app(Scaffold(body: Center(child: logo))));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await tester.pump();
    }

    testWidgets('stand on one white plate, also in dark mode', (tester) async {
      await AppSettingsService.instance.setDarkMode(true);
      await showLogo(
        tester,
        const TeamLogo(
          team: TeamInfo(number: 1937, name: 'Elysium', logoUrl: ''),
          size: 40,
        ),
      );
      expect(find.byType(LogoPlate), findsOneWidget);
      expect(tester.getSize(find.byType(TeamLogo)), const Size(40, 40));
      final box = tester.widget<DecoratedBox>(find
          .descendant(
              of: find.byType(LogoPlate), matching: find.byType(DecoratedBox))
          .first);
      expect((box.decoration as BoxDecoration).color, Colors.white);
    });

    testWidgets('a number has no plate, an uploaded FTC logo has one',
        (tester) async {
      await showLogo(
        tester,
        const TeamLogo(team: TeamInfo(number: 9, name: 'x', logoUrl: '')),
      );
      expect(find.byType(LogoPlate), findsNothing);

      FtcLogoService.instance.debugReset(uploaded: {
        13452: File('assets/images/elysium_icon.png').readAsBytesSync(),
      });
      addTearDown(FtcLogoService.instance.debugReset);
      await showLogo(tester, const FtcTeamBadge(teamNumber: 13452));
      expect(find.byType(LogoPlate), findsOneWidget);
      expect(tester.getSize(find.byType(FtcTeamBadge)), const Size(40, 40));
      await showLogo(tester, const FtcTeamBadge(teamNumber: 7));
      expect(find.byType(LogoPlate), findsNothing);
    });
  });

  group('Save as image', () {
    for (final program in ['frc', 'ftc']) {
      testWidgets('saves the assignments and the breaks ($program)',
          (tester) async {
        phone(tester);
        await signIn('Leader', program: program);
        final saved = <String, int>{};
        PictureSaver.debugSave =
            (name, bytes) async => saved[name] = bytes.length;
        await show(tester, const AssignmentsOverview(competition: event));
        await tester.runAsync(() async {
          await tester.tap(find.text('Save as image'));
          await Future<void>.delayed(const Duration(milliseconds: 1500));
        });
        await settle(tester);
        expect(saved.keys, ['Elysium shifts 2026test']);
        expect(saved.values.first, greaterThan(5000));
        expect(
            find.textContaining('Elysium shifts 2026test.png'), findsOneWidget);

        await tester.tap(find.text('By person'));
        await settle(tester);
        await tester.ensureVisible(find.text('Save as image'));
        await tester.runAsync(() async {
          await tester.tap(find.text('Save as image'));
          await Future<void>.delayed(const Duration(milliseconds: 1500));
        });
        await settle(tester);
        expect(saved.keys.last, 'Elysium breaks 2026test');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('is only for Leaders', (tester) async {
      phone(tester);
      await signIn('Scouter');
      await show(tester, const AssignmentsOverview(competition: event));
      expect(find.text('By person'), findsOneWidget);
      expect(find.text('Save as image'), findsNothing);
    });
  });

  // Last: the app stays offline from here on.
  group('Without internet', () {
    setUp(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (_) async => ['none'],
      );
      await SyncService.instance.initialize();
    });
    for (final language in ['en', 'he']) {
      testWidgets('the bar still fits, and says so ($language)',
          (tester) async {
        phone(tester);
        await LocaleService.instance.setLocale(Locale(language));
        await tester.pumpWidget(app(shell()));
        await settle(tester);
        expect(tester.takeException(), isNull);
        final cloud = inBar(find.byIcon(Icons.cloud_off_rounded));
        expect(cloud, findsOneWidget);
        await tester.tap(cloud);
        await settle(tester);
        expect(
            find.text(LocaleService.instance.text('Offline')), findsOneWidget);
        await tester.pump(const Duration(seconds: 3));
      });
    }
  });
}
