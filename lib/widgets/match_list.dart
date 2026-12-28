import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../services/auth_service.dart';
import '../services/current_event.dart';
import '../services/event_now.dart';
import '../services/locale_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'alliance_text.dart';
import 'localized_text.dart';

/// "10:05", with the date when it is not today.
String matchClock(DateTime time) {
  final t = time.toLocal();
  final now = DateTime.now();
  String two(int v) => v.toString().padLeft(2, '0');
  final clock = '${two(t.hour)}:${two(t.minute)}';
  return t.year == now.year && t.month == now.month && t.day == now.day
      ? clock
      : '${two(t.day)}/${two(t.month)} $clock';
}

/// "in 12 min", "Now", or the clock of a match that is further away.
String startsIn(DateTime start, {DateTime? now}) {
  final t = LocaleService.instance.text;
  final left = start.difference(now ?? DateTime.now());
  if (left > const Duration(minutes: 59) ||
      left < const Duration(minutes: -8)) {
    return '\u2066${matchClock(start)}\u2069';
  }
  if (left <= Duration.zero) return t('Now');
  return t('in {n} min').replaceAll('{n}', '${(left.inSeconds / 60).ceil()}');
}

/// The matches of an event as the lists show them (V2.3): practice and what
/// was played fold into one row each, so a list begins with the next match.
class MatchGroups {
  final List<TbaMatch> practice;
  final List<TbaMatch> played;
  final List<TbaMatch> coming;

  const MatchGroups._(this.practice, this.played, this.coming);

  factory MatchGroups.of(List<TbaMatch> matches, {DateTime? now}) {
    now ??= DateTime.now();
    final over = <TbaMatch>[], coming = <TbaMatch>[];
    for (final match in matches) {
      (_isOver(match, now) ? over : coming).add(match);
    }
    // On the practice day, practice matches are played like any other.
    final practiceDay = coming.any((match) => match.matchLevel == 'pm');
    bool practice(TbaMatch match) => match.matchLevel == 'pm' && !practiceDay;
    return MatchGroups._(
      over.where(practice).toList(),
      over.where((match) => !practice(match)).toList(),
      coming,
    );
  }

  static bool _isOver(TbaMatch match, DateTime now) {
    final live = EventMatches.instance;
    if (live.event == match.competitionKey) {
      return live.isOver(match.matchLevel, match.setNumber, match.matchNumber,
          now: now);
    }
    // Another event than the current one.
    final start = match.shownTime;
    return match.redScore != null ||
        start != null && now.isAfter(start.add(const Duration(minutes: 15)));
  }

  /// null: the event is over (or has no matches yet).
  TbaMatch? get next => coming.firstOrNull;
}

/// Which of the folded rows of a match list are open.
class MatchFolds {
  bool practice = false;

  /// null: closed, unless there is nothing left to play.
  bool? played;
}

/// The rows of a match list, with practice and what was played folded.
List<Widget> foldedMatches(
  MatchGroups groups, {
  required MatchFolds folds,
  required VoidCallback onFold,
  required Widget Function(TbaMatch match) row,
  double inset = 16,
}) {
  final playedOpen = folds.played ?? groups.coming.isEmpty;
  return [
    if (groups.practice.isNotEmpty) ...[
      FoldRow(
        label: 'Practice matches',
        count: groups.practice.length,
        open: folds.practice,
        inset: inset,
        onTap: () {
          folds.practice = !folds.practice;
          onFold();
        },
      ),
      if (folds.practice)
        for (final match in groups.practice) row(match),
    ],
    if (groups.played.isNotEmpty) ...[
      FoldRow(
        label: 'Already played',
        count: groups.played.length,
        open: playedOpen,
        inset: inset,
        onTap: () {
          folds.played = !playedOpen;
          onFold();
        },
      ),
      if (playedOpen)
        for (final match in groups.played) row(match),
    ],
    for (final match in groups.coming) row(match),
  ];
}

/// "Already played (40)": opens and closes what is folded under it.
class FoldRow extends StatelessWidget {
  final String label;
  final int count;
  final bool open;

  /// From the sides of the list.
  final double inset;
  final VoidCallback onTap;

  const FoldRow({
    super.key,
    required this.label,
    required this.count,
    required this.open,
    this.inset = 16,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final muted = Elysium.mutedOf(context);
    return InkWell(
      onTap: onTap,
      child: Semantics(
        button: true,
        expanded: open,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 13),
          child: Row(children: [
            Expanded(
              child: m.Text.rich(TextSpan(
                text: LocaleService.instance.text(label),
                style: const TextStyle(fontSize: 15),
                children: [
                  TextSpan(
                    text: ' \u2066($count)\u2069',
                    style: TextStyle(color: muted),
                  ),
                ],
              )),
            ),
            Icon(
              open
                  ? Icons.arrow_drop_up_rounded
                  : Icons.arrow_drop_down_rounded,
              color: muted,
            ),
          ]),
        ),
      ),
    );
  }
}

