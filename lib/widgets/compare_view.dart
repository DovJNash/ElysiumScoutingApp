import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/form_file.dart';
import '../models/team_model.dart';
import '../services/analytics_service.dart';
import '../services/event_now.dart';
import '../services/locale_service.dart';
import '../services/pick_list_service.dart';
import '../theme/elysium_theme.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'pick_list_view.dart';
import 'team_picker.dart';

/// The most teams next to each other: more do not fit on a phone.
const int maxCompared = 4;

/// Up to four teams side by side (V2.3): the same numbers as on the Data
/// page, the best of each row in bold.
class CompareView extends StatefulWidget {
  final CompetitionInfo competition;
  final List<int> teams;
  final ValueChanged<List<int>> onChanged;

  const CompareView({
    super.key,
    required this.competition,
    required this.teams,
    required this.onChanged,
  });

  @override
  State<CompareView> createState() => _CompareViewState();
}

/// A row of the table. [best]: the columns that are the best in it.
typedef _Line = ({String label, List<String> values, Set<int> best});

class _CompareViewState extends State<CompareView> {
  @override
  void initState() {
    super.initState();
    unawaited(EventNumbers.instance.open(widget.competition));
    unawaited(PickListService.instance.open(widget.competition.id));
  }

  Future<void> _add() async {
    final robot = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _TeamSearch(
        competition: widget.competition,
        without: widget.teams.toSet(),
      ),
    );
    if (robot != null) widget.onChanged([...widget.teams, robot]);
  }

  List<_Line> _lines() {
    final numbers = [
      for (final robot in widget.teams) EventNumbers.instance.of(robot),
    ];
    String t(String key) => LocaleService.instance.text(key);

    /// The columns with the highest number (none when all are the same).
    Set<int> best(List<num?> values) {
      final known = values.whereType<num>().toList();
      if (known.length < 2) return const {};
      final top = known.reduce(max);
      if (known.every((v) => v == top) || top <= 0) return const {};
      return {
        for (final (i, v) in values.indexed)
          if (v == top) i,
      };
    }

    _Line text(String label, String Function(TeamStandingSummary t) value) => (
          label: t(label),
          values: [for (final n in numbers) n == null ? '-' : value(n)],
          best: const {},
        );

    final wanted = [
      for (final r in PickListService.instance.rows)
        if (!r.doNotPick) r.robot,
    ];
    final lines = <_Line>[
      for (final metric in metricsOf(widget.competition.id))
        (
          label: t(metric.label),
          values: [
            for (final n in numbers)
              metric.format(n == null ? null : metric.valueOf(n)),
          ],
          best: best(
              [for (final n in numbers) n == null ? null : metric.valueOf(n)]),
        ),
      text('Lowest and highest', (n) {
        final range = n.pointsRange;
        return range == null
            ? '-'
            : '\u2066${range.$1.round()}-${range.$2.round()}\u2069';
      }),
      text(
          'Consistency',
          (n) => n.consistency == Consistency.unknown
              ? '-'
              : t(n.consistency.label)),
      text('Climb level', (n) {
        final question = n.form.about(QuestionTopic.climb);
        final answer = n.common[question?.key] ?? '';
        return answer.isEmpty ? '-' : question?.option(answer)?.shown ?? answer;
      }),
      text('Matches scouted', (n) => '${n.matchesScouted}'),
      if (wanted.isNotEmpty)
        (
          label: t('Pick list'),
          values: [
            for (final robot in widget.teams)
              wanted.contains(robot)
                  ? '\u2066#${wanted.indexOf(robot) + 1}\u2069'
                  : PickListService.instance.of(robot)?.doNotPick == true
                      ? t('Do not pick')
                      : '-',
          ],
          best: const {},
        ),
    ];
    // A row that says nothing about any of them only takes space.
    return [
      for (final line in lines)
        if (line.values.any((v) => v != '-')) line,
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable:
            Listenable.merge([EventNumbers.instance, PickListService.instance]),
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) => _page(context, box.maxWidth),
        ),
      );

  /// Words may use two lines. A number never does: with four teams on a
  /// phone it gets a little smaller instead.
  Widget _value(String value, TextStyle style) => value.contains(' ')
      ? m.Text(value, textAlign: TextAlign.center, style: style)
      : FittedBox(
          fit: BoxFit.scaleDown,
          child: m.Text(value, maxLines: 1, softWrap: false, style: style),
        );

  Widget _page(BuildContext context, double width) {
    if (widget.teams.isEmpty) {
      return ListView(children: [
        const SizedBox(height: 40),
        EmptyState(
          icon: Icons.compare_arrows_rounded,
          title: 'Compare teams',
          message: 'Choose up to 4 teams to see their numbers side by side.',
          action: FilledButton(
            onPressed: _add,
            child: const Text('Choose a team'),
          ),
        ),
      ]);
    }
    final teams = EventTeams(widget.competition);
    final muted = Elysium.mutedOf(context);
    final side = max(12.0, (width - 900) / 2);
    final label = width < 500 ? 96.0 : 200.0;
    final line = BoxDecoration(
      border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
    );

    Widget row(Widget first, List<Widget> cells) => Container(
          decoration: line,
          constraints: const BoxConstraints(minHeight: 46),
          child: Row(children: [
            SizedBox(width: label, child: first),
            for (final cell in cells)
              Expanded(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                  child: Center(child: cell),
                ),
              ),
          ]),
        );

    final notes = [
      for (final robot in widget.teams)
        if (PickListService.instance.of(robot)?.notes.trim() case final note?
            when note.isNotEmpty)
          (robot, note),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(side, 12, side, 24),
      children: [
        row(
          widget.teams.length >= maxCompared
              ? const SizedBox.shrink()
              : Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: IconButton.outlined(
                    tooltip: LocaleService.instance.text('Add a team'),
                    onPressed: _add,
                    icon: const Icon(Icons.add_rounded),
                  ),
                ),
          [
            for (final robot in widget.teams)
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TeamLogo(team: teams.of(robot), size: 28),
                  const SizedBox(height: 4),
                  m.Text('$robot',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700)),
                  m.Text(
                    teams.of(robot).name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  IconButton(
                    tooltip: LocaleService.instance.text('Remove'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => widget.onChanged([
                      for (final r in widget.teams)
                        if (r != robot) r,
                    ]),
                    icon: Icon(Icons.close_rounded, size: 18, color: muted),
                  ),
                ],
              ),
          ],
        ),
        for (final l in _lines())
          row(
            m.Text(l.label, style: TextStyle(fontSize: 13.5, color: muted)),
            [
              for (final (i, value) in l.values.indexed)
                _value(
                  value,
                  TextStyle(
                    fontSize: 15,
                    fontWeight: l.best.contains(i) ? FontWeight.w800 : null,
                    color: l.best.isEmpty || l.best.contains(i) ? null : muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        if (numbersFrom() case final from?) ...[
          const SizedBox(height: 10),
          Text(from, style: TextStyle(fontSize: 13.5, color: muted)),
        ],
        for (final (robot, note) in notes) ...[
          const SizedBox(height: 14),
          m.Text('$robot', style: const TextStyle(fontWeight: FontWeight.w700)),
          m.Text(note),
        ],
      ],
    );
  }
}

