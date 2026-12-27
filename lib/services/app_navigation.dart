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

  /// A section the home screen wants to open (V2.3), by its label. The shell
  /// opens it and sets this back to null.
  static final ValueNotifier<String?> sectionRequest =
      ValueNotifier<String?>(null);

  /// "Choose a match myself" on the home screen (V2.3): the Scout section
  /// opens on the list of matches instead of the to-do list.
  static final ValueNotifier<bool> pickMatchRequest =
      ValueNotifier<bool>(false);

  static void openSection(String label) => sectionRequest.value = label;

  /// Opens the form of a match and its robot.
  static void scout(MatchAssignment assignment) {
    // Older assignments without a robot: the to-do list asks which one.
    if (assignment.hasTeam) scoutRequest.value = assignment;
    openSection('Scout');
  }

  /// Closes every page that was opened on top of the role screen (profile,
  /// schedule, leader tools...) and asks the role screen to show its start
  /// view. The user stays signed in: this never goes back to login.
  static void goHome(BuildContext context) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    homeRequests.value++;
  }
}
