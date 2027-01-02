import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/team_model.dart';
import '../services/english_only.dart';
import '../services/auth_service.dart';
import '../services/compare_score.dart';
import '../services/event_averages.dart';
import '../services/event_now.dart';
import '../services/form_library.dart';
import '../services/locale_service.dart';
import '../services/pick_list_service.dart';
import '../theme/elysium_theme.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'pick_list_view.dart';
import 'team_numbers_view.dart';
import 'team_picker.dart';

/// The most teams next to each other: more do not fit on a phone.
const int maxCompared = 4;

/// Up to four teams side by side (V2.3). Whoever compares chooses what counts
/// and how much (V3.2): only that is in the table and in the score. The app
/// chooses nothing.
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
typedef _Line = ({
  String label,
  String under,
  List<String> values,
  Set<int> best,
});

String _t(String key, [Map<String, Object> values = const {}]) {
  var text = LocaleService.instance.text(key);
  values.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}

class _CompareViewState extends State<CompareView> {
  /// The ids of what this person compares, the most important first (null:
  /// still reading them).
  List<String>? _chosen;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(CompareView old) {
    super.didUpdateWidget(old);
    if (old.competition.id != widget.competition.id) _open();
  }

  void _open() {
    unawaited(EventNumbers.instance.open(widget.competition));
    unawaited(PickListService.instance.open(widget.competition.id));
    unawaited(_load());
  }

  /// Everybody has a choice of their own, for each game.
  String get _key {
    final form = FormLibrary.instance.dataForm(widget.competition.id);
    final id = AuthService.instance.currentUser?.id ?? '';
    return 'compare_v1_${form.program}_${form.season}_$id';
  }

  Future<void> _load() async {
    final key = _key;
    final saved = (await SharedPreferences.getInstance()).getStringList(key);
    if (mounted && key == _key) setState(() => _chosen = saved ?? const []);
  }

  Future<void> _choose(List<String> ids) async {
    final key = _key;
    setState(() => _chosen = ids);
    await (await SharedPreferences.getInstance()).setStringList(key, ids);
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

  void _openCriteria() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => _CriteriaSheet(
          all: metricsOf(widget.competition.id),
          chosen: _chosen ?? const [],
          onChanged: _choose,
        ),
      );

  /// What was ticked, in its order. A question the form does not have now
  /// is not shown.
  List<TeamMetric> get _criteria {
    final all = metricsOf(widget.competition.id);
    return [
      for (final id in _chosen ?? const <String>[])
        for (final m in all)
          if (m.id == id) m,
    ];
  }

  List<_Line> _lines(
      List<TeamMetric> criteria, Map<int, CompareResult> results) {
    final event = EventNumbers.instance.standings;
    final numbers = [
      for (final robot in widget.teams) EventNumbers.instance.of(robot),
    ];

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

    final scores = [for (final robot in widget.teams) results[robot]?.score];
    return [
      (
        label: _t('Place'),
        under: '',
        values: [
          for (final robot in widget.teams)
            switch (results[robot]?.place) {
              null => '-',
              final place => _t(const ['1st', '2nd', '3rd', '4th'][place - 1]),
            },
        ],
        best: {
          for (final (i, robot) in widget.teams.indexed)
            if (results[robot]?.place == 1) i,
        },
      ),
      (
        label: _t('Score'),
        under: '',
        values: [
          for (final s in scores) s == null ? '-' : shortNumber(s),
        ],
        best: best(scores),
      ),
      for (final metric in criteria)
        (
          label: _t(metric.label),
          under: switch (eventAverage(event, metric)) {
            null => '',
            final average => '${_t('Average')} ${metric.format(average)}',
          },
          values: [
            for (final n in numbers)
              metric.format(n == null ? null : metric.valueOf(n)),
          ],
          best: best(
              [for (final n in numbers) n == null ? null : metric.valueOf(n)]),
        ),
    ];
  }

