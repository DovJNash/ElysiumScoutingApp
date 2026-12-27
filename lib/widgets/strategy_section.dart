import 'package:flutter/material.dart' hide Text;

import '../models/team_model.dart';
import 'compare_view.dart';
import 'form_blocks.dart';
import 'match_plan_view.dart';
import 'pick_list_view.dart';

enum StrategyTab { picks, plans, compare }

/// What the team does with the numbers (V2.3): the pick list, the plans for
/// our matches, and teams side by side. For Strategy members and Leaders.
class StrategySection extends StatefulWidget {
  final CompetitionInfo competition;
  const StrategySection({super.key, required this.competition});

  /// The open tab; the home screen chooses one before it opens the section.
  static final ValueNotifier<StrategyTab> tab =
      ValueNotifier<StrategyTab>(StrategyTab.picks);

  @override
  State<StrategySection> createState() => _StrategySectionState();
}

class _StrategySectionState extends State<StrategySection> {
  List<int> _compared = [];

  @override
  void didUpdateWidget(covariant StrategySection old) {
    super.didUpdateWidget(old);
    if (old.competition.id != widget.competition.id) _compared = [];
  }

  /// Puts a team next to the ones already there; the oldest makes room.
  void _compare(int robot) {
    setState(() {
      final others = _compared.where((r) => r != robot).toList();
      _compared = [
        ...others.skip(others.length < maxCompared ? 0 : 1),
        robot,
      ];
    });
    StrategySection.tab.value = StrategyTab.compare;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: StrategySection.tab,
        builder: (context, tab, _) => Column(children: [
          TextTabs<StrategyTab>(
            tabs: const [
              (StrategyTab.picks, 'Pick list'),
              (StrategyTab.plans, 'Match plans'),
              (StrategyTab.compare, 'Compare'),
            ],
            selected: tab,
            onSelected: (t) => StrategySection.tab.value = t,
          ),
          Expanded(
            child: switch (tab) {
              StrategyTab.picks => PickListView(
                  competition: widget.competition,
                  onCompare: _compare,
                ),
              StrategyTab.plans =>
                MatchPlanList(competition: widget.competition),
              StrategyTab.compare => CompareView(
                  competition: widget.competition,
                  teams: _compared,
                  onChanged: (teams) => setState(() => _compared = teams),
                ),
            },
          ),
        ]),
      );
}