/// Choose a team by its number or name; the pick list's order first.
class _TeamSearch extends StatefulWidget {
  final CompetitionInfo competition;
  final Set<int> without;
  const _TeamSearch({required this.competition, required this.without});

  @override
  State<_TeamSearch> createState() => _TeamSearchState();
}

class _TeamSearchState extends State<_TeamSearch> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final teams = EventTeams(widget.competition);
    final order = [for (final r in PickListService.instance.rows) r.robot];
    final numbers = teams.byNumber.keys.toList()
      ..sort((a, b) {
        final x = order.indexOf(a), y = order.indexOf(b);
        if (x < 0 && y < 0) return a.compareTo(b);
        if (x < 0 || y < 0) return x < 0 ? 1 : -1;
        return x.compareTo(y);
      });
    final query = _search.trim().toLowerCase();
    final shown = [
      for (final n in numbers)
        if (!widget.without.contains(n) &&
            (query.isEmpty ||
                '$n'.startsWith(query) ||
                teams.of(n).name.toLowerCase().contains(query)))
          teams.of(n),
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              decoration: InputDecoration(
                hintText:
                    LocaleService.instance.text('Search by number or name'),
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) => ListTile(
                leading: TeamLogo(team: shown[i], size: 28),
                title:
                    m.Text('\u2066${shown[i].number}\u2069 — ${shown[i].name}'),
                onTap: () => Navigator.of(context).pop(shown[i].number),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
