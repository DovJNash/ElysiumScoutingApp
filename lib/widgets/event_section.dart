import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/ftc_team_numbers.dart';
import '../models/playoffs.dart';
import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/ftc_data_service.dart';
import '../services/locale_service.dart';
import '../services/schedule_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'alliance_text.dart';
import 'assignments_overview.dart';
import 'event_bar.dart';
import 'form_blocks.dart' show TextTabs;
import 'ftc_team_numbers_section.dart';
import 'localized_text.dart';
import 'match_list.dart';
import 'match_schedule_page.dart';
import 'playoff_bracket.dart';
import 'sort_table.dart';
import 'team_event_forms.dart';
import 'team_numbers_view.dart' show shortNumber;
import 'team_picker.dart';

/// What the app knows about an event besides the scouting (V2.2.5).
class EventInfo {
  /// The event's key ('' in tests that need no forms).
  final String id;
  final List<TeamInfo> teams;
  final List<TbaMatch> matches;
  final TbaRankings? rankings;
  final Playoffs playoffs;

  /// FTC only: OPR and the other official numbers of each team.
  final List<FtcTeamNumbers> numbers;

  /// Where and when ('' when not known).
  final String city;
  final String startDate;
  final String endDate;

  /// Something could not be loaded and is not saved on this device either.
  final bool failed;

  const EventInfo({
    this.id = '',
    required this.teams,
    required this.matches,
    required this.rankings,
    required this.playoffs,
    this.numbers = const [],
    this.city = '',
    this.startDate = '',
    this.endDate = '',
    this.failed = false,
  });

  /// [saved]: only what is on this device, without the internet.
  static Future<EventInfo> load(
    CompetitionInfo competition, {
    bool saved = false,
  }) async {
    final id = competition.id;
    final tba = TbaService.instance;
    final custom = CompetitionRepository.isCustom(id);
    final ftc = FtcDataService.isFtcEventKey(id);
    var failed = false;
    Future<T> attempt<T>(Future<T> Function() load, T otherwise) async {
      try {
        return await load();
      } catch (_) {
        failed = true;
        return otherwise;
      }
    }

    final schedule = ScheduleService.instance;
    final (matches, teams, rankings) = await (
      attempt<List<TbaMatch>>(
        () => saved ? schedule.cachedMatchesFor(id) : schedule.matchesFor(id),
        const [],
      ),
      attempt<List<TbaTeam>>(
        () async => custom
            ? const []
            : saved
                ? await tba.cachedTeams(id)
                : await tba.teamsAtEvent(id),
        const [],
      ),
      attempt<TbaRankings?>(
        () async => custom
            ? null
            : saved
                ? await tba.cachedRankings(id)
                : await tba.rankingsAtEvent(id),
        null,
      ),
    ).wait;
    // After the matches: FTC's alliances are worked out from them.
    final alliances = custom
        ? const <PlayoffAlliance>[]
        : await attempt<List<PlayoffAlliance>>(
            () => saved ? tba.cachedAlliances(id) : tba.alliancesAtEvent(id),
            const [],
          );
    // Saved together with the rankings, so this asks the server nothing.
    final numbers = ftc
        ? await attempt<List<FtcTeamNumbers>>(
            () => FtcDataService.instance.cachedNumbers(id),
            const [],
          )
        : const <FtcTeamNumbers>[];
    final listed = teams.isEmpty
        ? competition.teams
        : [
            for (final t in teams)
              TeamInfo(number: t.number, name: t.name, logoUrl: t.logoUrl),
          ];
    final year = ftc
        ? (FtcDataService.parseEventKey(id)?.season ?? 0) + 1
        : int.tryParse(id.length < 4 ? id : id.substring(0, 4)) ?? 0;
    final event = custom || year == 0
        ? null
        : (await attempt<List<TbaEvent>>(
            () => tba.cachedIsraeliEvents(year: year),
            const [],
          ))
            .where((e) => e.key == id)
            .firstOrNull;
    return EventInfo(
      id: id,
      teams: [...listed]..sort((a, b) => a.number.compareTo(b.number)),
      matches: matches,
      rankings: (rankings?.rows.isEmpty ?? true) ? null : rankings,
      playoffs: Playoffs.of(
        matches,
        ftc: ftc,
        teamCount: listed.length,
        official: alliances,
      ),
      numbers: numbers,
      city: event?.city ?? '',
      startDate: event?.startDate ?? '',
      endDate: event?.endDate ?? '',
      failed: failed,
    );
  }

