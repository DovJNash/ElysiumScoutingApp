import '../services/locale_service.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import 'dart:math';

import '../models/match_title.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../models/team_model.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/form_library.dart';
import '../services/sync_service.dart';
import '../widgets/event_section.dart';
import '../theme/elysium_theme.dart';
import '../widgets/analytics_dashboard.dart';
import '../widgets/scout_hub.dart';
import '../widgets/form_editor.dart';
import '../widgets/leader_operations_page.dart';
import '../widgets/role_home.dart';
import '../widgets/role_shell.dart';
import '../widgets/shared_scouting_page.dart';
import '../widgets/strategy_section.dart';
import '../widgets/event_bar.dart';
import '../widgets/entry_detail_dialog.dart';

import '../widgets/localized_text.dart';
import '../widgets/filled_by.dart';
import '../widgets/form_viewer.dart';
import '../widgets/pick_several.dart';

/// Leader: whose forms are missing and what nobody scouted (V2.3), then
/// scouting, the data, the pick list, and the event.
/// The submitted forms, the assignments and the form editor open from the home screen; members and codes are in Leader tools
/// (account menu); competitions are created and edited from the event bar.
class LeaderHomeScreen extends StatelessWidget {
  const LeaderHomeScreen({super.key});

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
                tools: [
                  (
                    'Submitted forms',
                    (c) => SubmittedFormsPage(competition: c)
                  ),
                  (
                    'Assign matches',
                    (_) => const LeaderOperationsPage(initialTab: 1)
                  ),
                  ('Scouting forms', (_) => const FormEditorPage()),
                ],
              ),
            ),
          ),
          ShellDestination(
            icon: Icons.assignment_outlined,
            selectedIcon: Icons.assignment_rounded,
            label: 'Scout',
            builder: (_) => const ScoutHub(),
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

/// Every form the team sent at the event (V2.3: from the home screen).
class SubmittedFormsPage extends StatelessWidget {
  final CompetitionInfo competition;
  const SubmittedFormsPage({super.key, required this.competition});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: TopBar(title: const Text('Submitted forms')),
        body: SafeArea(child: _FormsTab(competition: competition)),
      );
}

// ------------------------------------------------------------------- Forms
/// "Scout: Dana". The marks keep an English name in place in a Hebrew line.
String scoutLine(String name) =>
    LocaleService.instance.text('Scout: {name}').replaceAll('{name}',
        '\u2068${name.trim().isEmpty ? '?' : personName(name.trim())}\u2069');

class _Row {
  final DateTime time;
  final ScoutingEntry? scouting;
  final SuperScoutingEntry? superEntry;

  String get scouterId => scouting?.scouterId ?? superEntry!.scouterId;
  String get scouterName => scouting?.scouterName ?? superEntry!.scouterName;
  int get teamNum => scouting?.teamNum ?? superEntry!.teamNum;
  _Row.s(ScoutingEntry e)
      : time = e.createdAtTime,
        scouting = e,
        superEntry = null;
  _Row.sup(SuperScoutingEntry e)
      : time = e.createdAtTime,
        scouting = null,
        superEntry = e;
}

class _FormsTab extends StatefulWidget {
  final CompetitionInfo competition;
  const _FormsTab({required this.competition});

  @override
  State<_FormsTab> createState() => _FormsTabState();
}

/// Every form of the event, newest first. Two filters: who submitted it and
/// which team it is about; several can be chosen in each (V3.2).
class _FormsTabState extends State<_FormsTab> {
  CompetitionInfo get competition => widget.competition;

  /// The accounts and the teams to show (empty: all of them).
  Set<String> _scouts = {};
  Set<int> _teams = {};

