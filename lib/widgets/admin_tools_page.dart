import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/current_event.dart';
import '../services/locale_service.dart';
import '../services/network_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Admin tools (V2.2.1 beta): approve new teams and name the coordinators
/// of the current event.
class AdminToolsPage extends StatefulWidget {
  const AdminToolsPage({super.key});

  @override
  State<AdminToolsPage> createState() => _AdminToolsPageState();
}

class _AdminToolsPageState extends State<AdminToolsPage> {
  List<TeamRequest>? _requests;
  List<PoolScout>? _coordinators;
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  String? get _event => CurrentEvent.instance.competition?.id;
  String t(String text) => LocaleService.instance.text(text);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final requests = await NetworkService.instance.teamRequests();
      final event = _event;
      final coordinators = event == null
          ? null
          : await NetworkService.instance.coordinators(event);
      if (!mounted) return;
      setState(() {
        _requests = requests;
        _coordinators = coordinators;
      });
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    }
  }

  Future<bool> _confirm(String title) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: material.Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Yes'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(TeamRequest r, bool approve) async {
    final title =
        (approve ? t('Approve team {team}?') : t('Decline team {team}?'))
            .replaceAll('{team}', '${r.teamNumber}');
    if (!await _confirm(title)) return;
    await _run(() =>
        NetworkService.instance.decideTeamRequest(r.id, approve: approve));
  }

  Future<void> _removeCoordinator(PoolScout c) async {
    final event = _event;
    if (event == null) return;
    final title =
        t('Remove {name} as a coordinator?').replaceAll('{name}', c.name);
    if (!await _confirm(title)) return;
    await _run(() =>
        NetworkService.instance.setCoordinator(event, c.name, add: false));
  }

  Future<void> _addCoordinator() async {
    final event = _event;
    final name = _name.text.trim();
    if (event == null || name.isEmpty) return;
    await _run(() async {
      await NetworkService.instance.setCoordinator(event, name, add: true);
      _name.clear();
    });
  }

  static String _date(DateTime? at) {
    if (at == null) return '';
    final d = at.toLocal();
    return '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final requests = _requests;
    final event = CurrentEvent.instance.competition;
    return Scaffold(
      appBar: AppBar(title: const Text('Admin tools')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_error != null) ...[
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 12),
            ],
            const SectionTitle('Teams waiting'),
            if (requests == null && _error == null)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (requests == null || requests.isEmpty)
              Text('No teams are waiting.', style: muted)
            else
              for (final r in requests)
                Card(
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  child: ListTile(
                    title: material.Text('\u2068${r.teamNumber}\u2069 ${r.teamName}'),
                    subtitle: material.Text(
                        '${t('Asked by')} ${r.contactName} · ${_date(r.createdAt)}'),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        TextButton(
                          onPressed: _busy ? null : () => _decide(r, false),
                          child: const Text('Decline'),
                        ),
                        FilledButton(
                          onPressed: _busy ? null : () => _decide(r, true),
                          child: const Text('Approve'),
                        ),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: 24),
            const SectionTitle('Event coordinators'),
            if (event == null)
              Text('Choose an event first.', style: muted)
            else ...[
              material.Text(event.name, style: muted),
              const SizedBox(height: 6),
              if ((_coordinators ?? const []).isEmpty)
                Text('No coordinators yet.', style: muted)
              else
                for (final c in _coordinators!)
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    child: ListTile(
                      dense: true,
                      title: material.Text(c.name),
                      subtitle: material.Text('${t('Team')} \u2068${c.team}\u2069'),
                      trailing: IconButton(
                        tooltip: t('Remove'),
                        onPressed: _busy ? null : () => _removeCoordinator(c),
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _name,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _busy ? null : _addCoordinator(),
                      decoration: InputDecoration(
                        labelText: t('Account name of a Leader'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _busy ? null : _addCoordinator,
                    child: const Text('Add'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
