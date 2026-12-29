import '../models/team_model.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/saved_picture.dart';
import '../services/tba_service.dart';
import 'shift_grid.dart';

String _t(String text) => LocaleService.instance.text(text);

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
String _phase(TbaMatch m) => switch (ShiftGrid.phaseOf(m)) {
      'Qualifications' => _t('Qualification'),
      final phase => _t(phase),
    };

/// "Assignments, Qualification 1–6".
String _title(String what, List<TbaMatch> matches) {
  final first = ShiftGrid.numberOf(matches.first);
  final last = ShiftGrid.numberOf(matches.last);
  return '${_t(what)}, ${_phase(matches.first)} '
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

/// Who scouts which robot in every match, and which robots nobody scouts.
PeopleGridPicture assignmentsPicture({
  required CompetitionInfo competition,
  required List<TbaMatch> matches,
  required List<TeamMember> members,
  required List<PictureShift> Function(TbaMatch match) shifts,
  required String Function(int team) teamName,
}) {
  GridRobot robot(TbaMatch match, int team, {bool isSuper = false}) =>
      GridRobot(
        team: team,
        name: team > 0 ? teamName(team) : '',
        red: match.redTeams.contains(team)
            ? true
            : match.blueTeams.contains(team)
                ? false
                : null,
        isSuper: isSuper,
      );

  return PeopleGridPicture(
    title: _t('Assignments'),
    subtitle: _subtitle(competition),
    rtl: LocaleService.instance.isHebrew,
    people: [for (final person in members) person.name],
    normalLabel: _t('Match scouting'),
    superLabel: _t('Super Scouting'),
    superMark: _t('Super'),
    nobodyLabel: _t('Not scouted'),
    parts: [
      for (final part in matchParts(matches))
        GridPart(
          title: _title('Assignments', part),
          corner: _phase(part.first),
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
            for (final person in members)
              [
                for (final m in part)
                  [
                    for (final s in shifts(m))
                      if (s.personId == person.id)
                        robot(m, s.team, isSuper: s.isSuper),
                  ],
              ],
          ],
          nobody: [
            for (final m in part)
              [
                for (final team in [...m.redTeams, ...m.blueTeams])
                  if (team > 0 && !shifts(m).any((s) => s.team == team))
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
  final phases = matchParts(matches, most: matches.length);
  return NumbersPicture(
    title: phases.length == 1 ? _title('Breaks', phases.first) : _t('Breaks'),
    subtitle: _subtitle(competition),
    rtl: LocaleService.instance.isHebrew,
    none: _t('No breaks'),
    rows: [
      for (final person in members)
        (
          name: person.name,
          groups: [
            for (final phase in phases)
              (
                label: phases.length == 1 ? '' : _phase(phase.first),
                numbers: ShiftGrid.breakNumbers(phase, cells[person.id]),
              ),
          ],
        ),
    ],
  );
}
