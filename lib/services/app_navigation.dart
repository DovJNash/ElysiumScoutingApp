import 'package:flutter/widgets.dart';

import 'match_assignment_service.dart';

/// "Home" navigation shared by every role screen.
class AppNavigation {
  AppNavigation._();

  /// Increased when the user taps a Home button. Each role screen listens and
  /// returns to its own start view.
  static final ValueNotifier<int> homeRequests = ValueNotifier<int>(0);

  /// A match the scouter chose to start from the "your match is starting"
  /// reminder. The Scout section opens its form and sets this back to null.
  static final ValueNotifier<MatchAssignment?> scoutRequest =
      ValueNotifier<MatchAssignment?>(null);

  /// Closes every page that was opened on top of the role screen (profile,
  /// schedule, leader tools...) and asks the role screen to show its start
  /// view. The user stays signed in: this never goes back to login.
  static void goHome(BuildContext context) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    homeRequests.value++;
  }
}
