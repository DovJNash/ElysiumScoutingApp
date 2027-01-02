import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/form_file.dart';
import '../models/match_title.dart';
import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/app_navigation.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/event_now.dart';
import '../services/event_work.dart';
import '../services/form_drafts.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/pick_list_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'event_bar.dart';
import 'alliance_text.dart';
import 'localized_text.dart';
import 'match_list.dart';
import 'pick_list_view.dart';
import 'question_form.dart';
import 'scout_hub.dart';
import 'strategy_section.dart';
import 'team_picker.dart';
import 'while_shown.dart';

String _t(String key, [Map<String, Object> values = const {}]) {
  var text = LocaleService.instance.text(key);
  values.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}

/// A page the Leader opens from the home screen.
typedef HomeTool = (String label, Widget Function(CompetitionInfo event) page);

/// The first screen of every role (V2.3): what to do now.
/// * Everyone: the next match to scout, and the forms that were not sent.
/// * Strategy: our next match, and the top of the pick list.
/// * Leader: whose forms are missing, and the teams nobody has scouted.
class RoleHome extends StatefulWidget {
  final CompetitionInfo competition;
  final List<HomeTool> tools;

  const RoleHome({
    super.key,
    required this.competition,
    this.tools = const [],
  });

  @override
  State<RoleHome> createState() => _RoleHomeState();
}

class _RoleHomeState extends State<RoleHome> with WhileShown {
  final _news = Listenable.merge([
    EventMatches.instance,
    EventWork.instance,
    EventNumbers.instance,
    PickListService.instance,
    FormDrafts.instance,
    DataRepository.instance,
  ]);
  Timer? _clock;
  int _ticks = 0;

  /// Long lists start short.
  bool _allMissing = false;
  bool _allUnscouted = false;

  CompetitionInfo get _event => widget.competition;

  @override
  void initState() {
    super.initState();
    TbaService.instance.refreshTick.addListener(_open);
    _open();
  }

