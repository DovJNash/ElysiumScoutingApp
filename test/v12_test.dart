import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/auth_service.dart';

void main() {
  group('Password rules', () {
    test('at least 5 characters', () {
      expect(AuthService.passwordProblem('abcd'), isNotNull);
      expect(AuthService.passwordProblem('abcde'), isNull);
    });

    test('no spaces of any kind', () {
      expect(AuthService.passwordProblem('abc def'), isNotNull);
      expect(AuthService.passwordProblem('abcdef '), isNotNull);
      expect(AuthService.passwordProblem('abc\tdef'), isNotNull);
      expect(AuthService.passwordProblem('Elysium1937!'), isNull);
    });
  });

  test('a TBA event has no creator; an app-made competition keeps one', () {
    const tba = CompetitionInfo(id: '2027isde1', name: 'ISR 1', teams: []);
    const mine = CompetitionInfo(
      id: 'practice',
      name: 'Practice',
      teams: [],
      createdBy: 'leader-1',
    );
    expect(tba.createdBy, '');
    expect(mine.createdBy, 'leader-1');
  });

  test('Google sign-in is offered on Android, not on Windows', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(AuthService.googleSignInAvailable, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(AuthService.googleSignInAvailable, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}
