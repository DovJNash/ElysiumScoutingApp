import 'package:flutter/material.dart' hide Text;

import '../widgets/assignments_overview.dart';
import '../widgets/analytics_dashboard.dart';
import '../widgets/event_bar.dart';
import '../widgets/match_schedule_page.dart';
import '../widgets/role_shell.dart';
import '../widgets/scout_hub.dart';

/// Strategy: Super Scouting first, plus match and pit scouting, the data and
/// the schedule of the current event.
class StrategyHomeScreen extends StatelessWidget {
  const StrategyHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(
        destinations: [
          ShellDestination(
            icon: Icons.assignment_ind_outlined,
            selectedIcon: Icons.assignment_ind_rounded,
            label: 'Scout',
            builder: (_) => const ScoutHub(initial: ScoutKind.superScouting),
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
            icon: Icons.calendar_month_outlined,
            selectedIcon: Icons.calendar_month_rounded,
            label: 'Schedule',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) =>
                  ScheduleSection(competition: competition),
            ),
          ),
        ],
      );
}
