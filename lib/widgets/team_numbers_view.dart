import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart' hide Text;
import '../models/match_title.dart';
import '../models/scouting_entry.dart';
import '../models/team_model.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/locale_service.dart';
import '../services/schedule_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'alliance_text.dart';
import 'entry_detail_dialog.dart';
import 'form_viewer.dart';
import 'localized_text.dart';
import 'team_picker.dart';

/// A number the teams can be sorted by.
enum TeamMetric {
  points(
    'Points',
    'Our estimate of the points the robot scores in a match: fuel scored and '
        'climbs. Not an official score.',
  ),
  autoFuel('Auto fuel', 'Average fuel scored in Autonomous, per match.'),
  teleopFuel(
    'Teleop fuel',
    'Average fuel scored in Teleop and Endgame, per match.',
  ),
  delivered(
    'Delivered',
    'Average fuel passed to the alliance\'s zone, per match.',
  ),
  climb('Climb', 'In how many of its matches the robot climbed in Endgame.'),
  defense(
    'Defense',
    'How well it defended, from 1 to 5. Only matches in which it played '
        'defense count.',
  ),
  handling(
    'Handling defense',
    'How well it coped with robots defending against it, from 1 to 5.',
  ),
  driver('Driver', 'How well it was driven, from 1 to 5, as the scouts saw.');

  final String label;
  final String meaning;
  const TeamMetric(this.label, this.meaning);

  /// null = the forms say nothing about it for this team.
  double? of(TeamStandingSummary t) {
    double? rated(double v) => v > 0 ? v : null;
    return switch (this) {
      points => t.compositeRating,
      autoFuel => t.avgAutoFuel,
      teleopFuel => t.avgTeleopFuel,
      delivered => t.avgDelivered,
      climb => t.climbRate,
      defense => rated(t.avgDefense),
      handling => rated(t.avgHandling),
      driver => rated(t.avgDriver),
    };
  }

  String format(double? v) => switch (this) {
        _ when v == null => '-',
        climb => '${(v * 100).round()}%',
        defense || handling || driver => '${shortNumber(v)}/5',
        _ => shortNumber(v),
      };
}

/// 199.0 -> "199", 126.333 -> "126.3".
String shortNumber(double v) {
  final text = v.toStringAsFixed(1);
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

/// The teams from the best to the worst in [metric], with their place. Teams
/// the forms say nothing about come last, without a place (null).
List<(int?, TeamStandingSummary)> rankTeams(
  List<TeamStandingSummary> standings,
  TeamMetric metric,
) {
  final known = standings.where((t) => metric.of(t) != null).toList()
    ..sort((a, b) {
      final byValue = metric.of(b)!.compareTo(metric.of(a)!);
      return byValue != 0 ? byValue : a.teamNum.compareTo(b.teamNum);
    });
  final unknown = standings.where((t) => metric.of(t) == null).toList()
    ..sort((a, b) => a.teamNum.compareTo(b.teamNum));
  return [
    for (final (i, t) in known.indexed) (i + 1, t),
    for (final t in unknown) (null, t),
  ];
}

/// The next match of [team] that was not played yet (null when none is left).
TbaMatch? nextMatchOf(int team, List<TbaMatch> matches, {DateTime? now}) {
  final soon = (now ?? DateTime.now()).subtract(const Duration(minutes: 15));
  return matches
      .where((m) =>
          m.allTeams.contains(team) &&
          m.redScore == null &&
          (m.shownTime == null || m.shownTime!.isAfter(soon)))
      .firstOrNull;
}

String _t(String key, [Map<String, Object> values = const {}]) {
  var text = LocaleService.instance.text(key);
  values.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}

String _matchCount(int n) =>
    n == 1 ? _t('Only 1 match scouted') : _t('{n} matches scouted', {'n': n});

/// Warning text that reads well in light and dark mode.
Color warningOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFF0A955)
        : Elysium.warning;

/// What the user chose on the teams list. Kept by the Data screen, so it
/// stays when switching between our forms and all forms.
class TeamListChoice {
  TeamMetric metric = TeamMetric.points;
  TbaMatch? match;
  String search = '';
}

/// Every scouted team, one number at a time, with a bar (V2.2.2). Replaces
/// the two charts, the ranking and the two tables, which showed the same
/// teams five times.
class TeamNumbersView extends StatefulWidget {
  final CompetitionInfo competition;
  final List<TeamStandingSummary> standings;
  final TeamListChoice choice;

  /// "31 teams, from 60 match forms by our scouts."
  final String source;

  const TeamNumbersView({
    super.key,
    required this.competition,
    required this.standings,
    required this.choice,
    required this.source,
  });