  TbaRankingRow? rankOf(int team) =>
      rankings?.rows.where((r) => r.teamNumber == team).firstOrNull;

  FtcTeamNumbers? numbersOf(int team) =>
      numbers.where((n) => n.team == team).firstOrNull;

  /// What the rankings can be sorted by; the first is the official rank.
  List<RankingSort> get sorts {
    final table = rankings;
    if (table == null) return const [];
    RankingSort column(
      String label,
      List<String> Function(TbaRankingRow) values,
      int i,
    ) {
      String? text(TbaRankingRow row) {
        final list = values(row);
        return i < list.length && list[i].isNotEmpty ? list[i] : null;
      }

      return RankingSort(
        label,
        value: (row) => double.tryParse(text(row) ?? ''),
        shown: (row) => text(row) ?? '-',
      );
    }

    return [
      RankingSort(
        'Official rank',
        value: (row) => -row.rank.toDouble(),
        shown: (row) => row.sortValues.firstOrNull ?? '',
        column: table.sortColumns.firstOrNull,
      ),
      if (numbers.isNotEmpty)
        for (final m in FtcMetric.values)
          RankingSort(
            m.label,
            meaning: m.meaning,
            value: (row) => switch (numbersOf(row.teamNumber)) {
              null => null,
              final n => m.of(n),
            },
            shown: (row) => switch (numbersOf(row.teamNumber)) {
              null => '-',
              final n => m.of(n) == null ? '-' : shortNumber(m.of(n)!),
            },
          )
      else ...[
        for (var i = 1; i < table.sortColumns.length; i++)
          if (!table.sortColumns[i].startsWith('TB'))
            column(table.sortColumns[i], (row) => row.sortValues, i),
        for (var i = 0; i < table.extraColumns.length; i++)
          column(table.extraColumns[i], (row) => row.extraValues, i),
      ],
    ];
  }

  /// '' when the team has no name of its own ("Team 12016").
  String nameOf(int team) =>
      teams.where((t) => t.number == team).firstOrNull?.ownName ?? '';

  /// "06/12 – 08/12/2026", or one date.
  String get dates {
    String part(String date, {bool year = true}) {
      final p = date.split('-');
      if (p.length != 3) return '';
      return year ? '${p[2]}/${p[1]}/${p[0]}' : '${p[2]}/${p[1]}';
    }

    if (startDate.isEmpty) return '';
    return endDate.isEmpty || endDate == startDate
        ? part(startDate)
        : '${part(startDate, year: false)} – ${part(endDate)}';
  }
}

/// One way to sort the rankings.
class RankingSort {
  final String label;

  /// What the number says, for those who do not know it.
  final String? meaning;

  /// The heading of the numbers, when it is not [label].
  final String? column;
  final double? Function(TbaRankingRow row) value;
  final String Function(TbaRankingRow row) shown;

  const RankingSort(
    this.label, {
    required this.value,
    required this.shown,
    this.meaning,
    this.column,
  });

  /// From the best to the worst; teams without the number last.
  List<TbaRankingRow> sorted(List<TbaRankingRow> rows) =>
      [...rows]..sort((a, b) {
          final x = value(a), y = value(b);
          if (x == null || y == null) {
            if (x != y) return x == null ? 1 : -1;
          } else if (x != y) {
            return y.compareTo(x);
          }
          return a.rank.compareTo(b.rank);
        });
}

/// The Event section (V2.2.5, before: the schedule): the event's matches,
/// teams, rankings, alliances and bracket, and the team's assignments. The
/// same for FRC and FTC.
class EventSection extends StatefulWidget {
  final CompetitionInfo competition;
  const EventSection({super.key, required this.competition});