  @override
  void didUpdateWidget(covariant RoleHome old) {
    super.didUpdateWidget(old);
    if (old.competition.id != widget.competition.id) _open();
  }

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_open);
    super.dispose();
  }

  @override
  void onShown() {
    EventMatches.instance.watch();
    EventWork.instance.watch();
    // The countdown.
    _clock = Timer.periodic(const Duration(seconds: 10), (_) {
      if (++_ticks % 3 == 0) unawaited(PickListService.instance.sync());
      if (mounted) setState(() {});
    });
  }

  @override
  void onShownAgain() => _open();

  @override
  void onHidden() {
    EventMatches.instance.unwatch();
    EventWork.instance.unwatch();
    _clock?.cancel();
  }

  Future<void> _open() async {
    final event = _event;
    if (PickListService.allowed) {
      unawaited(PickListService.instance.open(event.id));
      unawaited(EventNumbers.instance.open(event));
    }
    await Future.wait([
      EventMatches.instance.open(event.id),
      EventWork.instance.open(event.id),
    ]);
  }

  Future<void> _refresh() async {
    unawaited(DataRepository.instance.pullRemote());
    await _open();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _news,
        builder: (context, _) => RefreshIndicator(
          onRefresh: _refresh,
          child: LayoutBuilder(builder: (context, box) {
            final (first, second) =
                switch (AuthService.instance.currentUser?.role) {
              UserRole.leader => _leader(context),
              UserRole.strategy => _strategy(context),
              _ => _scouter(context),
            };
            if (box.maxWidth < 900) {
              return ListView(
                padding: formPadding(box.maxWidth),
                children: [...first, ...second],
              );
            }
            Widget column(List<Widget> parts) => Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: parts,
                  ),
                );
            final margin = max(28.0, (box.maxWidth - 1120) / 2);
            return ListView(
              padding: EdgeInsets.fromLTRB(margin, 14, margin, 24),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    column(first),
                    const SizedBox(width: 56),
                    column(second),
                  ],
                ),
              ],
            );
          }),
        ),
      );

  // ------------------------------------------------------------------ roles

  (List<Widget>, List<Widget>) _scouter(BuildContext context) {
    final work = EventWork.instance;
    final own = _ownMatches(context);
    return (
      [
        if (!work.loaded)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (work.mine.isEmpty)
          EmptyState(
            icon: Icons.checklist_rounded,
            title: 'No matches assigned to you here',
            message: 'You can scout any match yourself.',
            action: FilledButton(
              onPressed: () {
                AppNavigation.pickMatchRequest.value = true;
                AppNavigation.openSection('Scout');
              },
              child: const Text('Choose a match myself'),
            ),
          )
        else if (own.isEmpty && work.late().isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Text(
              'All your assigned matches are submitted.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Elysium.success,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ...own,
      ],
      [..._notSent(context), ..._ourMatch(context)],
    );
  }

  (List<Widget>, List<Widget>) _strategy(BuildContext context) => (
        [
          ..._ownMatches(context),
          ..._notSent(context),
          ..._ourMatch(context),
        ],
        _pickList(context),
      );

  (List<Widget>, List<Widget>) _leader(BuildContext context) => (
        [
          ..._ownMatches(context),
          ..._notSent(context),
          ..._missingForms(context),
          ..._unscouted(context),
        ],
        [
          ..._ourMatch(context),
          if (widget.tools.isNotEmpty)
            _Part('More', children: [
              for (final (label, page) in widget.tools)
                _LinkRow(
                  title: _t(label),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => page(_event)),
                  ),
                ),
            ]),
        ],
      );

  // --------------------------------------------------- the person's own work

  /// The next match to scout, large, and the ones after it.
  List<Widget> _ownMatches(BuildContext context) {
    final next = EventWork.instance.upcoming();
    if (next.isEmpty) return const [];
    final after = next.skip(1).take(3).toList();
    final all = EventWork.instance.mine.length;
    return [
      _Part('Your next match', children: [
        NextMatchToScout(event: _event, assignment: next.first),
      ]),
      if (after.isNotEmpty)
        _Part(
          'After that',
          link: 'My matches',
          onLink: () => AppNavigation.openSection('Scout'),
          children: [
            for (final a in after) _ScoutRow(event: _event, assignment: a),
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: m.Text(
                '\u2066${EventWork.instance.sent} / $all\u2069 ${_t('done')}',
                style: TextStyle(color: Elysium.mutedOf(context)),
              ),
            ),
          ],
        ),
    ];
  }

  /// Forms that were started and not sent, and matches that were played
  /// without a form.
  List<Widget> _notSent(BuildContext context) {
    final next = EventWork.instance.upcoming().firstOrNull;
    bool same(FormDraft d, MatchAssignment a) =>
        d.kind == (a.isSuper ? FormKind.superScouting : FormKind.match) &&
        d.level == a.matchLevel &&
        d.set == a.setNumber &&
        d.number == a.matchNumber &&
        d.team == a.teamNumber;
    final drafts = [
      for (final kind in FormKind.values)
        for (final d in FormDrafts.instance.of(kind, _event.id))
          // The large button already continues this one.
          if (next == null || !same(d, next)) d,
    ];
    final late = [
      for (final a in EventWork.instance.late())
        if (!drafts.any((d) => same(d, a))) a,
    ];
    if (drafts.isEmpty && late.isEmpty) return const [];
    return [
      _Part('Not sent yet', children: [
        for (final d in drafts) _DraftRow(event: _event, draft: d),
        for (final a in late)
          _ScoutRow(event: _event, assignment: a, late: true),
      ]),
    ];
  }

  // -------------------------------------------------------------- our match

  List<Widget> _ourMatch(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final team = user?.teamNumber ?? 0;
    final matches = EventMatches.instance;
    final next = matches.upcomingOf(team).firstOrNull;
    final plans = user?.plansMatches ?? false;
    if (next == null && (!plans || !matches.loaded)) return const [];
    final played = matches.matches.any((m) => m.allTeams.contains(team));
    // The event is over and we were not in it: nothing to wait for.
    if (next == null &&
        !played &&
        matches.matches.isNotEmpty &&
        matches.matches.every(
            (m) => matches.isOver(m.matchLevel, m.setNumber, m.matchNumber))) {
      return const [];
    }
    return [
      _Part(
        'Our next match',
        children: [
          if (next != null)
            _OurMatchRow(next)
          else
            _Note(played
                ? 'We played all our matches here.'
                : 'Our matches are not in the schedule yet'),
        ],
      ),
    ];
  }

  void _openStrategy(StrategyTab tab) {
    StrategySection.tab.value = tab;
    AppNavigation.openSection('Strategy');
  }

  // -------------------------------------------------------------- pick list

  List<Widget> _pickList(BuildContext context) {
    final list = PickListService.instance;
    // Whether the team has a list is known once the server answered.
    if (!list.opened || (list.rows.isEmpty && list.syncedAt == null)) {
      return const [];
    }
    final teams = EventTeams(_event);
    final metric = metricsOf(_event.id).firstOrNull;
    final best = [
      for (final r in list.rows)
        if (!r.doNotPick && !r.taken) r,
    ];
    return [
      _Part(
        'Pick list',
        link: list.rows.isEmpty ? 'Create' : 'Whole list',
        onLink: () => _openStrategy(StrategyTab.picks),
        children: [
          if (list.rows.isEmpty) const _Note('No pick list yet'),
          if (best.isNotEmpty && metric != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Text(
                metric.label,
                style:
                    TextStyle(fontSize: 12.5, color: Elysium.mutedOf(context)),
              ),
            ),
          for (final (i, r) in best.take(8).indexed)
            _LinkRow(
              leading: SizedBox(
                width: 28,
                child: m.Text(
                  '${i + 1}',
                  style: TextStyle(
                    color: Elysium.mutedOf(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              title: teamTitle(teams.of(r.robot)),
              value: switch (EventNumbers.instance.of(r.robot)) {
                final numbers? when metric != null =>
                  metric.format(metric.valueOf(numbers)),
                _ => null,
              },
              onTap: () => _openStrategy(StrategyTab.picks),
            ),
        ],
      ),
    ];
  }

  // ----------------------------------------------------------- for Leaders

  /// Who did not send the form of a match that was played.
  List<Widget> _missingForms(BuildContext context) {
    final work = EventWork.instance;
    final missing = work.missing();
    final shown = _allMissing ? missing : missing.take(5).toList();
    String matches(List<MatchAssignment> list) => [
          for (final a in list)
            '${_t(fullMatchTitle(a.matchLevel, a.setNumber, a.matchNumber))}'
                '${a.hasTeam ? ' (${a.teamNumber})' : ''}',
        ].inLine(', ');
    return [
      _Part('Missing forms', children: [
        if (missing.isEmpty)
          _Note(work.team.isEmpty
              ? 'Nobody has matches to scout yet.'
              : 'Everyone sent their forms.')
        else ...[
          const _Note('These matches were played. A form can still wait on '
              'the phone of the scout for internet.'),
          for (final (:person, matches: list) in shown)
            _Row(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: m.Text(
                        person,
                        style: const TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    m.Text(
                      '${list.length}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ]),
                  const SizedBox(height: 2),
                  m.Text(
                    matches(list),
                    maxLines: _allMissing ? 12 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: Elysium.mutedOf(context),
                    ),
                  ),
                ],
              ),
            ),
          if (!_allMissing && missing.length > shown.length)
            _More(
              count: missing.length,
              onTap: () => setState(() => _allMissing = true),
            ),
        ],
      ]),
    ];
  }

  /// The teams without a form, those that play first on top.
  List<Widget> _unscouted(BuildContext context) {
    final ours = AuthService.instance.currentUser?.teamNumber ?? 0;
    final scouted = {
      for (final e in EventNumbers.instance.forms)
        if (!e.isPractice) e.teamNum,
    };
    final matches = EventMatches.instance;
    // A team that is on the list of the event but plays no match did not come.
    final playing = {
      for (final match in matches.matches)
        if (match.matchLevel == 'qm') ...match.allTeams,
    };
    final others = [
      for (final t in _event.teams)
        if (t.number != ours && (playing.isEmpty || playing.contains(t.number)))
          t,
    ];
    if (others.isEmpty) return const [];
    final left = [
      for (final t in others)
        if (!scouted.contains(t.number)) t,
    ];
    final next = <int, (int, TbaMatch)>{};
    for (final (i, match) in matches.matches.indexed) {
      if (match.allTeams.every(next.containsKey) ||
          matches.isOver(
              match.matchLevel, match.setNumber, match.matchNumber)) {
        continue;
      }
      for (final team in match.allTeams) {
        next.putIfAbsent(team, () => (i, match));
      }
    }
    int order(TeamInfo t) => next[t.number]?.$1 ?? 1 << 20;
    left.sort((a, b) {
      final by = order(a).compareTo(order(b));
      return by != 0 ? by : a.number.compareTo(b.number);
    });
    final shown = _allUnscouted ? left : left.take(6).toList();
    String when(TeamInfo team) {
      final match = next[team.number]?.$2;
      if (match == null) return _t('No more matches here');
      final start =
          matches.startOf(match.matchLevel, match.setNumber, match.matchNumber);
      return [
        _t(match.title),
        if (start != null) startsIn(start),
      ].inLine();
    }

    return [
      _Part('Nobody scouted them yet', children: [
        if (left.isEmpty)
          const _Note('Every team has at least one form.')
        else if (EventNumbers.instance.forms.isEmpty)
          const _Note('No forms for this event yet')
        else ...[
          for (final t in shown) _LinkRow(title: teamTitle(t), under: when(t)),
          if (!_allUnscouted && left.length > shown.length)
            _More(
              count: left.length,
              onTap: () => setState(() => _allUnscouted = true),
            ),
        ],
      ]),
    ];
  }
}

// ---------------------------------------------------------------- the parts

/// A part of the home screen: a heading, with a link to all of it.
class _Part extends StatelessWidget {
  final String title;
  final String? link;
  final VoidCallback? onLink;
  final List<Widget> children;

  const _Part(this.title, {this.link, this.onLink, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 26),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Row(children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                if (link != null)
                  TextButton(
                    onPressed: onLink,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 40),
                    ),
                    child: Text(link!),
                  ),
              ]),
            ),
            ...children,
          ],
        ),
      );
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 6),
        child: Text(text, style: TextStyle(color: Elysium.mutedOf(context))),
      );
}