  @override
  State<TeamNumbersView> createState() => _TeamNumbersViewState();
}

class _TeamNumbersViewState extends State<TeamNumbersView> {
  List<TbaMatch> _matches = const [];
  late final _search = TextEditingController(text: widget.choice.search);

  /// For the open team page, so its numbers follow a corrected form.
  late final _standings = ValueNotifier(widget.standings);

  @override
  void initState() {
    super.initState();
    unawaited(_loadMatches());
  }

  @override
  void didUpdateWidget(TeamNumbersView old) {
    super.didUpdateWidget(old);
    // After this frame: the team page is another route, and cannot be
    // rebuilt in the middle of this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _standings.value = widget.standings;
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _standings.dispose();
    super.dispose();
  }

  /// The saved schedule right away (also offline), then the newest one.
  Future<void> _loadMatches() async {
    final schedule = ScheduleService.instance;
    for (final load in [schedule.cachedMatchesFor, schedule.matchesFor]) {
      try {
        final matches = [
          for (final m in await load(widget.competition.id))
            if (m.allTeams.isNotEmpty) m,
        ];
        if (!mounted) return;
        if (matches.isNotEmpty) setState(() => _matches = matches);
      } catch (_) {
        // No schedule: the list works the same, without the match button.
      }
    }
  }

  Future<void> _chooseMatch() async {
    final ours = AuthService.instance.currentUser?.teamNumber ?? 0;
    final picked = await showModalBottomSheet<(TbaMatch?,)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MatchSheet(
        matches: _matches,
        ourTeam: ours,
        next: nextMatchOf(ours, _matches),
      ),
    );
    if (picked != null && mounted) {
      setState(() => widget.choice.match = picked.$1);
    }
  }

  void _open(int? place, TeamStandingSummary team) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ValueListenableBuilder(
          valueListenable: _standings,
          builder: (_, standings, __) => TeamNumbersPage(
            standings.where((t) => t.teamNum == team.teamNum).firstOrNull ??
                team,
          ),
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final choice = widget.choice;
    final metric = choice.metric;
    final ranked = rankTeams(widget.standings, metric);
    final peak = ranked.fold<double>(0, (m, r) => max(m, metric.of(r.$2) ?? 0));
    final anyClimb =
        widget.standings.any((t) => t.climbRate > 0 || t.autoClimbRate > 0);

    Widget row((int?, TeamStandingSummary) r) => _TeamRow(
          place: r.$1,
          team: r.$2,
          metric: metric,
          peak: peak,
          onTap: () => _open(r.$1, r.$2),
        );

    final List<Widget> rows;
    final match = choice.match;
    if (match != null) {
      final byTeam = {for (final r in ranked) r.$2.teamNum: r};
      List<Widget> alliance(String title, Color color, List<int> teams) => [
            Padding(
              padding: const EdgeInsets.only(top: 16, bottom: 4),
              child: Text(title,
                  style: TextStyle(fontWeight: FontWeight.w700, color: color)),
            ),
            for (final team in teams)
              if (byTeam[team] case final r?)
                row(r)
              else
                _NotScoutedRow(_info(team)),
          ];
      final dark = Theme.of(context).brightness == Brightness.dark;
      rows = [
        ...alliance(
            'Red alliance',
            dark ? AllianceText.redColorDark : AllianceText.redColor,
            match.redTeams),
        ...alliance(
            'Blue alliance',
            dark ? AllianceText.blueColorDark : AllianceText.blueColor,
            match.blueTeams),
      ];
    } else {
      final query = choice.search.trim().toLowerCase();
      final found = ranked.where((r) =>
          query.isEmpty ||
          '${r.$2.teamNum}'.contains(query) ||
          r.$2.teamName.toLowerCase().contains(query));
      rows = [
        for (final r in found) row(r),
        if (found.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('No scouted team matches the search.', style: muted),
          ),
      ];
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Text(widget.source, style: muted),
        const SizedBox(height: 12),
        Row(
          children: [
            Text('Sort by', style: muted),
            const SizedBox(width: 10),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: DropdownButton<TeamMetric>(
                  isExpanded: true,
                  value: metric,
                  onChanged: (v) {
                    if (v != null) setState(() => choice.metric = v);
                  },
                  items: [
                    for (final m in TeamMetric.values)
                      // No robot climbs in some events: nothing to sort then.
                      if (m != TeamMetric.climb || anyClimb || metric == m)
                        DropdownMenuItem(value: m, child: Text(m.label)),
                  ],
                ),
              ),
            ),
            if (_matches.isNotEmpty || match != null) ...[
              const SizedBox(width: 10),
              Flexible(
                child: OutlinedButton(
                  onPressed: _chooseMatch,
                  child: Text(match?.title ?? 'By match',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Text(metric.meaning, style: muted),
        if (match == null) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _search,
            onChanged: (v) => setState(() => choice.search = v),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: _t('Team number or name'),
            ),
          ),
          const SizedBox(height: 4),
        ] else
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => setState(() => choice.match = null),
              child: const Text('Show all teams'),
            ),
          ),
        ...rows,
      ],
    );
  }

  TeamInfo _info(int team) =>
      widget.competition.teams.where((t) => t.number == team).firstOrNull ??
      TeamInfo.unlisted(team);
}