  @override
  State<EventSection> createState() => _EventSectionState();
}

class _EventSectionState extends State<EventSection> {
  int _view = 0;
  EventInfo? _info;
  bool _loading = true;
  int _token = 0;

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_refresh);
    ScheduleService.instance.changed.addListener(_refresh);
    _load();
  }

  @override
  void didUpdateWidget(covariant EventSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.competition != oldWidget.competition) {
      // Only its teams changed: keep showing what is there.
      if (widget.competition.id != oldWidget.competition.id) _info = null;
      _load();
    }
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_refresh);
    ScheduleService.instance.changed.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => _load();

  /// First what is saved on the device, then the news from the internet.
  Future<void> _load() async {
    final token = ++_token;
    bool current() => mounted && token == _token;
    setState(() => _loading = true);
    if (_info == null) {
      final saved = await EventInfo.load(widget.competition, saved: true);
      if (!current()) return;
      setState(() => _info = saved);
    }
    final fresh = await EventInfo.load(widget.competition);
    if (!current()) return;
    setState(() {
      _info = fresh;
      _loading = false;
    });
  }

  void _pick(int view) {
    setState(() => _view = view);
    // Results change during the event: read them again on every visit.
    if (view >= 1 && view <= 3 && !_loading) _load();
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          TextTabs<int>(
            scrolls: true,
            tabs: const [
              (0, 'Matches'),
              (1, 'Teams'),
              (2, 'Rankings'),
              (3, 'Playoffs'),
              (4, 'Assignments'),
            ],
            selected: _view,
            onSelected: _pick,
          ),
          Expanded(
            child: switch (_view) {
              0 => MatchSchedulePage(competition: widget.competition),
              4 => AssignmentsOverview(
                  key: ValueKey(widget.competition.id),
                  competition: widget.competition,
                ),
              _ => _official(context),
            },
          ),
        ],
      );

  Widget _official(BuildContext context) {
    final info = _info;
    if (info == null) return const Center(child: CircularProgressIndicator());
    final empty = switch (_view) {
      1 => info.teams.isEmpty,
      2 => info.rankings == null,
      _ => info.playoffs.isEmpty,
    };
    if (empty && _loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: empty
          ? ListView(
              children: [
                const SizedBox(height: 40),
                info.failed
                    ? const EmptyState(
                        icon: Icons.cloud_off_rounded,
                        title: 'Could not load the event',
                        message: 'Check the internet connection and pull down '
                            'to try again.',
                      )
                    : switch (_view) {
                        1 => const EmptyState(
                            icon: Icons.groups_outlined,
                            title: 'The teams are not out yet',
                          ),
                        2 => const EmptyState(
                            icon: Icons.leaderboard_outlined,
                            title: 'No rankings yet',
                            message: 'They show here after the first '
                                'qualification matches.',
                          ),
                        _ => const Directionality(
                            textDirection: TextDirection.ltr,
                            child: EmptyState(
                              icon: Icons.emoji_events_outlined,
                              title: 'No playoffs yet',
                              message: 'The alliances and the bracket show '
                                  'here once the playoffs are set.',
                            ),
                          ),
                      },
              ],
            )
          : switch (_view) {
              1 => EventTeamsView(info: info),
              2 => EventRankingsView(info: info),
              _ => EventPlayoffsView(info: info),
            },
    );
  }
}

void _openTeam(BuildContext context, EventInfo info, int team) =>
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EventTeamPage(info: info, team: team)),
    );

/// "Captain", "Choice 1", "Choice 2"; null when not known.
String? _place(PlayoffAlliance? alliance, int team) {
  final t = LocaleService.instance.text;
  return switch (alliance?.places[team]) {
    null => null,
    0 => t('Captain'),
    final n => '${t('Choice')} $n',
  };
}

bool _isOwn(int team) =>
    AuthService.instance.currentUser?.teamNumber == team && team > 0;

/// A team in a list: logo, "1937 — Elysium", and what follows it.
class _TeamRow extends StatelessWidget {
  final EventInfo info;
  final int team;
  final Widget? leading;
  final String? subtitle;
  final String? value;