/// "Show all (12)" under a list that starts short.
class _More extends StatelessWidget {
  final int count;
  final VoidCallback onTap;
  const _More({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          child: m.Text(_t('Show all ({n})', {'n': count})),
        ),
      );
}

/// A line of a list, with a thin line under it.
class _Row extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _Row({required this.child, this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor)),
          ),
          child: child,
        ),
      );
}

/// A line with a title that is already in the right language.
class _LinkRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? under;
  final String? value;
  final VoidCallback? onTap;

  const _LinkRow({
    this.leading,
    required this.title,
    this.under,
    this.value,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => _Row(
        onTap: onTap,
        child: Row(children: [
          if (leading != null) leading!,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                m.Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.w600),
                ),
                if (under != null)
                  m.Text(
                    under!,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: Elysium.mutedOf(context),
                    ),
                  ),
              ],
            ),
          ),
          if (value != null)
            m.Text(
              value!,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            )
          else if (onTap != null)
            Icon(Icons.chevron_right_rounded, color: Elysium.mutedOf(context)),
        ]),
      );
}

TeamInfo _teamOf(CompetitionInfo event, int number) =>
    event.teams.where((t) => t.number == number).firstOrNull ??
    TeamInfo.unlisted(number);

/// The next match to scout: the robot, when it starts, and the button. Also
/// on the Scouting page (V3.2).
class NextMatchToScout extends StatelessWidget {
  final CompetitionInfo event;
  final MatchAssignment assignment;

