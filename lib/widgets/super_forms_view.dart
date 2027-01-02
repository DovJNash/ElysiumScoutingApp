import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/form_file.dart';
import '../models/super_scouting_entry.dart';
import '../models/team_model.dart';
import '../services/data_repository.dart';
import '../services/locale_service.dart';
import '../services/super_summary.dart';
import '../theme/elysium_theme.dart';
import 'app_back.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'simple_charts.dart';
import 'team_numbers_view.dart' show shortNumber, warningOf;
import 'team_picker.dart';
import 'filled_by.dart';
import 'form_viewer.dart';

/// The Super Scouting reports of the event, one by one: the teams that have
/// reports, then each team's reports. They are not part of the data analysis
/// (which uses the match forms only).
class SuperFormsView extends StatefulWidget {
  final CompetitionInfo competition;

  /// These reports in place of the team's own, only to read (V3.3: those of
  /// the teams that share).
  final List<SuperScoutingEntry>? forms;
  const SuperFormsView({super.key, required this.competition, this.forms});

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
          final reports = (widget.forms ??
                  DataRepository.instance.superScouting)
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
    final summary = SuperSummary.of(reports);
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
                  subtitle: summary == null ? 'Tap a report to read it.' : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (summary != null) ...[
            _Summary(summary),
            const SizedBox(height: 24),
            const SectionTitle('Every report',
                subtitle: 'Tap a report to read it.'),
            const SizedBox(height: 10),
          ],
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
                onTap: () => openSubmittedForm(context,
                    superEntry: e, canEdit: widget.forms == null),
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

/// What all reports of a team say together (V3.2): the ratings, how often
/// each answer was given, and the newest notes.
class _Summary extends StatelessWidget {
  final SuperSummary summary;
  const _Summary(this.summary);

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    final muted = Elysium.mutedOf(context);
    final few = summary.reports == 1
        ? 'Only 1 report, so this can change a lot.'
        : summary.matches == 1
            ? 'Only 1 match scouted, so these numbers can change a lot.'
            : null;
    return LayoutBuilder(builder: (context, box) {
      // Two next to each other on a laptop.
      final width = box.maxWidth < 700 ? box.maxWidth : (box.maxWidth - 32) / 2;
      Widget part(List<Widget> children) => Wrap(
            spacing: 32,
            children: [
              for (final child in children)
                SizedBox(width: width, child: child),
            ],
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Summary'),
          if (few != null) ...[
            const SizedBox(height: 4),
            Text(few,
                style: TextStyle(
                    color: warningOf(context), fontWeight: FontWeight.w600)),
          ],
          part([for (final n in summary.numbers) _number(context, n)]),
          part([
            for (final a in summary.answers)
              _line(
                context,
                a.question.title,
                [
                  for (final (value, times) in a.counts)
                    '${a.question.option(value)?.shown ?? t(value)}: $times',
                ].inLine(),
              ),
          ]),
          if (summary.notes.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionTitle('Newest notes'),
            for (final note in summary.notes) ...[
              const SizedBox(height: 10),
              material.Text(
                [
                  if (note.report.v5?.matchTitle case final match?
                      when match.isNotEmpty)
                    t(match),
                  note.question.title,
                ].inLine(),
                style: TextStyle(color: muted, fontSize: 13),
              ),
              material.Text(note.text),
            ],
          ],
        ],
      );
    });
  }

  Widget _line(BuildContext context, String label, String value,
          [Widget? under]) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: material.Text(label)),
              const SizedBox(width: 16),
              Expanded(
                child: material.Text(value,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ]),
            if (under != null) under,
          ],
        ),
      );

  /// The average, and the rating in each match.
  Widget _number(BuildContext context, SuperNumber n) {
    final rating = n.question.kind == QuestionKind.rating;
    final bars = [
      for (final (match, value) in n.byMatch)
        if (match.isNotEmpty) (match, value),
    ];
    return _line(
      context,
      n.question.title,
      '${shortNumber(n.average)}${rating ? '/5' : ''}',
      bars.where((b) => b.$2 != null).length < 2
          ? null
          : Padding(
              padding: const EdgeInsets.only(top: 6),
              child: BarsChart(
                title: 'By match',
                bars: bars,
                top: rating ? 5 : null,
                height: 40,
                values: true,
                format: shortNumber,
              ),
            ),
    );
  }
}