  const _TeamRow({
    required this.info,
    required this.team,
    this.leading,
    this.subtitle,
    this.value,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final found = info.teams.where((t) => t.number == team).firstOrNull ??
        TeamInfo(number: team, name: '', logoUrl: '');
    final name = info.nameOf(team);
    return InkWell(
      onTap: () => _openTeam(context, info, team),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            if (leading != null) SizedBox(width: 30, child: leading),
            TeamLogo(team: found, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  material.Text(
                    name.isEmpty ? '$team' : '$team — $name',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: _isOwn(team) ? scheme.primary : null,
                    ),
                  ),
                  if (subtitle != null)
                    material.Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: 13,
                        color: Elysium.mutedOf(context),
                      ),
                    ),
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 8),
              material.Text(
                value!,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The competing teams, and where and when the event is.
class EventTeamsView extends StatelessWidget {
  final EventInfo info;
  const EventTeamsView({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    final about = [
      '${info.teams.length} ${t('teams')}',
      if (info.city.isNotEmpty) info.city,
      if (info.dates.isNotEmpty) '\u2066${info.dates}\u2069',
    ].inLine();
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: info.teams.length + 1,
      separatorBuilder: (_, i) =>
          i == 0 ? const SizedBox.shrink() : const Divider(height: 1),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: material.Text(
              about,
              style: TextStyle(color: Elysium.mutedOf(context)),
            ),
          );
        }
        final team = info.teams[i - 1].number;
        final rank = info.rankOf(team);
        final alliance = info.playoffs.allianceWith(team);
        final parts = [
          if (rank != null) '${t('Rank')} ${rank.rank}',
          if (alliance != null && alliance.number > 0)
            '${t('Alliance')} ${alliance.number}',
          if (_place(alliance, team) case final place?) place,
        ];
        return _TeamRow(
          info: info,
          team: team,
          subtitle: parts.isEmpty ? null : parts.inLine(),
        );
      },
    );
  }
}

/// The official qualification ranking, also sorted by the other official
/// numbers.
class EventRankingsView extends StatefulWidget {
  final EventInfo info;
  const EventRankingsView({super.key, required this.info});

  @override
  State<EventRankingsView> createState() => _EventRankingsViewState();
}

class _EventRankingsViewState extends State<EventRankingsView> {
  String? _picked;