  /// Opens the form (null: the Scout section does it).
  final VoidCallback? onStart;

  const NextMatchToScout({
    super.key,
    required this.event,
    required this.assignment,
    this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final a = assignment;
    final matches = EventMatches.instance;
    final match = matches.find(a.matchLevel, a.setNumber, a.matchNumber);
    final start = matches.startOf(a.matchLevel, a.setNumber, a.matchNumber);
    final status =
        matches.liveOf(a.matchLevel, a.setNumber, a.matchNumber)?.status ?? '';
    final red = match == null || !a.hasTeam
        ? null
        : match.redTeams.contains(a.teamNumber)
            ? true
            : match.blueTeams.contains(a.teamNumber)
                ? false
                : null;
    final started = FormDrafts.instance[FormDraft.keyOf(
          a.isSuper ? FormKind.superScouting : FormKind.match,
          event.id,
          a.matchLevel,
          a.setNumber,
          a.matchNumber,
          a.teamNumber,
        )] !=
        null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                fullMatchTitle(a.matchLevel, a.setNumber, a.matchNumber),
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (start != null)
                m.Text(
                  startsIn(start),
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w700),
                ),
              if (status.isNotEmpty)
                Text(
                  status,
                  style: TextStyle(color: Elysium.mutedOf(context)),
                ),
            ]),
          ],
        ),
        const SizedBox(height: 12),
        if (a.hasTeam)
          Row(children: [
            TeamLogo(team: _teamOf(event, a.teamNumber), size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  m.Text(
                    teamTitle(_teamOf(event, a.teamNumber)),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  if (red != null || a.isSuper)
                    m.Text(
                      [
                        if (red != null)
                          _t(red ? 'Red alliance' : 'Blue alliance'),
                        if (a.isSuper) _t('Super Scouting'),
                      ].inLine(),
                      style: TextStyle(
                        color: allianceColor(context, red),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
          ])
        else
          const Text('You choose the robot when you start.'),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: onStart ?? () => AppNavigation.scout(a),
          child: Text(started ? 'Continue' : 'Start scouting'),
        ),
      ],
    );
  }
}

