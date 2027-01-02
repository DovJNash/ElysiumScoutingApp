import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/team_model.dart';
import '../services/english_only.dart';
import '../services/locale_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// The teams of one TBA event, picked in [TbaEventPickerPage].
class TbaEventTeams {
  final TbaEvent event;
  final List<TbaTeam> teams;
  const TbaEventTeams(this.event, this.teams);
}

/// "Select event": every event on The Blue Alliance of a season the app has
/// a form for, anywhere in the world. Tapping one pops with its teams.
class TbaEventPickerPage extends StatefulWidget {
  const TbaEventPickerPage({super.key});

  @override
  State<TbaEventPickerPage> createState() => _TbaEventPickerPageState();
}

class _TbaEventPickerPageState extends State<TbaEventPickerPage> {
  final _search = TextEditingController();
  int _year = CompetitionRepository.seasons.last;
  List<TbaEvent> _events = const [];
  bool _loading = true;
  String? _error;

  /// The event whose teams are loading.
  String? _opening;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final year = _year;
    try {
      final events = await TbaService.instance.eventsOfYear(year);
      if (!mounted || year != _year) return;
      setState(() {
        _events = events;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || year != _year) return;
      setState(() {
        _events = const [];
        _loading = false;
        _error = 'Could not load the events. Check the internet connection '
            'and try again.';
      });
    }
  }

  List<TbaEvent> get _shown {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return _events;
    return _events
        .where((e) =>
            e.name.toLowerCase().contains(query) ||
            e.key.toLowerCase().contains(query) ||
            e.city.toLowerCase().contains(query) ||
            e.country.toLowerCase().contains(query))
        .toList();
  }

  Future<void> _open(TbaEvent event) async {
    if (_opening != null) return;
    setState(() => _opening = event.key);
    String? problem;
    try {
      final teams = await TbaService.instance.teamsAtEvent(event.key);
      if (!mounted) return;
      if (teams.isNotEmpty) {
        Navigator.of(context).pop(TbaEventTeams(event, teams));
        return;
      }
      problem = 'This event has no teams on The Blue Alliance yet.';
    } catch (_) {
      problem = 'Could not load the teams of this event.';
    }
    if (!mounted) return;
    setState(() => _opening = null);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(problem)));
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final muted = Elysium.mutedOf(context);
    return Scaffold(
      appBar: TopBar(
        title: const ElysiumAppBarTitle('Select event'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                if (CompetitionRepository.seasons.length > 1) ...[
                  DropdownButton<int>(
                    value: _year,
                    items: [
                      for (final y in CompetitionRepository.seasons.reversed)
                        DropdownMenuItem(value: y, child: material.Text('$y')),
                    ],
                    onChanged: (y) {
                      if (y == null || y == _year) return;
                      setState(() => _year = y);
                      _load();
                    },
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: TextField(
                    inputFormatters: const [EnglishOnly()],
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: LocaleService.instance
                          .text('Search event name, city or key'),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: _list(shown, muted)),
        ],
      ),
    );
  }

  Widget _list(List<TbaEvent> shown, Color muted) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    if (shown.isEmpty) {
      return Center(
        child: Text('No event found.', style: TextStyle(color: muted)),
      );
    }
    return ListView.builder(
      itemCount: shown.length,
      itemBuilder: (context, index) {
        final event = shown[index];
        final place = [event.city, event.country]
            .where((p) => p.trim().isNotEmpty)
            .join(', ');
        return ListTile(
          enabled: _opening == null,
          title: material.Text(
            event.name,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: material.Text(
            [event.key, place, event.startDate]
                .where((p) => p.isNotEmpty)
                .inLine(),
            textDirection: TextDirection.ltr,
          ),
          trailing: _opening == event.key
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.chevron_right_rounded),
          onTap: () => _open(event),
        );
      },
    );
  }
}
