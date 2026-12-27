import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/current_event.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/widgets/app_back.dart';
import 'package:frc_scouting_app/widgets/event_bar.dart';

void main() {
  const practice = CompetitionInfo(
    id: 'practice',
    name: 'Practice Day',
    teams: [TeamInfo(number: 1937, name: 'Elysium', logoUrl: '')],
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.instance.setLocale(const Locale('en'));
  });

  testWidgets('pages that need an event ask for one, then show it',
      (tester) async {
    CurrentEvent.instance.debugSet([practice], null);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const EventTitle(),
              Expanded(
                child: WithCurrentEvent(
                  builder: (_, competition) => Text('Page of ${competition.id}'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Choose your event'), findsWidgets);
    expect(find.text('Page of practice'), findsNothing);

    await CurrentEvent.instance.select(practice);
    await tester.pump();
    expect(find.text('Practice Day'), findsOneWidget);
    expect(find.text('Page of practice'), findsOneWidget);
  });

  testWidgets('the back button goes to the deepest screen that wants it',
      (tester) async {
    final calls = <String>[];
    Widget handlers({required bool innerEnabled}) => MaterialApp(
          home: BackHandler(
            enabled: true,
            onBack: () => calls.add('outer'),
            child: BackHandler(
              enabled: innerEnabled,
              onBack: () => calls.add('inner'),
              child: const SizedBox(),
            ),
          ),
        );

    await tester.pumpWidget(handlers(innerEnabled: true));
    await tester.pump();
    expect(AppBack.instance.wantsBack, isTrue);
    expect(AppBack.instance.handle(), isTrue);
    expect(calls, ['inner']);

    await tester.pumpWidget(handlers(innerEnabled: false));
    await tester.pump();
    expect(AppBack.instance.handle(), isTrue);
    expect(calls, ['inner', 'outer']);

    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    expect(AppBack.instance.wantsBack, isFalse);
    expect(AppBack.instance.handle(), isFalse);
  });

  testWidgets('a hidden tab does not take the back button', (tester) async {
    var called = false;
    await tester.pumpWidget(
      MaterialApp(
        home: TickerMode(
          enabled: false,
          child: BackHandler(
            enabled: true,
            onBack: () => called = true,
            child: const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(AppBack.instance.handle(), isFalse);
    expect(called, isFalse);
  });

  testWidgets('a form on screen hides the navigation until it closes',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: FormFocusMarker(child: SizedBox())),
    );
    await tester.pump();
    expect(FormFocus.instance.active, isTrue);
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pump();
    expect(FormFocus.instance.active, isFalse);
  });
}