/// A match to scout, as a line of a list.
class _ScoutRow extends StatelessWidget {
  final CompetitionInfo event;
  final MatchAssignment assignment;

  /// It was played already.
  final bool late;

  const _ScoutRow({
    required this.event,
    required this.assignment,
    this.late = false,
  });

  @override
  Widget build(BuildContext context) {
    final a = assignment;
    final start =
        EventMatches.instance.startOf(a.matchLevel, a.setNumber, a.matchNumber);
    return _LinkRow(
      title: [
        _t(fullMatchTitle(a.matchLevel, a.setNumber, a.matchNumber)),
        if (!late && start != null) startsIn(start),
      ].inLine(),
      under: [
        if (a.hasTeam) teamTitle(_teamOf(event, a.teamNumber)),
        if (a.isSuper) _t('Super Scouting'),
        if (late) _t('The match was played'),
      ].inLine(),
      onTap: () => AppNavigation.scout(a),
    );
  }
}

/// A form that was started and not sent.
class _DraftRow extends StatelessWidget {
  final CompetitionInfo event;
  final FormDraft draft;
  const _DraftRow({required this.event, required this.draft});

  @override
  Widget build(BuildContext context) {
    final d = draft;
    return _LinkRow(
      title: d.kind == FormKind.pit ? _t('Pit Scouting') : _t(d.matchTitle),
      under: [
        teamTitle(_teamOf(event, d.team)),
        if (d.kind == FormKind.superScouting) _t('Super Scouting'),
        _t('Unfinished form'),
      ].inLine(),
      onTap: () {
        if (d.kind == FormKind.pit) {
          // The pit page lists it with a button to continue.
          ScoutHub.request.value = ScoutKind.pit;
          AppNavigation.openSection('Scout');
          return;
        }
        AppNavigation.scout(MatchAssignment(
          competitionId: event.id,
          matchLevel: d.level,
          setNumber: d.set,
          matchNumber: d.number,
          teamNumber: d.team,
          kind: d.kind == FormKind.superScouting
              ? MatchAssignment.superScouting
              : MatchAssignment.scouting,
        ));
      },
    );
  }
}

/// Our next match: when, with whom and against whom.
class _OurMatchRow extends StatelessWidget {
  final TbaMatch match;
  const _OurMatchRow(this.match);

  @override
  Widget build(BuildContext context) {
    final start = EventMatches.instance
        .startOf(match.matchLevel, match.setNumber, match.matchNumber);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                match.title,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
            if (start != null)
              m.Text(
                startsIn(start),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
          ]),
          const SizedBox(height: 4),
          AllianceText(
            red: match.redTeams,
            blue: match.blueTeams,
            surrogates: match.surrogateTeams,
            highlight: AuthService.instance.currentUser?.teamNumber,
          ),
        ],
      ),
    );
  }
}
