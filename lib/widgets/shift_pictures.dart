import 'package:flutter/material.dart' hide Text;

import '../models/team_model.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/saved_picture.dart';
import '../services/tba_service.dart';
import 'localized_text.dart';
import 'shift_grid.dart';

/// A text in the language of the picture.
typedef _Words = String Function(String text);

/// What the picture of the assignments shows (V3.2).
typedef PictureChoice = ({bool isSuper, bool hebrew});

/// Asks for Regular or Super and for the language, before the picture is
/// saved. Hebrew is chosen, whatever the app's language is. Null: closed.
Future<PictureChoice?> askPicture(
  BuildContext context, {
  required bool regular,
  required bool special,
}) {
  var isSuper = !regular && special;
  var hebrew = true;
  return showModalBottomSheet<PictureChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: false,
                  enabled: regular,
                  label: const Text('Regular'),
                ),
                ButtonSegment(
                  value: true,
                  enabled: special,
                  label: const Text('Super'),
                ),
              ],
              selected: {isSuper},
              onSelectionChanged: (v) => setState(() => isSuper = v.first),
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: true, label: Text('Hebrew')),
                ButtonSegment(value: false, label: Text('English')),
              ],
              selected: {hebrew},
              onSelectionChanged: (v) => setState(() => hebrew = v.first),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop((isSuper: isSuper, hebrew: hebrew)),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    ),
  );
}

String _two(int n) => n.toString().padLeft(2, '0');

String _clock(DateTime at) => '${_two(at.hour)}:${_two(at.minute)}';

/// "ISR District Event #2 · 27/12/2026 14:05": the assignments can change, so
/// the picture says when it was made.
String _subtitle(CompetitionInfo competition) {
  final now = DateTime.now();
  return '\u2068${competition.name}\u2069 · '
      '\u2066${now.day}/${now.month}/${now.year} ${_clock(now)}\u2069';
}

/// "Qualification" or "Playoffs", as in the titles of the matches.
String _phase(_Words t, TbaMatch m) => switch (ShiftGrid.phaseOf(m)) {
      'Qualifications' => t('Qualification'),
      final phase => t(phase),
    };

/// "Match scouting, Qualification 1–6".
String _title(_Words t, String what, List<TbaMatch> matches) {
  final first = ShiftGrid.numberOf(matches.first);
  final last = ShiftGrid.numberOf(matches.last);
  return '${t(what)}, ${_phase(t, matches.first)} '
      '\u2066${first == last ? first : '$first\u2013$last'}\u2069';
}

/// [matches] of one phase each, in parts of [most] or a bit less, so the last
/// picture does not get a single match.
List<List<TbaMatch>> matchParts(List<TbaMatch> matches, {int most = 6}) {
  final phases = <String, List<TbaMatch>>{};
  for (final m in matches) {
    (phases[ShiftGrid.phaseOf(m)] ??= []).add(m);
  }
  return [
    for (final all in phases.values)
      for (var n = (all.length / most).ceil(), i = 0; i < n; i++)
        all.sublist(all.length * i ~/ n, all.length * (i + 1) ~/ n),
  ];
}

/// What a person does in a match.
typedef PictureShift = ({String personId, int team, bool isSuper});

/// Who scouts which robot in every match: match scouting or Super Scouting,
/// never both (V3.2). Match scouting also has the robots nobody scouts. The
/// picture has its own language.
PeopleGridPicture assignmentsPicture({
  required CompetitionInfo competition,
  required List<TbaMatch> matches,
  required List<TeamMember> members,
  required List<PictureShift> Function(TbaMatch match) shifts,
  required String Function(int team) teamName,
  required bool isSuper,
  required bool hebrew,
}) {
  String t(String text) => LocaleService.instance.textIn(text, hebrew: hebrew);
  GridRobot robot(TbaMatch match, int team) => GridRobot(
        team: team,
        name: team > 0 ? teamName(team) : t('Super'),
        red: match.redTeams.contains(team)
            ? true
            : match.blueTeams.contains(team)
                ? false
                : null,
      );
  final work = {
    for (final m in matches)
      m: [
        for (final s in shifts(m))
          if (s.isSuper == isSuper) s,
      ],
  };
  final busy = {
    for (final all in work.values)
      for (final s in all) s.personId,
  };
  final people = [
    for (final person in members)
      if (busy.contains(person.id)) person,
  ];
  final what = isSuper ? 'Super Scouting' : 'Match scouting';

  return PeopleGridPicture(
    title: t(what),
    subtitle: _subtitle(competition),
    rtl: hebrew,
    people: [for (final person in people) person.name],
    nobodyLabel: t('Not scouted'),
    parts: [
      for (final part in matchParts(matches))
        GridPart(
          title: _title(t, what, part),
          corner: _phase(t, part.first),
          matches: [
            for (final m in part)
              (
                number: ShiftGrid.numberOf(m),
                time: switch (m.shownTime?.toLocal()) {
                  null => '',
                  final at => _clock(at),
                },
              ),
          ],
          cells: [
            for (final m in part)
              [
                for (final person in people)
                  [
                    for (final s in work[m]!)
                      if (s.personId == person.id) robot(m, s.team),
                  ],
              ],
          ],
          nobody: [
            for (final m in part)
              [
                if (!isSuper)
                  for (final team in [...m.redTeams, ...m.blueTeams])
                    if (team > 0 && !work[m]!.any((s) => s.team == team))
                      robot(m, team),
              ],
          ],
        ),
    ],
  );
}

/// In which matches everybody has a break.
NumbersPicture breaksPicture({
  required CompetitionInfo competition,
  required List<TbaMatch> matches,
  required List<TeamMember> members,
  required Map<String, Map<String, String>> cells,
}) {
  final t = LocaleService.instance.text;
  final phases = matchParts(matches, most: matches.length);
  return NumbersPicture(
    title: phases.length == 1 ? _title(t, 'Breaks', phases.first) : t('Breaks'),
    subtitle: _subtitle(competition),
    rtl: LocaleService.instance.isHebrew,
    none: t('No breaks'),
    rows: [
      for (final person in members)
        (
          name: person.name,
          groups: [
            for (final phase in phases)
              (
                label: phases.length == 1 ? '' : _phase(t, phase.first),
                numbers: ShiftGrid.breakNumbers(phase, cells[person.id]),
              ),
          ],
        ),
    ],
  );
}