class _TeamRow extends StatelessWidget {
  final int? place;
  final TeamStandingSummary team;
  final TeamMetric metric;
  final double peak;
  final VoidCallback onTap;

  const _TeamRow({
    required this.place,
    required this.team,
    required this.metric,
    required this.peak,
    required this.onTap,
  });

  /// Why the number is 0 or missing, so it isn't read as a bad robot.
  String? get _why {
    final value = metric.of(team);
    if (value == null) {
      return switch (metric) {
        TeamMetric.defense => 'Did not play defense',
        TeamMetric.handling => 'Nobody defended against it',
        _ => 'Not rated in the forms',
      };
    }
    if (metric != TeamMetric.points || value > 0) return null;
    return team.defenseRate > 0
        ? 'Did not score, played defense'
        : 'Did not score in the forms';
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context), fontSize: 13);
    final value = metric.of(team);
    final why = _why;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 30,
              child: Text(place == null ? '-' : '$place',
                  style: muted.copyWith(
                      fontSize: 14,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            TeamLogo(
              team: TeamInfo(
                  number: team.teamNum,
                  name: team.teamName,
                  logoUrl: team.logoUrl),
              size: 28,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('${team.teamNum} — ${team.teamName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 10),
                      Text(metric.format(value),
                          style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()])),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ShareBar(share: peak <= 0 ? 0 : (value ?? 0) / peak),
                  const SizedBox(height: 4),
                  Wrap(spacing: 10, children: [
                    Text(
                      _matchCount(team.matchesScouted),
                      style: team.matchesScouted == 1
                          ? muted.copyWith(
                              color: warningOf(context),
                              fontWeight: FontWeight.w600)
                          : muted,
                    ),
                    if (why != null) Text(why, style: muted),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A team of the chosen match that nobody scouted yet.
class _NotScoutedRow extends StatelessWidget {
  final TeamInfo team;
  const _NotScoutedRow(this.team);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(children: [
          const SizedBox(width: 30),
          TeamLogo(team: team, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: Text('${team.number} — ${team.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          const SizedBox(width: 10),
          Text('Not scouted yet',
              style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13)),
        ]),
      );
}

/// A thin bar, [share] of the full width, from the side the text starts.
class ShareBar extends StatelessWidget {
  final double share;
  const ShareBar({super.key, required this.share});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: share.clamp(0.0, 1.0),
          minHeight: 6,
          color: Theme.of(context).colorScheme.primary,
          backgroundColor: Theme.of(context).brightness == Brightness.dark
              ? Elysium.darkRaisedNow
              : Elysium.surface2,
        ),
      );
}

/// Choose the match whose robots the list shows; our next match is first.
class _MatchSheet extends StatelessWidget {
  final List<TbaMatch> matches;
  final int ourTeam;
  final TbaMatch? next;

  const _MatchSheet({
    required this.matches,
    required this.ourTeam,
    required this.next,
  });

  @override
  Widget build(BuildContext context) {
    Widget tile(TbaMatch m, {String? label}) => ListTile(
          onTap: () => Navigator.of(context).pop((m,)),
          title: Text(label == null ? m.title : '${_t(label)}: ${_t(m.title)}'),
          subtitle: AllianceText(
            red: m.redTeams,
            blue: m.blueTeams,
            surrogates: m.surrogateTeams,
            highlight: ourTeam,
          ),
        );
    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          children: [
            if (next case final m?) ...[
              tile(m, label: 'Your next match'),
              const Divider(height: 1),
            ],
            for (final m in matches)
              if (m.key != next?.key) tile(m),
          ],
        ),
      ),
    );
  }
}

