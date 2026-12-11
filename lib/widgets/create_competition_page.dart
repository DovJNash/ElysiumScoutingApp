import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import '../models/team_model.dart';
import '../services/locale_service.dart';
import '../services/quals_generator.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'tba_event_picker.dart';
import 'team_picker.dart';

/// What the Leader entered when creating a competition.
class NewCompetition {
  final String id;
  final String name;
  final List<TeamInfo> teams;
  const NewCompetition({
    required this.id,
    required this.name,
    required this.teams,
  });
}

/// "Create competition": ID, name and a checklist of every Israeli district
/// team (ISR 2027) instead of typing team numbers. "Teams from a TBA event"
/// (V1.5.1) adds and selects the teams of any TBA event, also from outside
/// Israel.
/// Pops with a [NewCompetition], or null when cancelled.
///
/// With [initial] it edits that competition instead (the ID can't change).
class CreateCompetitionPage extends StatefulWidget {
  /// IDs that are already taken (compared ignoring upper/lower case).
  final Set<String> existingIds;
  final CompetitionInfo? initial;
  const CreateCompetitionPage({
    super.key,
    this.existingIds = const {},
    this.initial,
  });

  @override
  State<CreateCompetitionPage> createState() => _CreateCompetitionPageState();
}

class _CreateCompetitionPageState extends State<CreateCompetitionPage> {
  final _id = TextEditingController();
  final _name = TextEditingController();
  final _search = TextEditingController();
  final _manual = TextEditingController();

  /// The Israeli district teams.
  List<TeamInfo> _israeli = [];

  /// Teams from outside the Israeli list: those of the TBA event picked, or
  /// of the competition being edited. Never more than one event's teams
  /// (V1.5.1), so the list does not pile up.
  final List<TeamInfo> _extra = [];

  /// The Israeli teams plus [_extra], by number.
  List<TeamInfo> get _teams {
    final numbers = {for (final t in _israeli) t.number};
    return [
      ..._israeli,
      for (final t in _extra)
        if (!numbers.contains(t.number)) t,
    ]..sort((a, b) => a.number.compareTo(b.number));
  }