  /// The table of a laptop (V2.3): the column it is sorted by.
  int _column = _rankColumn;
  bool _highFirst = false;
  static const _rankColumn = 1;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => box.maxWidth >= tableWidth
            ? _table(context, box.maxWidth)
            : _list(context),
      );

  Widget _table(BuildContext context, double width) {
    final info = widget.info;
    Widget centered(String text) => material.Text(
          text,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        );
    final columns = <SortColumn<TbaRankingRow>>[
      SortColumn(
        label: 'Team',
        width: 270,
        value: (row) => row.teamNumber,
        cell: (row) {
          final team = row.teamNumber, name = info.nameOf(team);
          return Row(children: [
            TeamLogo(
              team: info.teams.where((t) => t.number == team).firstOrNull ??
                  TeamInfo(number: team, name: '', logoUrl: ''),
              size: 28,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: material.Text(
                name.isEmpty ? '$team' : '$team — $name',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: _isOwn(team)
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
              ),
            ),
          ]);
        },
      ),
      SortColumn(
        label: 'Rank',
        width: 76,
        value: (row) => row.rank,
        cell: (row) => centered('${row.rank}'),
      ),
      for (final (i, sort) in info.sorts.indexed)
        SortColumn(
          label: sort.column ?? sort.label,
          meaning: sort.meaning ?? '',
          width: 112,
          value:
              i == 0 ? (row) => double.tryParse(sort.shown(row)) : sort.value,
          cell: (row) => centered(sort.shown(row)),
        ),
      SortColumn(
        label: 'Record (W-L-T)',
        width: 112,
        value: (row) => row.wins,
        cell: (row) => centered(row.record),
      ),
      SortColumn(
        label: 'Matches',
        width: 92,
        value: (row) => row.played,
        cell: (row) => centered('${row.played}'),
      ),
    ];
    final by = _column < columns.length ? _column : _rankColumn;
    final margin = width > 1148 ? (width - 1100) / 2 : 24.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(margin, 8, margin, 16),
      children: [
        SortTable<TbaRankingRow>(
          columns: columns,
          rows: sortRows(
            sortRows(info.rankings!.rows, (row) => row.rank, highFirst: false),
            columns[by].value,
            highFirst: _highFirst,
          ),
          sortedBy: by,
          highFirst: _highFirst,
          onSort: (i) => setState(() {
            // The best first; the rank and the team number count up.
            _highFirst = i == _column ? !_highFirst : i > _rankColumn;
            _column = i;
          }),
          onTap: (row) => _openTeam(context, info, row.teamNumber),
        ),
      ],
    );
  }

  Widget _list(BuildContext context) {
    final t = LocaleService.instance.text;
    final info = widget.info;
    final muted = Elysium.mutedOf(context);
    final sorts = info.sorts;
    final sort =
        sorts.where((s) => s.label == _picked).firstOrNull ?? sorts.first;
    final official = sort == sorts.first;
    final rows = sort.sorted(info.rankings!.rows);
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: rows.length + 1,
      separatorBuilder: (_, i) =>
          i == 0 ? const SizedBox.shrink() : const Divider(height: 1),
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sorts.length > 1)
                  Row(
                    children: [
                      Text('Sort by', style: TextStyle(color: muted)),
                      const SizedBox(width: 10),
                      Flexible(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 240),
                          child: DropdownButton<String>(
                            isExpanded: true,
                            value: sort.label,
                            onChanged: (v) => setState(() => _picked = v),
                            items: [
                              for (final s in sorts)
                                DropdownMenuItem(
                                  value: s.label,
                                  child: Text(s.label),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                if (sort.meaning != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(sort.meaning!, style: TextStyle(color: muted)),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Record (W-L-T)',
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                    ),
                    Text(
                      sort.column ?? sort.label,
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  ],
                ),
              ],
            ),
          );
        }
        final row = rows[i - 1];
        return _TeamRow(
          info: info,
          team: row.teamNumber,
          leading: material.Text(
            official ? '${row.rank}' : '$i',
            style: TextStyle(color: muted),
          ),
          subtitle: [
            if (!official) '${t('Rank')} ${row.rank}',
            '\u2066${row.record}\u2069',
            '${row.played} ${t('matches')}',
          ].inLine(),
          value: sort.shown(row),
        );
      },
    );
  }
}