/// One team: its averages in words, then every scouted match.
class TeamNumbersPage extends StatelessWidget {
  final TeamStandingSummary team;
  const TeamNumbersPage(this.team, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = team;
    final n = t.matchesScouted;
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final peak = t.matches.fold<double>(0, (m, x) => max(m, x.points));
    final defended = t.matches.where((m) => m.playedDefense).length;
    final faced = t.matches.where((m) => m.facedDefense).length;
    final climbed = t.matches.where((m) => m.climbLevel.isNotEmpty).length;
    final autoClimbed = t.matches.where((m) => m.autoClimbed).length;
    final from = [
      for (final e in t.collectRates.entries)
        if (e.value > 0) _t(e.key),
    ];

    // "2 of 3 matches", with the rating when there is one.
    String times(int count, [double rating = 0]) => count == 0
        ? _t('No')
        : [
            _t('{count} of {n} matches', {'count': count, 'n': n}),
            if (rating > 0)
              _t('rating {rating}/5', {'rating': shortNumber(rating)}),
          ].join(' • ');

    Widget line(String label, String value) => Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(label)),
              const SizedBox(width: 16),
              Expanded(
                child: Text(value,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(title: Text('${t.teamNum} — ${t.teamName}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (n == 1)
            Text(
              'Only 1 match scouted, so these numbers can change a lot.',
              style: TextStyle(
                  color: warningOf(context), fontWeight: FontWeight.w600),
            )
          else
            Text(_t('Averages of {n} scouted matches.', {'n': n}),
                style: muted),
          const SizedBox(height: 8),
          line('Points per match (our estimate)',
              shortNumber(t.compositeRating)),
          line('Auto fuel', shortNumber(t.avgAutoFuel)),
          line('Teleop fuel', shortNumber(t.avgTeleopFuel)),
          line('Delivered', shortNumber(t.avgDelivered)),
          line('Auto climb', times(autoClimbed)),
          line(
            'Endgame climb',
            climbed == 0
                ? _t('No')
                : '${times(climbed)} • ${t.commonClimbLevel}',
          ),
          line('Played defense', times(defended, t.avgDefense)),
          line('Faced defense', times(faced, t.avgHandling)),
          line(
            'Driver',
            t.avgDriver > 0
                ? '${shortNumber(t.avgDriver)}/5'
                : _t('Not rated in the forms'),
          ),
          if (from.isNotEmpty) line('Collects from', from.join(', ')),
          const SizedBox(height: 24),
          const SectionTitle('Every scouted match',
              subtitle:
                  'Estimated points in each match. Tap a match to see its form.'),
          const SizedBox(height: 4),
          for (final m in t.matches) _matchRow(context, m, peak),
        ],
      ),
    );
  }

  /// The form of the match; with several scouts, first choose whose.
  static Future<void> _openMatch(
      BuildContext context, TeamMatchNumbers m) async {
    var form = m.entries.first;
    if (m.entries.length > 1) {
      final picked = await showModalBottomSheet<ScoutingEntry>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _FormSheet(m),
      );
      if (picked == null || !context.mounted) return;
      form = picked;
    }
    // Our own form is opened from this team's forms: the newest version, and
    // a Leader can correct it. Forms of other teams can only be read.
    final own = DataRepository.instance.scouting
        .where((e) => e.id == form.id)
        .firstOrNull;
    await openSubmittedForm(context, match: own ?? form, canEdit: own != null);
  }

  Widget _matchRow(BuildContext context, TeamMatchNumbers m, double peak) {
    final details = [
      '${_t('Autonomous')} ${shortNumber(m.autoFuel)}',
      '${_t('Teleop')} ${shortNumber(m.teleopFuel)}',
      if (m.delivered > 0) '${_t('Delivered')} ${shortNumber(m.delivered)}',
      if (m.autoClimbed) _t('Auto climb'),
      if (m.climbLevel.isNotEmpty) '${_t('Climb')} ${m.climbLevel}',
      if (m.playedDefense) _t('Played defense'),
      if (m.forms > 1) _t('{n} scouts', {'n': m.forms}),
    ];
    return InkWell(
      onTap: () => _openMatch(context, m),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(fullMatchTitle(m.level, m.set, m.number),
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  Text(shortNumber(m.points),
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()])),
                ]),
                const SizedBox(height: 5),
                ShareBar(share: peak <= 0 ? 0 : m.points / peak),
                const SizedBox(height: 4),
                Text(details.join(' • '),
                    style: TextStyle(
                        color: Elysium.mutedOf(context), fontSize: 13)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, color: Elysium.mutedOf(context)),
        ]),
      ),
    );
  }
}

/// Several scouts watched the robot in this match: choose whose form to open.
class _FormSheet extends StatelessWidget {
  final TeamMatchNumbers match;
  const _FormSheet(this.match);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final e in match.entries)
              ListTile(
                onTap: () => Navigator.of(context).pop(e),
                title: Text(e.scouterName),
                // The direction marks keep the date readable in Hebrew.
                subtitle: e.createdAt.isEmpty
                    ? null
                    : Text(
                        '\u2066${FilledByBanner.formatTime(e.createdAt)}\u2069'),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
          ],
        ),
      ),
    );
  }
}
