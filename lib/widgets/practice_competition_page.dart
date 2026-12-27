import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/team_model.dart';
import '../services/locale_service.dart';
import '../services/quals_generator.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'tba_event_picker.dart';

/// A practice copy of a real event: its teams and its qualification matches,
/// under an id of its own, so nothing touches the real event.
class PracticeCompetition {
  final CompetitionInfo competition;

  /// The event's own qualification matches ([] when they are not published:
  /// the app then draws matches between its teams).
  final List<GeneratedQual> quals;

  const PracticeCompetition(this.competition, this.quals);

  /// The copy of [event]. The id starts with the event's season, because the
  /// season decides which form is filled in.
  factory PracticeCompetition.of(
    TbaEvent event,
    List<TbaTeam> teams,
    List<TbaMatch> matches, {
    required String name,
    Random? random,
  }) {
    final code = (random ?? Random()).nextInt(1 << 24).toRadixString(36);
    final quals = [
      for (final m in matches)
        if (m.matchLevel == 'qm' &&
            m.matchNumber > 0 &&
            m.redTeams.length == 3 &&
            m.blueTeams.length == 3)
          GeneratedQual(
            matchNumber: m.matchNumber,
            red: m.redTeams,
            blue: m.blueTeams,
            surrogates: [
              for (final t in m.surrogateTeams)
                if (m.redTeams.contains(t) || m.blueTeams.contains(t)) t,
            ],
          ),
    ]..sort((a, b) => a.matchNumber.compareTo(b.matchNumber));
    final known = {for (final t in teams) t.number: t};
    final numbers = {
      ...known.keys,
      for (final q in quals) ...q.teams,
    }.toList()
      ..sort();
    return PracticeCompetition(
      CompetitionInfo(
        id: '${event.key}-practice-$code',
        name: name,
        teams: [
          for (final number in numbers)
            if (known[number] case final team?)
              TeamInfo.fromTba(
                number: number,
                name: team.name.isEmpty ? 'Team $number' : team.name,
                logoUrl: team.logoUrl,
              )
            else
              TeamInfo.unlisted(number),
        ],
      ),
      quals,
    );
  }
}

/// "Add practice competition" (V3): choose a real event; the app copies its
/// teams and matches. Pops with a [PracticeCompetition].
class PracticeCompetitionPage extends StatefulWidget {
  const PracticeCompetitionPage({super.key});

  @override
  State<PracticeCompetitionPage> createState() =>
      _PracticeCompetitionPageState();
}

class _PracticeCompetitionPageState extends State<PracticeCompetitionPage> {
  final _name = TextEditingController();
  TbaEventTeams? _picked;

  /// The event's schedule; null while it loads.
  List<TbaMatch>? _matches;
  bool _failed = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _t(String key, [Map<String, Object> values = const {}]) {
    var text = LocaleService.instance.text(key);
    values.forEach((k, v) => text = text.replaceAll('{$k}', '$v'));
    return text;
  }

  Future<void> _select() async {
    final picked = await Navigator.of(context).push<TbaEventTeams>(
      MaterialPageRoute(builder: (_) => const TbaEventPickerPage()),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _picked = picked;
      _name.text = _t('{event} (practice)', {'event': picked.event.name});
    });
    await _loadMatches();
  }

  Future<void> _loadMatches() async {
    final event = _picked!.event.key;
    setState(() {
      _matches = null;
      _failed = false;
    });
    List<TbaMatch>? matches;
    try {
      matches = await TbaService.instance.matchesAtEvent(event);
    } catch (_) {}
    if (!mounted || _picked?.event.key != event) return;
    setState(() {
      _matches = matches;
      _failed = matches == null;
    });
  }

  PracticeCompetition? get _copy {
    final picked = _picked, matches = _matches;
    if (picked == null || matches == null) return null;
    final name = _name.text.trim();
    return PracticeCompetition.of(
      picked.event,
      picked.teams,
      matches,
      name: name.isEmpty ? picked.event.name : name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final picked = _picked;
    final copy = _copy;
    final teams = copy?.competition.teams.length ?? 0;
    final tooFew = copy != null && teams < QualsGenerator.minTeams;
    return Scaffold(
      appBar: AppBar(
        title: const ElysiumAppBarTitle('Add practice competition'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Practice with the teams and matches of a real event. Your '
                'practice forms stay apart from the real event.',
                style: muted,
              ),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: _select,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(56),
                  alignment: AlignmentDirectional.centerStart,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: picked == null
                          ? const Text('Select event')
                          : material.Text(
                              picked.event.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                    if (picked != null) const Text('Change'),
                  ],
                ),
              ),
              if (picked != null) ...[
                const SizedBox(height: 20),
                TextField(
                  controller: _name,
                  decoration: InputDecoration(labelText: _t('Name')),
                ),
                const SizedBox(height: 16),
                if (_failed) ...[
                  const Text(
                    'Could not load the matches of this event.',
                    style: TextStyle(color: Elysium.danger),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _loadMatches,
                    child: const Text('Try again'),
                  ),
                ] else if (copy == null)
                  const LinearProgressIndicator()
                else if (tooFew)
                  material.Text(
                    _t(
                        'This event has {n} teams. A practice competition '
                        'needs at least {min}.',
                        {
                          'n': teams,
                          'min': QualsGenerator.minTeams,
                        }),
                    style: const TextStyle(color: Elysium.danger),
                  )
                else
                  material.Text(
                    copy.quals.isEmpty
                        ? _t(
                            '{n} teams. The event has no matches yet, so the '
                            'app draws them.',
                            {'n': teams})
                        : _t('{n} teams, {m} qualification matches',
                            {'n': teams, 'm': copy.quals.length}),
                    style: muted,
                  ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: copy == null || tooFew
                      ? null
                      : () => Navigator.of(context).pop(_copy),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: const Text('Add'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