/// When a match starts: "in 12 min" for the next one, the clock for others.
class MatchTime extends StatelessWidget {
  final DateTime start;
  final bool next;
  const MatchTime(this.start, {super.key, this.next = false});

  @override
  Widget build(BuildContext context) => m.Text(
        next ? startsIn(start) : '\u2066${matchClock(start)}\u2069',
        style: TextStyle(
          fontSize: 15,
          color: next ? Elysium.blueTextOf(context) : Elysium.mutedOf(context),
          fontWeight: next ? FontWeight.w600 : null,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
}

/// One match in a list on a phone: its name, when it starts, and the teams.
class MatchRow extends StatelessWidget {
  final TbaMatch match;

  /// The next match of the event stands out.
  final bool next;
  final DateTime? start;
  final Color? background;

  /// After the time: the score, or that it was scouted.
  final Widget? end;

  /// More lines under the teams.
  final List<Widget> under;
  final VoidCallback? onTap;

  const MatchRow({
    super.key,
    required this.match,
    this.next = false,
    this.start,
    this.background,
    this.end,
    this.under = const [],
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: next
            ? Theme.of(context).colorScheme.surface
            : background ?? Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: next
                ? BoxDecoration(
                    border: BorderDirectional(
                      start: BorderSide(color: Elysium.primaryNow, width: 4),
                    ),
                  )
                : null,
            padding: EdgeInsetsDirectional.fromSTEB(next ? 12 : 16, 9, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(
                      match.title,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (start case final start?) MatchTime(start, next: next),
                  if (end case final end?) ...[const SizedBox(width: 12), end],
                ]),
                const SizedBox(height: 3),
                AllianceText(
                  red: match.redTeams,
                  blue: match.blueTeams,
                  surrogates: match.surrogateTeams,
                  highlight: AuthService.instance.currentUser?.teamNumber,
                  size: 15,
                ),
                for (final line in under)
                  Padding(padding: const EdgeInsets.only(top: 3), child: line),
              ],
            ),
          ),
        ),
      );
}

