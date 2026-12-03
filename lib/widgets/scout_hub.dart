import 'package:flutter/material.dart' hide Text;

import '../models/team_model.dart';
import '../screens/scouter_home_screen.dart';
import '../theme/elysium_theme.dart';
import 'app_back.dart';
import 'entry_detail_dialog.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'pit_scouting_form.dart';
import 'super_scouting_page.dart';
import 'team_picker.dart';

enum ScoutKind { match, superScouting, pit }

/// The "Scout" section: match scouting, Super Scouting and pit scouting for
/// the current event, switched with one control at the top. Each keeps its
/// place (and any half-filled form) when switching.
class ScoutHub extends StatefulWidget {
  final List<ScoutKind> kinds;
  final ScoutKind initial;

  const ScoutHub({
    super.key,
    this.kinds = ScoutKind.values,
    this.initial = ScoutKind.match,
  });

  @override
  State<ScoutHub> createState() => _ScoutHubState();
}

class _ScoutHubState extends State<ScoutHub> {
  late ScoutKind _kind = widget.initial;
  late final Set<ScoutKind> _visited = {widget.initial};

  @override
  void initState() {
    super.initState();
    FormFocus.instance.addListener(_refresh);
  }

  @override
  void dispose() {
    FormFocus.instance.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  static String _label(ScoutKind kind) => switch (kind) {
        ScoutKind.match => 'Match',
        ScoutKind.superScouting => 'Super',
        ScoutKind.pit => 'Pit',
      };

  static IconData _icon(ScoutKind kind) => switch (kind) {
        ScoutKind.match => Icons.sports_score_rounded,
        ScoutKind.superScouting => Icons.assignment_ind_rounded,
        ScoutKind.pit => Icons.handyman_rounded,
      };

  Widget _page(ScoutKind kind) => WithCurrentEvent(
        prompt: 'Choose the competition you are scouting.',
        builder: (context, competition) => switch (kind) {
          ScoutKind.match => ScouterHomeScreen(
              embedded: true,
              competition: competition,
            ),
          ScoutKind.superScouting =>
            SuperScoutingPage(competition: competition),
          ScoutKind.pit => PitScoutingTab(competition: competition),
        },
      );

  @override
  Widget build(BuildContext context) {
    final kinds = widget.kinds;
    final showSwitch = kinds.length > 1 && !FormFocus.instance.active;
    return Column(
      children: [
        if (showSwitch)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<ScoutKind>(
                showSelectedIcon: false,
                segments: [
                  for (final kind in kinds)
                    ButtonSegment(
                      value: kind,
                      icon: Icon(_icon(kind)),
                      // One line on narrow phones (shrinks instead of wrapping).
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(_label(kind), maxLines: 1),
                      ),
                    ),
                ],
                selected: {_kind},
                onSelectionChanged: (s) => setState(() {
                  _kind = s.first;
                  _visited.add(_kind);
                }),
              ),
            ),
          ),
        Expanded(
          child: IndexedStack(
            index: kinds.indexOf(_kind),
            children: [
              for (final kind in kinds)
                TickerMode(
                  enabled: kind == _kind,
                  child: _visited.contains(kind)
                      ? _page(kind)
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Pit scouting: choose a team of the event, then fill in its pit form.
class PitScoutingTab extends StatefulWidget {
  final CompetitionInfo competition;
  const PitScoutingTab({super.key, required this.competition});

  @override
  State<PitScoutingTab> createState() => _PitScoutingTabState();
}

class _PitScoutingTabState extends State<PitScoutingTab> {
  TeamInfo? _team;

  @override
  void didUpdateWidget(covariant PitScoutingTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.competition.id != widget.competition.id) _team = null;
  }

  /// Back to the team list, after asking.
  Future<void> _leaveForm() async {
    final leave = await confirmDialog(
      context,
      title: 'Leave this form?',
      message: 'The answers you entered for this team will be lost.',
      confirmLabel: 'Leave',
    );
    if (leave && mounted) setState(() => _team = null);
  }

  @override
  Widget build(BuildContext context) {
    final team = _team;
    if (team == null) {
      return TeamPicker(
        competition: widget.competition,
        accent: Elysium.primary,
        onBack: null,
        onSelected: (picked) => setState(() => _team = picked),
      );
    }
    return BackHandler(
      enabled: true,
      onBack: _leaveForm,
      child: FormFocusMarker(
        child: PitScoutingForm(
          key: ValueKey('${widget.competition.id}_${team.number}'),
          competition: widget.competition,
          team: team,
          onBack: _leaveForm,
          onSubmitted: () => setState(() => _team = null),
        ),
      ),
    );
  }
}
