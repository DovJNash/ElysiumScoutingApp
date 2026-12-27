import 'package:flutter/painting.dart';

import '../models/team_model.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/table_picture.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'alliance_text.dart';
import 'shift_grid.dart';

String _t(String text) => LocaleService.instance.text(text);

String _two(int n) => n.toString().padLeft(2, '0');

String _clock(DateTime at) => '\u2066${_two(at.hour)}:${_two(at.minute)}\u2069';

/// "Assignments · 27/12/2026 14:05": the assignments can change, so the
/// picture says when it was made.
String _subtitle(String what) {
  final now = DateTime.now();
  return '${_t(what)} · \u2066${now.day}/${now.month}/${now.year}\u2069 '
      '${_clock(now)}';
}

/// A name that stays on one line and in its own direction.
String _whole(String name) =>
    '\u2068${name.length > 18 ? name : name.replaceAll(' ', '\u00a0')}\u2069';

/// Who scouts which robot in every match. [scouts] gives the names for a
/// robot, [others] the robots with a scout that do not play in the match.
TablePicture assignmentsPicture({
  required CompetitionInfo competition,
  required List<TbaMatch> matches,
  required List<({String name, bool isSuper})> Function(
          TbaMatch match, int robot)
      scouts,
  required Iterable<int> Function(TbaMatch match) others,
}) {
  int most(List<int> Function(TbaMatch) teams) =>
      matches.fold(0, (n, m) => teams(m).length > n ? teams(m).length : n);
  final red = most((m) => m.redTeams);
  final blue = most((m) => m.blueTeams);
  final more = matches.any((m) => others(m).isNotEmpty);
  final width = red > 2 ? 160.0 : 200.0;

  List<InlineSpan> robot(TbaMatch match, int team, Color color) {
    final names = scouts(match, team);
    return [
      TextSpan(
        text: team > 0 ? '\u2066$team\u2069\n' : '\u2013\n',
        style: TablePicture.style(
          size: 15,
          weight: FontWeight.w700,
          color: color,
        ),
      ),
      names.isEmpty
          ? TextSpan(
              text: _t('Nobody'),
              style: TablePicture.style(color: Elysium.muted),
            )
          : TextSpan(
              text: [
                for (final s in names)
                  '${_whole(s.name)}${s.isSuper ? ' (${_t('Super')})' : ''}',
              ].join(', '),
              style: TablePicture.style(),
            ),
    ];
  }

  List<TextSpan> side(
          TbaMatch match, List<int> teams, int count, Color color) =>
      [
        for (var i = 0; i < count; i++)
          i < teams.length
              ? TextSpan(children: robot(match, teams[i], color))
              : const TextSpan(text: ''),
      ];

  return TablePicture(
    title: competition.name,
    subtitle: _subtitle('Assignments'),
    rtl: LocaleService.instance.isHebrew,
    columns: [
      (label: _t('Match'), width: 130, color: null),
      for (var i = 0; i < red; i++)
        (label: _t('Red'), width: width, color: AllianceText.redColor),
      for (var i = 0; i < blue; i++)
        (label: _t('Blue'), width: width, color: AllianceText.blueColor),
      if (more) (label: _t('More'), width: 160, color: null),
    ],
    rows: [
      for (final match in matches)
        [
          TextSpan(children: [
            TextSpan(
              text: _t(match.title),
              style: TablePicture.style(weight: FontWeight.w700),
            ),
            if (match.shownTime?.toLocal() case final at?)
              TextSpan(
                text: '\n${_clock(at)}',
                style: TablePicture.style(color: Elysium.muted),
              ),
          ]),
          ...side(match, match.redTeams, red, AllianceText.redColor),
          ...side(match, match.blueTeams, blue, AllianceText.blueColor),
          if (more)
            TextSpan(children: [
              for (final (i, team) in others(match).indexed) ...[
                if (i > 0) const TextSpan(text: '\n'),
                ...robot(match, team, Elysium.text),
              ],
            ]),
        ],
    ],
  );
}

/// In which matches everybody has a break: a row per person and a column per
/// phase of the event.
TablePicture breaksPicture({
  required CompetitionInfo competition,
  required List<TbaMatch> matches,
  required List<TeamMember> members,
  required Map<String, Map<String, String>> cells,
}) {
  final phases = {for (final m in matches) ShiftGrid.phaseOf(m)}.toList();
  return TablePicture(
    title: competition.name,
    subtitle: _subtitle('Breaks'),
    rtl: LocaleService.instance.isHebrew,
    columns: [
      (label: _t('Name'), width: 170, color: null),
      for (final phase in phases)
        (
          label: _t(phase),
          // Most breaks are in the qualifications.
          width: phase == 'Qualifications' || phases.length == 1 ? 560 : 190,
          color: null,
        ),
    ],
    rows: [
      for (final person in members)
        [
          TextSpan(
            text: '\u2068${person.name}\u2069',
            style: TablePicture.style(size: 15, weight: FontWeight.w700),
          ),
          for (final phase in phases)
            TextSpan(
              text: switch (ShiftGrid.breakNumbers(
                [
                  for (final m in matches)
                    if (ShiftGrid.phaseOf(m) == phase) m,
                ],
                cells[person.id],
              )) {
                [] => _t('No breaks'),
                final numbers => numbers.join(', '),
              },
              style: TablePicture.style(size: 15),
            ),
        ],
    ],
  );
}
