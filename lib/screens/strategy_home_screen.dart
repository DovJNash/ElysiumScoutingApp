import 'package:flutter/material.dart' hide Text;

import '../widgets/event_section.dart';
import '../widgets/analytics_dashboard.dart';
import '../widgets/event_bar.dart';
import '../widgets/role_home.dart';
import '../widgets/role_shell.dart';
import '../widgets/shared_scouting_page.dart';
import '../widgets/scout_hub.dart';
import '../widgets/strategy_section.dart';
import '../services/team_rpc.dart';

/// Strategy: our next match and the pick list first (V2.3), then scouting,
/// the data, the pick list, and the event.
class StrategyHomeScreen extends StatelessWidget {
  const StrategyHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => SectionsWithShared(
        destinations: [
          ShellDestination(
            icon: Icons.home_outlined,
            selectedIcon: Icons.home_rounded,
            label: 'Home',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) => RoleHome(
                key: ValueKey(competition.id),
                competition: competition,
              ),
            ),
          ),
          ShellDestination(
            icon: Icons.assignment_outlined,
            selectedIcon: Icons.assignment_rounded,
            label: 'Scout',
            builder: (_) => ScoutHub(
              // FTC's Super Scouting has no questions yet.
              initial: isFtcAccount ? ScoutKind.match : ScoutKind.superScouting,
            ),
          ),
          ShellDestination(
            icon: Icons.bar_chart_outlined,
            selectedIcon: Icons.bar_chart_rounded,
            label: 'Data',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) => AnalyticsDashboard(
                key: ValueKey(competition.id),
                fixedCompetition: competition,
              ),
            ),
          ),
          ShellDestination(
            icon: Icons.format_list_numbered_rounded,
            selectedIcon: Icons.format_list_numbered_rounded,
            label: 'Strategy',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) =>
                  StrategySection(competition: competition),
            ),
          ),
          ShellDestination(
            icon: Icons.calendar_month_outlined,
            selectedIcon: Icons.calendar_month_rounded,
            label: 'Event',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) =>
                  EventSection(competition: competition),
            ),
          ),
        ],
      );
}
