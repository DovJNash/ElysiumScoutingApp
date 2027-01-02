import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import '../models/team_model.dart';
import '../services/english_only.dart';
import '../services/locale_service.dart';
import '../services/quals_generator.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'team_picker.dart';

/// What the Leader changed in a practice competition.
class EditedCompetition {
  final String name;
  final List<TeamInfo> teams;
  const EditedCompetition({required this.name, required this.teams});
}

/// The name and the teams of a competition the team made, or of a new one
/// ([initial] without an id, see [PracticeCompetitionPage]).
/// Pops with an [EditedCompetition], or null when cancelled.
class EditCompetitionPage extends StatefulWidget {
  final CompetitionInfo initial;
  const EditCompetitionPage({super.key, required this.initial});

  @override
  State<EditCompetitionPage> createState() => _EditCompetitionPageState();
}

class _EditCompetitionPageState extends State<EditCompetitionPage> {
  final _name = TextEditingController();
  final _search = TextEditingController();
  final _manual = TextEditingController();

  /// The Israeli district teams.
  List<TeamInfo> _israeli = [];

  /// Teams of the competition from outside the Israeli list.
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

  bool _loading = true;
  late final bool _isNew = widget.initial.id.isEmpty;
  final Set<int> _selected = {};

  @override
  void initState() {
    super.initState();
    _name.text = widget.initial.name;
    _selected.addAll(widget.initial.teams.map((t) => t.number));
    _extra.addAll(widget.initial.teams);
    _loadTeams();
  }

  @override
  void dispose() {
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

  List<TeamInfo> get _shown {
    final query = _search.text.trim().toLowerCase();
    final listed = _teams;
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

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      _warn('Enter a name.');
      return;
    }
    final numbers = _chosenNumbers.toList()..sort();
    if (numbers.length < QualsGenerator.minTeams) {
      _warn('A competition needs at least ${QualsGenerator.minTeams} teams '
          '(${numbers.length} chosen).');
      return;
    }
    final byNumber = {
      for (final team in widget.initial.teams) team.number: team,
      for (final team in _teams) team.number: team,
    };
    Navigator.of(context).pop(EditedCompetition(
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
      appBar: TopBar(
        title: ElysiumAppBarTitle(
            _isNew ? 'Create competition' : 'Edit competition'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              children: [
                TextField(
                  inputFormatters: const [EnglishOnly()],
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: LocaleService.instance.text('Name'),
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
                  onPressed: _save,
                  icon: Icon(_isNew ? Icons.add_rounded : Icons.save_rounded),
                  label: Text(
                    count < QualsGenerator.minTeams
                        ? 'Choose at least ${QualsGenerator.minTeams} teams '
                            '($count chosen)'
                        : _isNew
                            ? 'Create competition ($count teams)'
                            : 'Save changes ($count teams)',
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
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: TextField(
            inputFormatters: const [EnglishOnly()],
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
                  '${_selected.length} of ${_teams.length} teams selected',
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Elysium.mutedOf(context)),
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
              ? Center(
                  child: Text('No team found.',
                      style: TextStyle(color: Elysium.mutedOf(context))),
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
}