  @override
  void didUpdateWidget(covariant _FormsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.competition.id != widget.competition.id) _reset();
  }

  void _reset() {
    _scouts = {};
    _teams = {};
  }

  /// One filter: what is chosen, with an X, and a tap opens the list.
  Widget _filter<T>({
    required String label,
    required String none,
    required List<(T, String)> items,
    required Set<T> chosen,
    required ValueChanged<Set<T>> onChosen,
  }) {
    final t = LocaleService.instance.text;
    return Expanded(
      child: InkWell(
        onTap: () async {
          final picked = await pickSeveral<T>(
            context,
            title: label,
            items: items,
            picked: chosen,
          );
          if (picked != null && mounted) setState(() => onChosen(picked));
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: t(label),
            isDense: true,
            suffixIcon: chosen.isEmpty
                ? const Icon(Icons.arrow_drop_down_rounded)
                : IconButton(
                    tooltip: t('Clear'),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => setState(() => onChosen({})),
                  ),
          ),
          child: material.Text(
            chosen.isEmpty
                ? t(none)
                : [
                    for (final (value, name) in items)
                      if (chosen.contains(value)) '\u2068$name\u2069',
                  ].join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  /// The two filters, over the forms of the event.
  Widget _filters(
    Map<String, String> people,
    Set<int> teams,
    Set<String> scoutsShown,
    Set<int> teamsShown,
  ) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(
          children: [
            _filter<String>(
              label: 'Scouts',
              none: 'Everyone',
              items: [for (final p in people.entries) (p.key, p.value)]..sort(
                  (a, b) => a.$2.toLowerCase().compareTo(b.$2.toLowerCase())),
              chosen: scoutsShown,
              onChosen: (v) => _scouts = v,
            ),
            const SizedBox(width: 10),
            _filter<int>(
              label: 'Teams',
              none: 'All teams',
              items: [for (final n in teams.toList()..sort()) (n, '$n')],
              chosen: teamsShown,
              onChosen: (v) => _teams = v,
            ),
          ],
        ),
      );

  ({Color color, String label}) _accuracyFor(
    ScoutingEntry entry,
    List<ScoutingEntry> competitionEntries,
  ) {
    final peers = competitionEntries
        .where(
          (item) =>
              item.matchNum == entry.matchNum &&
              item.matchLevel == entry.matchLevel &&
              item.matchSet == entry.matchSet &&
              item.teamNum == entry.teamNum &&
              item.scouterId != entry.scouterId,
        )
        .toList();
    if (peers.length < 2) {
      return (color: Elysium.mutedOf(context), label: 'Not enough peer forms');
    }

    ({Color color, String label}) verdict(double error) => error <= 0.35
        ? (color: Elysium.success, label: 'High form accuracy')
        : error >= 0.65
            ? (color: Elysium.danger, label: 'Low form accuracy')
            : (color: Elysium.warning, label: 'Moderate form accuracy');

    if (entry.form.isNotEmpty) {
      final off = AnalyticsService.difference(
        entry,
        peers,
        FormLibrary.instance.dataForm(competition.id, own: false),
      );
      return off == null
          ? (color: Elysium.mutedOf(context), label: 'Not enough peer forms')
          : verdict(off);
    }

    double median(Iterable<num> values) {
      final sorted = [...values]..sort();
      final middle = sorted.length ~/ 2;
      return sorted.length.isOdd
          ? sorted[middle].toDouble()
          : (sorted[middle - 1] + sorted[middle]) / 2;
    }

    double normalizedError(num value, double reference, int floor) =>
        ((value - reference).abs() / max(reference.abs(), floor.toDouble()))
            .clamp(0.0, 1.0);

    final error = [
          normalizedError(
            entry.estimatedFuelValue(entry.autoShoot),
            median(
                peers.map((item) => item.estimatedFuelValue(item.autoShoot))),
            10,
          ),
          normalizedError(
            entry.estimatedFuelValue(entry.autoIntake),
            median(
              peers.map((item) => item.estimatedFuelValue(item.autoIntake)),
            ),
            10,
          ),
          normalizedError(
            entry.estimatedFuelValue(entry.teleopShoot),
            median(
              peers.map((item) => item.estimatedFuelValue(item.teleopShoot)),
            ),
            20,
          ),
          normalizedError(
            entry.estimatedFuelValue(entry.teleopIntake),
            median(
              peers.map((item) => item.estimatedFuelValue(item.teleopIntake)),
            ),
            20,
          ),
          normalizedError(
            entry.driverSkill,
            median(peers.map((item) => item.driverSkill).toList()),
            10,
          ),
        ].reduce((a, b) => a + b) /
        5;
    return verdict(error);
  }

  @override
  Widget build(BuildContext context) {
    final leader = AuthService.instance.currentUser!;
    return ListenableBuilder(
      listenable: DataRepository.instance,
      builder: (context, _) {
        final repo = DataRepository.instance;
        final all = <_Row>[
          ...repo.scouting
              .where((e) => e.competition == competition.id)
              .map(_Row.s),
          ...repo.superScouting
              .where((e) => e.competition == competition.id)
              .map(_Row.sup),
        ]..sort((a, b) => b.time.compareTo(a.time));
        // By account: a scout who got a new name is one person, under the
        // name of the newest form.
        final people = <String, String>{};
        for (final r in all) {
          people.putIfAbsent(r.scouterId, () => personName(r.scouterName));
        }
        final teams = {for (final r in all) r.teamNum};
        // Somebody whose forms are all gone does not hide the others.
        final scoutsShown = _scouts.where(people.containsKey).toSet();
        final teamsShown = _teams.intersection(teams);
        final rows = [
          for (final r in all)
            if ((scoutsShown.isEmpty || scoutsShown.contains(r.scouterId)) &&
                (teamsShown.isEmpty || teamsShown.contains(r.teamNum)))
              r,
        ];
        final t = LocaleService.instance.text;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: SectionTitle(
                      'All Submitted Forms (${rows.length})',
                      subtitle:
                          'Tap to inspect. Lead privilege: delete any form.',
                    ),
                  ),
                  if (scoutsShown.isNotEmpty || teamsShown.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(_reset),
                      child: const Text('Reset'),
                    ),
                ],
              ),
            ),
            if (all.isNotEmpty)
              _filters(people, teams, scoutsShown, teamsShown),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        all.isEmpty
                            ? 'No forms for this event.'
                            : 'No forms match these filters.',
                        style: TextStyle(color: Elysium.mutedOf(context)),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final r = rows[i];
                        final s = r.scouting;
                        final u = r.superEntry;
                        final title = s != null
                            ? '${t(fullMatchTitle(s.matchLevel, s.matchSet, s.matchNum))}'
                                ' · ${t('Team')} ${s.teamNum}'
                            : '${t('Super Scouting')} · '
                                '${u!.v5?.hasMatch == true ? '${t(u.v5!.matchTitle)} · ' : ''}'
                                '${t('Team')} ${u.teamNum}';
                        final synced = s?.isSynced ?? u!.isSynced;

                        return ElysiumCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: s == null
                                ? null
                                : Builder(
                                    builder: (context) {
                                      final status = _accuracyFor(
                                        s,
                                        repo.scouting
                                            .where(
                                              (item) =>
                                                  item.competition ==
                                                  competition.id,
                                            )
                                            .toList(),
                                      );
                                      return Tooltip(
                                        message: status.label,
                                        child: Icon(
                                          status.color == Elysium.success
                                              ? Icons.verified_rounded
                                              : status.color == Elysium.danger
                                                  ? Icons.report_rounded
                                                  : Icons
                                                      .remove_circle_outline_rounded,
                                          color: status.color,
                                        ),
                                      );
                                    },
                                  ),
                            onTap: () => openSubmittedForm(
                              context,
                              match: s,
                              superEntry: u,
                            ),
                            title: material.Text(
                              title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Row(
                              children: [
                                Flexible(
                                  child: material.Text(scoutLine(
                                      s?.scouterName ?? u!.scouterName)),
                                ),
                                if (!synced) ...[
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.cloud_off_rounded,
                                    size: 14,
                                    color: Elysium.warning,
                                  ),
                                ],
                              ],
                            ),
                            trailing: IconButton(
                              tooltip:
                                  LocaleService.instance.text('Delete form'),
                              icon: const Icon(
                                Icons.delete_forever_rounded,
                                color: Elysium.danger,
                              ),
                              onPressed: () async {
                                final ok = await confirmDialog(
                                  context,
                                  title: 'Delete this form?',
                                  message: 'It will be removed for everyone.',
                                );
                                if (!ok) return;
                                if (s != null) {
                                  await SyncService.instance
                                      .deleteScoutingRecord(
                                    entry: s,
                                    requester: leader,
                                  );
                                } else {
                                  await SyncService.instance
                                      .deleteSuperScoutingRecord(
                                    entry: u!,
                                    requester: leader,
                                  );
                                }
                              },
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
