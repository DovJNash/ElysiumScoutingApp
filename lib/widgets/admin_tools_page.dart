import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/locale_service.dart';
import '../services/network_service.dart';
import '../theme/elysium_theme.dart';
import 'english_name_page.dart';
import 'form_editor.dart';
import 'localized_text.dart';
import 'password_codes_page.dart';
import 'coordinators_page.dart';
import 'shared_scouting_page.dart';

/// Admin tools (V2.2.1): approve new teams, and the forms of every team.
class AdminToolsPage extends StatefulWidget {
  const AdminToolsPage({super.key});

  @override
  State<AdminToolsPage> createState() => _AdminToolsPageState();
}

class _AdminToolsPageState extends State<AdminToolsPage> {
  List<TeamRequest>? _requests;
  bool _busy = false;
  String? _error;

  String t(String text) => LocaleService.instance.text(text);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final requests = await NetworkService.instance.teamRequests();
      if (mounted) setState(() => _requests = requests);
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

  static String _date(DateTime? at) {
    if (at == null) return '';
    final d = at.toLocal();
    return '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final requests = _requests;
    return Scaffold(
      appBar: TopBar(title: const Text('Admin tools')),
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
                    title: material.Text(
                        '\u2068${r.teamNumber}\u2069 ${r.teamName}'),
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
            const SectionTitle('Scouting forms'),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const FormEditorPage()),
                ),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                child: const Text('Edit the forms of every team'),
              ),
            ),
            const SizedBox(height: 24),
            const SectionTitle('Forgotten passwords'),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const PasswordCodesPage(admin: true)),
                ),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                child: const Text('Create a Password Recovery Code'),
              ),
            ),
            const SizedBox(height: 24),
            const SectionTitle('Names in English'),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const AccountNamesPage()),
                ),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                child: const Text('Accounts with a Hebrew name'),
              ),
            ),
            const SizedBox(height: 24),
            const SectionTitle('Shared assignments'),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                      builder: (_) => const CoordinatorsPage()),
                ),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                child: const Text('Who makes the plan of an event'),
              ),
            ),
            const PrivateTeamsSection(),
            const PrivateTeamsSection(ftc: true),
          ],
        ),
      ),
    );
  }
}