/// The alliances and the bracket. In English in the Hebrew app too (V3.2).
class EventPlayoffsView extends StatelessWidget {
  final EventInfo info;
  const EventPlayoffsView({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    final playoffs = info.playoffs;
    final muted = Elysium.mutedOf(context);
    final captains = playoffs.alliances.isNotEmpty &&
        playoffs.alliances.every((a) => a.captainKnown);
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
          child: material.Text(
            text,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
        );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (playoffs.alliances.isNotEmpty) ...[
            heading('Alliances'),
            if (captains)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: material.Text(
                  'The first team is the captain.',
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ),
            for (final (i, alliance) in playoffs.alliances.indexed) ...[
              if (i > 0) const Divider(height: 1),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 30,
                      child: material.Text(
                        alliance.number > 0 ? '${alliance.number}' : '',
                        style: TextStyle(color: muted),
                      ),
                    ),
                    Expanded(
                      child: Wrap(
                        children: [
                          for (final (n, team) in alliance.teams.indexed)
                            InkWell(
                              onTap: () => _openTeam(context, info, team),
                              child: Padding(
                                padding: const EdgeInsetsDirectional.fromSTEB(
                                    0, 9, 20, 9),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    material.Text(
                                      '$team',
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: captains && n == 0
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: _isOwn(team)
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
                                            : null,
                                      ),
                                    ),
                                    if (info.nameOf(team) case final name
                                        when name.isNotEmpty)
                                      ConstrainedBox(
                                        constraints:
                                            const BoxConstraints(maxWidth: 110),
                                        child: TeamNameText(name),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
          if (playoffs.shape != null) ...[
            heading('Bracket'),
            PlayoffBracket(playoffs: playoffs),
          ] else if (playoffs.matches.isNotEmpty) ...[
            heading('Playoff matches'),
            for (final (i, match) in playoffs.matches.indexed) ...[
              if (i > 0) const Divider(height: 1),
              EventMatchRow(match: match),
            ],
          ],
        ],
      ),
    );
  }
}

/// A match in a list: its name, time, alliances and result.
class EventMatchRow extends StatelessWidget {
  final TbaMatch match;
  final int? highlight;

  /// Names a playoff match like the bracket does.
  final Playoffs? playoffs;
  const EventMatchRow({
    super.key,
    required this.match,
    this.highlight,
    this.playoffs,
  });

  String get _title {
    final name = playoffs?.nameOf(match);
    return name == null
        ? match.title
        : '${LocaleService.instance.text(name.$1)} ${name.$2}';
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (match.shownTime != null)
                  material.Text(
                    matchClock(match.shownTime!),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: Elysium.mutedOf(context)),
                  ),
                if (match.redScore != null) ...[
                  const SizedBox(width: 12),
                  MatchScore(red: match.redScore!, blue: match.blueScore ?? 0),
                ],
              ],
            ),
            const SizedBox(height: 3),
            AllianceText(
              red: match.redTeams,
              blue: match.blueTeams,
              surrogates: match.surrogateTeams,
              highlight: highlight,
            ),
          ],
        ),
      );
}

/// One team at the event: its official ranking and its matches.
class EventTeamPage extends StatelessWidget {
  final EventInfo info;
  final int team;
  const EventTeamPage({super.key, required this.info, required this.team});

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    final name = info.nameOf(team);
    final rank = info.rankOf(team);
    final alliance = info.playoffs.allianceWith(team);
    final matches = [
      for (final m in info.matches)
        if (m.allTeams.contains(team)) m,
    ];
    Widget line(String label, String value) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Row(
                children: [
                  Expanded(child: Text(label)),
                  material.Text(
                    value,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
          ],
        );
    return Scaffold(
      appBar: TopBar(
        title: material.Text(
          name.isEmpty ? '$team' : '$team — $name',
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(top: 6, bottom: 24),
          children: [
            if (rank != null) ...[
              line('Official rank', '${rank.rank}'),
              line('Record (W-L-T)', rank.record),
              for (final (i, column) in info.rankings!.sortColumns.indexed)
                if (i < rank.sortValues.length && rank.sortValues[i].isNotEmpty)
                  line(
                    // FTC's rankings call them TB1 and TB2.
                    column.startsWith('TB')
                        ? '${t('Tiebreaker')} ${column.substring(2)}'
                        : column,
                    rank.sortValues[i],
                  ),
              // FTC's one, OPR, is in its own section below.
              for (final (i, column) in info.rankings!.extraColumns.indexed)
                if (info.numbers.isEmpty &&
                    i < rank.extraValues.length &&
                    rank.extraValues[i].isNotEmpty)
                  line(column, rank.extraValues[i]),
            ],
            if (_place(alliance, team) case final place?)
              line('Place in the alliance', place),
            if (alliance != null)
              line(
                alliance.number > 0
                    ? '${t('Alliance')} ${alliance.number}'
                    : t('Alliance'),
                alliance.teams.join('  '),
              ),
            if (info.numbersOf(team) case final numbers?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                child: FtcTeamNumbersSection(numbers),
              ),
            if (TeamEventForms.shownFor(info.id))
              TeamEventForms(eventId: info.id, team: team),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
              child: Text(
                matches.isEmpty ? 'No matches in the schedule yet' : 'Matches',
                style: matches.isEmpty
                    ? TextStyle(color: Elysium.mutedOf(context))
                    : const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
            for (final (i, match) in matches.indexed) ...[
              if (i > 0) const Divider(height: 1),
              EventMatchRow(
                match: match,
                highlight: team,
                playoffs: info.playoffs,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