/// Final score, red then blue, each in its alliance color.
class MatchScore extends StatelessWidget {
  final int red;
  final int blue;
  const MatchScore({super.key, required this.red, required this.blue});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const style = TextStyle(
      fontWeight: FontWeight.w700,
      fontSize: 14,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    // Always red first, even in Hebrew.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$red',
              style: style.copyWith(
                color: dark ? AllianceText.redColorDark : AllianceText.redColor,
              ),
            ),
            Text(' – ', style: style.copyWith(color: Elysium.mutedOf(context))),
            Text(
              '$blue',
              style: style.copyWith(
                color:
                    dark ? AllianceText.blueColorDark : AllianceText.blueColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The number of a robot in the color of its alliance, with the name of the
/// team under it; ours stands out.
class RobotNumber extends StatelessWidget {
  final int team;
  final bool red;
  final bool surrogate;
  final FontWeight weight;
  const RobotNumber(
    this.team, {
    super.key,
    required this.red,
    this.surrogate = false,
    this.weight = FontWeight.w500,
  });

  @override
  Widget build(BuildContext context) {
    final ours = team == AuthService.instance.currentUser?.teamNumber;
    final color = allianceColor(context, red);
    final number = m.Text(
      '\u2066$team${surrogate ? '*' : ''}\u2069',
      maxLines: 1,
      style: TextStyle(
        fontSize: 15,
        color: color,
        fontWeight: ours ? FontWeight.w700 : weight,
        decoration: ours ? TextDecoration.underline : null,
        decorationColor: color,
        decorationThickness: 2,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return ListenableBuilder(
      listenable: CurrentEvent.instance,
      builder: (context, _) {
        final name = CurrentEvent.instance.teamName(team);
        if (name.isEmpty) return number;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [number, TeamNameText(name, textAlign: TextAlign.center)],
        );
      },
    );
  }
}

/// A column of [MatchTable] after the two alliances (null: an empty cell).
typedef MatchColumn = ({
  String label,
  double width,
  Widget? Function(TbaMatch match) cell,
});

/// The matches of an event as a table on a laptop (V2.3), red and blue side
/// by side. It opens at the next match, with [above] played ones over it.
class MatchTable extends StatefulWidget {
  final List<TbaMatch> matches;
  final TbaMatch? next;
  final int above;
  final double rowHeight;
  final DateTime? Function(TbaMatch match) start;
  final Widget Function(TbaMatch match, int team, bool red) robot;
  final List<MatchColumn> more;

  /// The matches that are about the person looking at it.
  final bool Function(TbaMatch match)? marked;

  const MatchTable({
    super.key,
    required this.matches,
    required this.next,
    this.above = 3,
    this.rowHeight = 50,
    required this.start,
    required this.robot,
    this.more = const [],
    this.marked,
  });

  @override
  State<MatchTable> createState() => _MatchTableState();
}

class _MatchTableState extends State<MatchTable> {
  static const _bottom = 16.0;

  /// A narrow window leaves more room for the robots.
  bool _tight = false;
  double get _name => _tight ? 128 : 150;
  double get _time => _tight ? 92 : 110;
  double _widthOf(MatchColumn column) => column.width * (_tight ? 0.75 : 1);

  ScrollController? _scroll;
  double _height = 0;

  /// Somebody scrolled: from then on it stays where they put it.
  bool _moved = false;

  double get _place {
    final next = widget.next;
    final at = next == null ? 0 : widget.matches.indexOf(next);
    final length = widget.matches.length * widget.rowHeight + _bottom;
    return (max(0, at - widget.above) * widget.rowHeight)
        .clamp(0.0, max(0.0, length - _height));
  }

  @override
  void didUpdateWidget(covariant MatchTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The times came after the matches, or a match was played.
    if (_moved) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final scroll = _scroll;
      if (!mounted || _moved || scroll == null || !scroll.hasClients) return;
      if (scroll.offset != _place) scroll.jumpTo(_place);
    });
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget heading(String label, {bool center = true}) => Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: center ? TextAlign.center : null,
          style: TextStyle(fontSize: 13, color: Elysium.mutedOf(context)),
        );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: LayoutBuilder(builder: (context, box) {
        final side = max(24.0, (box.maxWidth - 1100) / 2);
        _tight = box.maxWidth < 1000;
        return Column(children: [
          Padding(
            padding: EdgeInsets.fromLTRB(side + 6, 10, side + 6, 9),
            child: Row(children: [
              SizedBox(width: _name, child: heading('Match', center: false)),
              SizedBox(width: _time, child: heading('Time')),
              Expanded(child: heading('Red alliance')),
              Expanded(child: heading('Blue alliance')),
              for (final column in widget.more)
                SizedBox(
                  width: _widthOf(column),
                  child: heading(column.label),
                ),
            ]),
          ),
          const Divider(),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              _height = box.maxHeight;
              return NotificationListener<UserScrollNotification>(
                onNotification: (scroll) {
                  if (scroll.direction != ScrollDirection.idle) _moved = true;
                  return false;
                },
                child: ListView.builder(
                  controller: _scroll ??=
                      ScrollController(initialScrollOffset: _place),
                  padding: EdgeInsets.fromLTRB(side, 0, side, _bottom),
                  itemExtent: widget.rowHeight,
                  itemCount: widget.matches.length,
                  itemBuilder: (context, i) => _row(context, widget.matches[i]),
                ),
              );
            }),
          ),
        ]);
      }),
    );
  }

  Widget _row(BuildContext context, TbaMatch match) {
    final theme = Theme.of(context);
    final next = identical(match, widget.next);
    final start = widget.start(match);
    Widget alliance(List<int> teams, bool red) => Expanded(
          child: Row(children: [
            for (final team in teams)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Center(child: widget.robot(match, team, red)),
                ),
              ),
            if (teams.isEmpty)
              Expanded(
                child: Text(
                  'Teams not listed',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(fontSize: 13, color: Elysium.mutedOf(context)),
                ),
              ),
          ]),
        );
    return Container(
      decoration: BoxDecoration(
        color: next
            ? theme.colorScheme.surface
            : widget.marked?.call(match) ?? false
                ? assignedColor(context)
                : null,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(children: [
        SizedBox(
          width: _name,
          child: Text(
            match.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
        SizedBox(
          width: _time,
          child: start == null
              ? null
              : Center(child: MatchTime(start, next: next)),
        ),
        alliance(match.redTeams, true),
        alliance(match.blueTeams, false),
        for (final column in widget.more)
          SizedBox(
            width: _widthOf(column),
            child: switch (column.cell(match)) {
              final cell? => Center(child: cell),
              null => null,
            },
          ),
      ]),
    );
  }
}

/// Behind a match that is assigned to the person looking at it.
Color assignedColor(BuildContext context) => Elysium.warning
    .fade(Theme.of(context).brightness == Brightness.dark ? 0.10 : 0.07);
