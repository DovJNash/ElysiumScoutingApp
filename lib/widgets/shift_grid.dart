import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/match_title.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Who works which match (V1.4.4). A row per person (names stay in place)
/// and a column per match, under the phase it belongs to (Practice,
/// Qualifications, Playoffs); long schedules scroll sideways. A filled box
/// is match scouting or Super Scouting; an empty box is a break. Below it,
/// each person's breaks are written out.
class ShiftGrid extends StatelessWidget {
  final List<TbaMatch> matches;
  final List<TeamMember> members;

  /// What each person does: member id -> match key -> assignment kind.
  final Map<String, Map<String, String>> cells;

  /// Next to the title of the breaks.
  final Widget? breaksAction;

  const ShiftGrid({
    super.key,
    required this.matches,
    required this.members,
    required this.cells,
    this.breaksAction,
  });

  static const double _box = 20;
  static const double _gap = 2;
  static const double _column = _box + _gap;
  static const double _nameWidth = 96;

  static String _key(TbaMatch m) =>
      MatchAssignment.matchKeyOf(m.matchLevel, m.setNumber, m.matchNumber);

  /// The phase a match belongs to.
  static String phaseOf(TbaMatch m) => switch (m.matchLevel) {
        'pm' => 'Practice',
        'qm' => 'Qualifications',
        _ => 'Playoffs',
      };

  /// The match's number within its phase: 12, or 8 (playoff match 8), F2.
  static String numberOf(TbaMatch m) => switch (m.matchLevel) {
        'pm' || 'qm' => '${m.matchNumber}',
        'sf' => '${m.setNumber}',
        'f' => 'F${m.matchNumber}',
        _ => '${m.setNumber}-${m.matchNumber}',
      };

  /// A person's breaks in [matches], written out, e.g. "Qualification
  /// 5\u20136, Qualification 11\u201312". Empty when there are none.
  static List<String> breaksOf(
    List<TbaMatch> matches,
    Map<String, String>? cells,
    String Function(String) t,
  ) {
    String title(TbaMatch m) =>
        t(fullMatchTitle(m.matchLevel, m.setNumber, m.matchNumber));
    String range(TbaMatch a, TbaMatch b) {
      if (identical(a, b)) return title(a);
      final simple = a.matchLevel == b.matchLevel &&
          (a.matchLevel == 'qm' || a.matchLevel == 'pm');
      // The number range stays left-to-right in Hebrew ("5\u20136", not "6\u20135").
      return simple
          ? '${t(a.matchLevel == 'pm' ? 'Practice' : 'Qualification')} '
              '\u2066${a.matchNumber}\u2013${b.matchNumber}\u2069'
          : '${title(a)} \u2013 ${title(b)}';
    }

    final breaks = <String>[];
    TbaMatch? start;
    TbaMatch? end;
    for (final m in matches) {
      if (cells?[_key(m)] == null) {
        start ??= m;
        end = m;
      } else if (start != null) {
        breaks.add(range(start, end!));
        start = null;
      }
    }
    if (start != null) breaks.add(range(start, end!));
    return breaks;
  }

  /// The same breaks as numbers only ("5\u20136"), for [matches] of one phase.
  static List<String> breakNumbers(
    List<TbaMatch> matches,
    Map<String, String>? cells,
  ) {
    final runs = <List<TbaMatch>>[];
    var working = true;
    for (final m in matches) {
      final free = cells?[_key(m)] == null;
      if (free && working) runs.add([]);
      if (free) runs.last.add(m);
      working = !free;
    }
    return [
      for (final run in runs)
        run.length == 1
            ? '\u2066${numberOf(run.first)}\u2069'
            : '\u2066${numberOf(run.first)}\u2013${numberOf(run.last)}\u2069',
    ];
  }

  Widget _cell(BuildContext context, String? kind) {
    final empty = kind == null;
    return Container(
      width: _box,
      height: _box,
      margin: const EdgeInsets.all(_gap / 2),
      decoration: BoxDecoration(
        color: empty
            ? null
            : kind == MatchAssignment.superScouting
                ? Elysium.warning
                : Elysium.primaryNow,
        border: empty ? Border.all(color: Elysium.mutedOf(context)) : null,
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    final muted = Elysium.mutedOf(context);

    // Matches in a row of the same phase, for the phase titles.
    final phases = <(String, int)>[];
    for (final m in matches) {
      final phase = phaseOf(m);
      if (phases.isNotEmpty && phases.last.$1 == phase) {
        phases.last = (phase, phases.last.$2 + 1);
      } else {
        phases.add((phase, 1));
      }
    }

    const headerHeight = 18.0;
    final names = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: headerHeight * 2),
        for (final m in members)
          SizedBox(
            height: _column,
            width: _nameWidth,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: material.Text(
                m.name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ),
      ],
    );

    final grid = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (final (phase, count) in phases)
              Container(
                width: count * _column,
                height: headerHeight,
                padding: const EdgeInsetsDirectional.only(start: 2),
                alignment: AlignmentDirectional.centerStart,
                decoration: BoxDecoration(
                  border: BorderDirectional(
                    start: BorderSide(color: muted),
                    bottom: BorderSide(color: muted),
                  ),
                ),
                child: material.Text(
                  t(phase),
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
        Row(
          children: [
            for (final match in matches)
              SizedBox(
                width: _column,
                height: headerHeight,
                child: Center(
                  child: material.Text(
                    numberOf(match),
                    style: TextStyle(fontSize: 10, color: muted),
                  ),
                ),
              ),
          ],
        ),
        for (final m in members)
          Row(
            children: [
              for (final match in matches)
                _cell(context, cells[m.id]?[_key(match)]),
            ],
          ),
      ],
    );

    Widget legend(Color? color, String label) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: color,
                border: color == null ? Border.all(color: muted) : null,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 13)),
          ],
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            names,
            const SizedBox(width: 6),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: grid,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            legend(Elysium.primaryNow, 'Match scouting'),
            legend(Elysium.warning, 'Super Scouting'),
            legend(null, 'Break'),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Breaks',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
            ),
            if (breaksAction != null) breaksAction!,
          ],
        ),
        const SizedBox(height: 4),
        for (final m in members)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Builder(builder: (context) {
              final breaks = breaksOf(matches, cells[m.id], t);
              return material.Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${m.name}: ',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    TextSpan(
                      text: breaks.isEmpty ? t('No breaks') : breaks.join(', '),
                      style: TextStyle(color: muted),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 13),
              );
            }),
          ),
      ],
    );
  }
}
