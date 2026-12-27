import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/super_scouting_entry.dart';
import '../models/team_model.dart';
import '../services/data_repository.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'app_back.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'team_picker.dart';
import 'filled_by.dart';
import 'form_viewer.dart';

/// The Super Scouting reports of the event, one by one: the teams that have
/// reports, then each team's reports. They are not part of the data analysis
/// (which uses the match forms only).
class SuperFormsView extends StatefulWidget {
  final CompetitionInfo competition;
  const SuperFormsView({super.key, required this.competition});

  @override
  State<SuperFormsView> createState() => _SuperFormsViewState();
}

class _SuperFormsViewState extends State<SuperFormsView> {
  int? _team;

  TeamInfo _info(int number) =>
      widget.competition.teams.where((t) => t.number == number).firstOrNull ??
      TeamInfo.unlisted(number);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: DataRepository.instance,
        builder: (context, _) {
          final reports = DataRepository.instance.superScouting
              .where((e) =>
                  e.competition == widget.competition.id && !e.isPractice)
              .toList()
            ..sort((a, b) => b.createdAtTime.compareTo(a.createdAtTime));
          if (reports.isEmpty) {
            return const EmptyState(
              icon: Icons.visibility_outlined,
              title: 'No Super Scouting reports for this competition yet.',
            );
          }
          final team = _team;
          return team == null ? _teams(reports) : _reports(team, reports);
        },
      );

  Widget _teams(List<SuperScoutingEntry> reports) {
    final counts = <int, int>{};
    for (final e in reports) {
      counts[e.teamNum] = (counts[e.teamNum] ?? 0) + 1;
    }
    final teams = counts.keys.toList()..sort();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const SectionTitle(
          'Super Scouting reports',
          subtitle: 'Read each report. They are not part of the data analysis.',
        ),
        const SizedBox(height: 10),
        for (final number in teams)
          ElysiumCard(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: TeamLogo(team: _info(number), size: 34),
              title: Text(
                '$number',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle:
                  _info(number).name.isEmpty || _info(number).name == '$number'
                      ? null
                      : Text(_info(number).name),
              trailing: material.Text(
                '${counts[number]} ${LocaleService.instance.text(counts[number] == 1 ? 'report' : 'reports')}',
              ),
              onTap: () => setState(() => _team = number),
            ),
          ),
      ],
    );
  }

  Widget _reports(int number, List<SuperScoutingEntry> all) {
    final reports = all.where((e) => e.teamNum == number).toList();
    final t = LocaleService.instance.text;
    return BackHandler(
      enabled: true,
      onBack: () => setState(() => _team = null),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: t('Back'),
                onPressed: () => setState(() => _team = null),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              Expanded(
                child: SectionTitle(
                  '${t('Team')} $number',
                  subtitle: 'Tap a report to read it.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final e in reports)
            ElysiumCard(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: material.Text(
                  (e.v5?.matchTitle ?? '').isEmpty
                      ? t('No match')
                      : t(e.v5!.matchTitle),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FilledByLine(e.scouterName),
                    material.Text(_date(e.createdAtTime)),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => openSubmittedForm(context, superEntry: e),
              ),
            ),
        ],
      ),
    );
  }

  static String _date(DateTime utc) {
    final d = utc.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }
}
