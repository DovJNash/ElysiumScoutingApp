import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/match_title.dart';
import '../models/scouting_entry.dart';
import '../models/user_model.dart';
import '../services/all_teams_data_service.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/ftc_data_service.dart';
import '../services/locale_service.dart';
import '../services/pit_scouting_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart' show FilledByBanner;
import 'filled_by.dart';
import 'form_viewer.dart';
import 'localized_text.dart';

/// Every form sent for one robot at an event (V2.2.5): match forms (our
/// scouts' and, once they are open, those of the other teams), Super
/// Scouting and pit forms. A tap opens the form.
class TeamEventForms extends StatefulWidget {
  final String eventId;
  final int team;
  const TeamEventForms({super.key, required this.eventId, required this.team});

  /// For those who also have the Data page; FTC has no forms yet.
  static bool shownFor(String eventId) {
    final role = AuthService.instance.currentUser?.role;
    return eventId.isNotEmpty &&
        !FtcDataService.isFtcEventKey(eventId) &&
        (role == UserRole.leader || role == UserRole.strategy);
  }

  /// [ours] first, then the forms only [others] has; in match order.
  static List<ScoutingEntry> matchForms(
    Iterable<ScoutingEntry> ours,
    Iterable<ScoutingEntry> others, {
    required String eventId,
    required int team,
  }) {
    final byId = <String, ScoutingEntry>{};
    for (final e in [...ours, ...others]) {
      if (e.competition == eventId && e.teamNum == team) {
        byId.putIfAbsent(e.id, () => e);
      }
    }
    const levels = ['pm', 'qm', 'ef', 'qf', 'sf', 'f'];
    int order(ScoutingEntry a, ScoutingEntry b) {
      for (final d in [
        levels.indexOf(a.matchLevel) - levels.indexOf(b.matchLevel),
        a.matchSet - b.matchSet,
        a.matchNum - b.matchNum,
      ]) {
        if (d != 0) return d;
      }
      return a.createdAt.compareTo(b.createdAt);
    }

    return byId.values.toList()..sort(order);
  }

  @override
  State<TeamEventForms> createState() => _TeamEventFormsState();
}

class _TeamEventFormsState extends State<TeamEventForms> {
  List<ScoutingEntry> _others = const [];

  @override
  void initState() {
    super.initState();
    unawaited(DataRepository.instance.pullRemote());
    unawaited(_loadOthers());
  }

  /// Not open yet, or no connection and no saved copy: only our forms.
  Future<void> _loadOthers() async {
    try {
      final all = await AllTeamsDataService.instance.load(widget.eventId);
      if (mounted) setState(() => _others = all.entries);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(
          [DataRepository.instance, PitScoutingService.instance],
        ),
        builder: (context, _) => _forms(context),
      );

  Widget _forms(BuildContext context) {
    final muted = Elysium.mutedOf(context);
    final ours = DataRepository.instance.scouting;
    final matches = TeamEventForms.matchForms(
      ours,
      _others,
      eventId: widget.eventId,
      team: widget.team,
    );
    final reports = [
      for (final e in DataRepository.instance.superScouting)
        if (e.competition == widget.eventId && e.teamNum == widget.team) e,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final pits = [
      for (final e in PitScoutingService.instance.entries)
        if (e.competition == widget.eventId && e.teamNum == widget.team) e,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    const strong = TextStyle(fontWeight: FontWeight.w600);
    final small = TextStyle(color: muted, fontSize: 13);
    // Who filled the form in is the first line when there is no match.
    Widget row(
        String title, String name, String createdAt, VoidCallback onTap) {
      final time = FilledByBanner.formatTime(createdAt);
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title.isNotEmpty) Text(title, style: strong),
                    if (name.isNotEmpty || title.isEmpty)
                      FilledByLine(name, style: title.isEmpty ? strong : small),
                    // The direction marks keep the date readable in Hebrew.
                    if (time.isNotEmpty)
                      material.Text('\u2066$time\u2069', style: small),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: muted),
            ],
          ),
        ),
      );
    }

    List<Widget> group(String title, List<Widget> rows) => rows.isEmpty
        ? const []
        : [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
              child: material.Text(
                '${LocaleService.instance.text(title)} (${rows.length})',
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            for (final (i, r) in rows.indexed) ...[
              if (i > 0) const Divider(height: 1),
              r,
            ],
          ];

    if (matches.isEmpty && reports.isEmpty && pits.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
        child: Text(
          'No forms were sent for this team yet.',
          style: TextStyle(color: muted),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...group('Match forms', [
          for (final e in matches)
            row(
              fullMatchTitle(e.matchLevel, e.matchSet, e.matchNum),
              e.scouterName,
              e.createdAt,
              // Forms of other teams can only be read.
              () => openSubmittedForm(
                context,
                match: e,
                canEdit: ours.any((o) => o.id == e.id),
              ),
            ),
        ]),
        ...group('Super Scouting', [
          for (final e in reports)
            row(
              e.v5?.matchTitle ?? '',
              e.scouterName,
              e.createdAt,
              () => openSubmittedForm(context, superEntry: e),
            ),
        ]),
        ...group('Pit Scouting', [
          for (final e in pits)
            row(
              '',
              e.scouterName,
              e.createdAt,
              () => openSubmittedForm(context, pit: e),
            ),
        ]),
      ],
    );
  }
}
