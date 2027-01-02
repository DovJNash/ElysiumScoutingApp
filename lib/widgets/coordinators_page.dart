import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/team_model.dart';
import '../services/current_event.dart';
import '../services/ftc_data_service.dart';
import '../services/locale_service.dart';
import '../services/network_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import 'form_blocks.dart' show TextTabs;
import 'localized_text.dart';

/// Admins (V3.3): which Leaders make the shared plan of an event.
class CoordinatorsPage extends StatefulWidget {
  /// Other answers than the server's, for tests.
  final Future<List<TbaEvent>> Function(bool ftc)? events;
  final Future<List<Coordinator>> Function(String event, bool ftc)? load;
  final Future<void> Function(String event, String id, bool on, bool ftc)? save;
  const CoordinatorsPage({super.key, this.events, this.load, this.save});

  @override
  State<CoordinatorsPage> createState() => _CoordinatorsPageState();
}

class _CoordinatorsPageState extends State<CoordinatorsPage> {
  bool _ftc = false;
  List<TbaEvent>? _events;
  String? _event;
  List<Coordinator>? _leaders;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open(false);
  }

  Future<List<TbaEvent>> _eventsOf(bool ftc) async {
    if (widget.events case final events?) return events(ftc);
    if (ftc) {
      final data = FtcDataService.instance;
      try {
        return await data.israeliEvents();
      } catch (_) {
        return data.cachedIsraeliEvents();
      }
    }
    final data = TbaService.instance;
    final events = [
      ...await data
          .israeliEvents()
          .catchError((_) => data.cachedIsraeliEvents()),
    ];
    for (final c in await CompetitionRepository.customCompetitions()) {
      if (!events.any((e) => e.key == c.id)) {
        events.add(TbaEvent(key: c.id, name: c.name));
      }
    }
    return events;
  }

  Future<void> _open(bool ftc) async {
    setState(() {
      _ftc = ftc;
      _events = null;
      _event = null;
      _leaders = null;
      _error = null;
    });
    List<TbaEvent> events = const [];
    String? error;
    try {
      events = await _eventsOf(ftc);
    } catch (e) {
      error = NetworkService.messageOf(e);
    }
    if (!mounted || _ftc != ftc) return;
    final now = DateTime.now().toIso8601String().substring(0, 10);
    final chosen = CurrentEvent.instance.competition?.id;
    final start = events.where((e) => e.key == chosen).firstOrNull ??
        events.where((e) => e.endDate.compareTo(now) >= 0).firstOrNull ??
        events.lastOrNull;
    setState(() {
      _events = events;
      _error = error;
    });
    if (start != null) await _choose(start.key);
  }

  Future<void> _choose(String event) async {
    setState(() {
      _event = event;
      _leaders = null;
      _error = null;
    });
    final ftc = _ftc;
    try {
      final leaders = await (widget.load ??
          (event, ftc) => NetworkService.instance
              .coordinators(event, ftc: ftc))(event, ftc);
      if (mounted && _event == event && _ftc == ftc) {
        setState(() => _leaders = leaders);
      }
    } catch (e) {
      if (mounted && _event == event) {
        setState(() => _error = NetworkService.messageOf(e));
      }
    }
  }

  Future<void> _set(Coordinator leader, bool on) async {
    final event = _event!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await (widget.save ??
          (event, id, on, ftc) => NetworkService.instance.setCoordinator(
              event, id, on,
              ftc: ftc))(event, leader.id, on, _ftc);
      if (!mounted) return;
      setState(() => _leaders = [
            for (final l in _leaders ?? const <Coordinator>[])
              l.id == leader.id
                  ? (id: l.id, name: l.name, team: l.team, on: on)
                  : l,
          ]);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    final muted = TextStyle(color: Elysium.mutedOf(context), height: 1.4);
    final events = _events;
    final leaders = _leaders;
    return Scaffold(
      appBar: TopBar(title: const Text('Shared assignments')),
      body: Column(
        children: [
          TextTabs<bool>(
            tabs: const [(false, 'FRC'), (true, 'FTC')],
            selected: _ftc,
            onSelected: (v) {
              if (v != _ftc && !_busy) _open(v);
            },
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'The Leaders you turn on make the plan of this event for '
                  'the scouts of all the teams that share.',
                  style: muted,
                ),
                const SizedBox(height: 16),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(_error!,
                        style: const TextStyle(color: Elysium.danger)),
                  ),
                if (events == null)
                  const Center(child: CircularProgressIndicator())
                else if (events.isEmpty)
                  const Text('No competitions found for this season.')
                else
                  DropdownButtonFormField<String>(
                    key: ValueKey(_event),
                    initialValue: _event,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: t('Competition')),
                    items: [
                      for (final e in events)
                        DropdownMenuItem(
                          value: e.key,
                          child: material.Text(e.name,
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: _busy || _event == null
                        ? null
                        : (v) {
                            if (v != null && v != _event) _choose(v);
                          },
                  ),
                const SizedBox(height: 8),
                if (_event != null && leaders == null && _error == null)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (leaders != null && leaders.isEmpty)
                  Text('No team with a Leader shares assignments yet.',
                      style: muted),
                for (final l in leaders ?? const <Coordinator>[])
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: material.Text('\u2068${l.name}\u2069'),
                    subtitle: Text('Team ${l.team}'),
                    value: l.on,
                    onChanged: _busy ? null : (on) => _set(l, on),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