  /// The TBA event the teams were taken from: then only its teams are
  /// listed, until "Choose other teams".
  TbaEvent? _event;
  Set<int> _eventTeams = const {};
  bool _loading = true;
  final Set<int> _selected = {};

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _id.text = initial.id;
      _name.text = initial.name;
      _selected.addAll(initial.teams.map((t) => t.number));
      _extra.addAll(initial.teams);
    }
    _loadTeams();
  }

  @override
  void dispose() {
    _id.dispose();
    _name.dispose();
    _search.dispose();
    _manual.dispose();
    super.dispose();
  }

  Future<void> _loadTeams() async {
    List<TbaTeam> teams = [];
    try {
      teams = await TbaService.instance.israeliTeams();
    } catch (_) {
      teams = await TbaService.instance.cachedIsraeliTeams();
    }
    if (!mounted) return;
    setState(() {
      _israeli = teams
          .map((team) => TeamInfo.fromTba(
                number: team.number,
                name: team.name,
                logoUrl: team.logoUrl,
              ))
          .toList();
      _loading = false;
    });
  }

  /// "Teams from a TBA event": the event's teams become the choice, in place
  /// of whatever was chosen before.
  Future<void> _fromTbaEvent() async {
    final picked = await Navigator.of(context).push<TbaEventTeams>(
      MaterialPageRoute(builder: (_) => const TbaEventPickerPage()),
    );
    if (picked == null || !mounted) return;
    final israeli = {for (final t in _israeli) t.number};
    setState(() {
      _extra
        ..clear()
        ..addAll([
          for (final team in picked.teams)
            if (!israeli.contains(team.number))
              TeamInfo.fromTba(
                number: team.number,
                name: team.name.isEmpty ? 'Team ${team.number}' : team.name,
                logoUrl: team.logoUrl,
              ),
        ]);
      _event = picked.event;
      _eventTeams = {for (final t in picked.teams) t.number};
      _selected
        ..clear()
        ..addAll(_eventTeams);
      _manual.clear();
      _search.clear();
      if (_name.text.trim().isEmpty) _name.text = picked.event.name;
    });
    final count = picked.teams.length;
    final name = picked.event.name;
    _warn(LocaleService.instance.isHebrew
        ? 'נבחרו $count קבוצות מ\u2068$name\u2069.'
        : '$count teams from $name selected.');
  }

  /// "Choose other teams": back to the Israeli list with nothing chosen;
  /// the event's teams leave the list.
  void _dropEvent() {
    final event = _event;
    setState(() {
      _event = null;
      _eventTeams = const {};
      _extra.clear();
      _selected.clear();
      _search.clear();
      if (event != null && _name.text.trim() == event.name) _name.clear();
    });
  }

  /// The teams in the list: the chosen event's, or all.
  List<TeamInfo> get _listed => _event == null
      ? _teams
      : [for (final t in _teams) if (_eventTeams.contains(t.number)) t];

  List<TeamInfo> get _shown {
    final query = _search.text.trim().toLowerCase();
    final listed = _listed;
    if (query.isEmpty) return listed;
    return listed
        .where((team) =>
            '${team.number}'.contains(query) ||
            team.name.toLowerCase().contains(query))
        .toList();
  }

  /// Teams ticked in the list plus (only when the list could not be loaded)
  /// the typed numbers.
  Set<int> get _chosenNumbers {
    final numbers = {..._selected};
    for (final part in _manual.text.split(RegExp(r'[,\s]+'))) {
      final number = int.tryParse(part);
      if (number != null && number > 0) numbers.add(number);
    }
    return numbers;
  }

  void _warn(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _create() {
    final id = _id.text.trim();
    final name = _name.text.trim();
    if (id.isEmpty || name.isEmpty) {
      _warn('Enter a competition ID and name.');
      return;
    }
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(id)) {
      _warn('The ID can only contain letters, numbers, - and _ (no spaces).');
      return;
    }
    if (!_editing &&
        widget.existingIds.any((e) => e.toLowerCase() == id.toLowerCase())) {
      _warn('A competition with this ID already exists.');
      return;
    }
    final numbers = _chosenNumbers.toList()..sort();
    if (numbers.length < QualsGenerator.minTeams) {
      _warn('A competition needs at least ${QualsGenerator.minTeams} teams '
          '(${numbers.length} chosen).');
      return;
    }
    final byNumber = {
      for (final team in widget.initial?.teams ?? const <TeamInfo>[])
        team.number: team,
      for (final team in _teams) team.number: team,
    };
    Navigator.of(context).pop(NewCompetition(
      id: id,
      name: name,
      teams: [
        for (final number in numbers)
          byNumber[number] ?? TeamInfo.unlisted(number),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final count = _chosenNumbers.length;
    return Scaffold(
      appBar: AppBar(
        title: ElysiumAppBarTitle(
          _editing ? 'Edit competition' : 'Create competition',
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              children: [
                TextField(
                  controller: _id,
                  enabled: !_editing,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: LocaleService.instance.text('Competition ID'),
                    hintMaxLines: 3,
                    hintText: 'e.g. 2027isr_practice',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: LocaleService.instance.text('Competition name'),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(child: _teamSection(shown)),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _create,
                  icon: Icon(
                    _editing ? Icons.save_rounded : Icons.add_business_rounded,
                  ),
                  label: Text(
                    count < QualsGenerator.minTeams
                        ? 'Choose at least ${QualsGenerator.minTeams} teams '
                            '($count chosen)'
                        : _editing
                            ? 'Save changes ($count teams)'
                            : 'Create competition ($count teams, '
                                '${QualsGenerator.matchCount(count)} quals)',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _teamSection(List<TeamInfo> shown) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_teams.isEmpty) {
      // The team list could not be loaded (offline and nothing cached).
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _tbaButton(),
          const SizedBox(height: 16),
          const Text(
            'Could not load the Israeli teams. Type the team numbers instead.',
            style: TextStyle(color: Elysium.warning),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _manual,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: LocaleService.instance.text('Existing team numbers'),
              hintMaxLines: 3,
              hintText: '1937,1690,1574',
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () {
              setState(() => _loading = true);
              _loadTeams();
            },
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Refresh'),
          ),
        ],
      );
    }
    final event = _event;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: event == null
              ? _tbaButton()
              : Row(
                  children: [
                    Expanded(
                      child: material.Text(
                        LocaleService.instance.isHebrew
                            ? 'הקבוצות של \u2068${event.name}\u2069'
                            : 'Teams of ${event.name}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: _dropEvent,
                      child: const Text('Choose other teams'),
                    ),
                  ],
                ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintMaxLines: 3,
              hintText:
                  LocaleService.instance.text('Search team number or name'),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${_selected.length} of ${_listed.length} teams selected',
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, color: Elysium.muted),
                ),
              ),
              TextButton(
                onPressed: shown.isEmpty
                    ? null
                    : () => setState(
                        () => _selected.addAll(shown.map((t) => t.number))),
                child: const Text('Select all'),
              ),
              TextButton(
                onPressed:
                    _selected.isEmpty ? null : () => setState(_selected.clear),
                child: const Text('Clear'),
              ),
            ],
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? const Center(
                  child: Text('No team found.',
                      style: TextStyle(color: Elysium.muted)),
                )
              : ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, index) {
                    final team = shown[index];
                    return CheckboxListTile(
                      value: _selected.contains(team.number),
                      onChanged: (checked) => setState(() {
                        if (checked == true) {
                          _selected.add(team.number);
                        } else {
                          _selected.remove(team.number);
                        }
                      }),
                      controlAffinity: ListTileControlAffinity.trailing,
                      secondary: TeamLogo(team: team, size: 40),
                      title: material.Text(
                        '${team.number}  ${team.name}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _tbaButton() => SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: _fromTbaEvent,
          icon: const Icon(Icons.public_rounded),
          label: const Text('Teams from a TBA event'),
        ),
      );
}