  /// What to know about a team before trusting its place.
  List<String> _warnings(
          List<TeamMetric> criteria, Map<int, CompareResult> results) =>
      [
        for (final robot in widget.teams)
          if (results[robot] case final r?) ...[
            if (r.score == null)
              '$robot: ${_t('No data for what you chose')}'
            else if (r.missing.isNotEmpty)
              '$robot: ${_t('No data for {what}, so it is not in the score.', {
                    'what': [for (final m in r.missing) _t(m.label)].join(', '),
                  })}',
            if (r.team.matchesScouted == 1)
              '$robot: ${_t('Only 1 match scouted')}',
          ] else
            '$robot: ${_t('Not scouted yet')}',
      ];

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
    if (_chosen == null) return const SizedBox.shrink();
    final teams = EventTeams(widget.competition);
    final muted = Elysium.mutedOf(context);
    final criteria = _criteria;
    final results = {
      for (final r in compareTeams(
        teams: [
          for (final robot in widget.teams)
            if (EventNumbers.instance.of(robot) case final n?) n,
        ],
        event: EventNumbers.instance.standings,
        criteria: criteria,
      ))
        r.team.teamNum: r,
    };
    final side = max(12.0, (width - 900) / 2);
    final label = width < 500 ? 110.0 : 200.0;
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
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: criteria.isEmpty
              ? FilledButton(
                  onPressed: _openCriteria,
                  child: const Text('Choose what to compare'),
                )
              : OutlinedButton(
                  onPressed: _openCriteria,
                  child:
                      m.Text('${_t('What to compare')} (${criteria.length})'),
                ),
        ),
        const SizedBox(height: 4),
        for (final l
            in criteria.isEmpty ? const <_Line>[] : _lines(criteria, results))
          row(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                m.Text(l.label, style: const TextStyle(fontSize: 13.5)),
                if (l.under.isNotEmpty)
                  m.Text(l.under, style: TextStyle(fontSize: 12, color: muted)),
              ],
            ),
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
        if (criteria.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final warning in _warnings(criteria, results))
            m.Text(warning,
                style: TextStyle(fontSize: 13.5, color: warningOf(context))),
          m.Text(
            [
              _t('100 is the best team at the event in everything you chose. '
                  'What is first counts the most.'),
              _t('The average is of all the teams.'),
            ].join(' '),
            style: TextStyle(fontSize: 13.5, color: muted),
          ),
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

/// Everything the form has a number for. What is ticked stands on top and is
/// dragged by importance.
class _CriteriaSheet extends StatefulWidget {
  final List<TeamMetric> all;
  final List<String> chosen;
  final ValueChanged<List<String>> onChanged;
  const _CriteriaSheet({
    required this.all,
    required this.chosen,
    required this.onChanged,
  });

  @override
  State<_CriteriaSheet> createState() => _CriteriaSheetState();
}

class _CriteriaSheetState extends State<_CriteriaSheet> {
  late List<TeamMetric> _on = [
    for (final id in widget.chosen)
      for (final m in widget.all)
        if (m.id == id) m,
  ];

  void _change(List<TeamMetric> on) {
    setState(() => _on = on);
    widget.onChanged([for (final m in on) m.id]);
  }

  Widget _tile(TeamMetric metric, {int? at}) => CheckboxListTile(
        key: ValueKey(metric.id),
        controlAffinity: ListTileControlAffinity.leading,
        value: at != null,
        onChanged: (_) => _change([
          for (final m in _on)
            if (m != metric) m,
          if (at == null) metric,
        ]),
        title: m.Text('${at == null ? '' : '${at + 1}. '}${_t(metric.label)}'),
        secondary: at == null
            ? null
            : ReorderableDragStartListener(
                index: at,
                child: Semantics(
                  label: _t('Drag to change the order'),
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Icon(Icons.drag_handle_rounded),
                  ),
                ),
              ),
      );

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
            child: Row(children: [
              const Expanded(
                child: SectionTitle(
                  'Choose what to compare',
                  subtitle: 'Drag what you ticked: the first one counts the '
                      'most.',
                ),
              ),
              TextButton(
                onPressed: _on.isEmpty ? null : () => _change(const []),
                child: const Text('Reset'),
              ),
            ]),
          ),
          Expanded(
            child: CustomScrollView(slivers: [
              SliverReorderableList(
                itemCount: _on.length,
                onReorderItem: (from, to) {
                  final next = [..._on];
                  next.insert(to, next.removeAt(from));
                  _change(next);
                },
                itemBuilder: (context, i) => Material(
                  key: ValueKey('on-${_on[i].id}'),
                  color: Theme.of(context).colorScheme.surface,
                  child: _tile(_on[i], at: i),
                ),
              ),
              if (_on.isNotEmpty)
                const SliverToBoxAdapter(child: Divider(height: 1)),
              SliverList.list(children: [
                for (final metric in widget.all)
                  if (!_on.contains(metric)) _tile(metric),
              ]),
            ]),
          ),
        ]),
      );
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
              inputFormatters: const [EnglishOnly()],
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
