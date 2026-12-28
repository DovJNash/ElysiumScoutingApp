import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import 'package:flutter/services.dart';

import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/network_service.dart';
import '../services/password_code_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Makes a password code for somebody who forgot the password (V3.1): a
/// Leader for the team, an admin for the Leaders.
class PasswordCodesPage extends StatefulWidget {
  final bool admin;

  const PasswordCodesPage({super.key, this.admin = false});

  @override
  State<PasswordCodesPage> createState() => _PasswordCodesPageState();
}

class _PasswordCodesPageState extends State<PasswordCodesPage> {
  List<PasswordCodePerson>? _people;
  String? _error;
  bool _busy = false;

  String t(String text) => LocaleService.instance.text(text);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final people = widget.admin
          ? await PasswordCodeService.instance.leaders()
          : await _team();
      if (mounted) setState(() => _people = people);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    }
  }

  Future<List<PasswordCodePerson>> _team() async {
    final ftc = AuthService.instance.currentUser?.isFtc ?? false;
    return [
      for (final m in await MatchAssignmentService.instance.loadTeamMembers())
        if (m.role != UserRole.leader)
          PasswordCodePerson(
            id: m.id,
            name: m.name,
            program: ftc ? Program.ftc : Program.frc,
          ),
    ];
  }

  Future<void> _make(PasswordCodePerson person) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: material.Text(
            '${t('Password code for')} \u2068${person.name}\u2069?'),
        content: const Text(
          'Give it only to that person. Whoever has the code can pick a new '
          'password for the account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Make a code'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = PasswordCodeService.instance;
      final code = widget.admin
          ? await service.codeForLeader(person)
          : await service.codeForMember(person);
      if (mounted) await _show(person, code);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _show(PasswordCodePerson person, String code) {
    // "1234 5678" is easier to read out loud.
    final shown = code.length == 8
        ? '${code.substring(0, 4)} ${code.substring(4)}'
        : code;
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: material.Text('\u2068${person.name}\u2069'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Directionality(
              textDirection: TextDirection.ltr,
              child: SelectableText(
                shown,
                style:
                    const TextStyle(fontSize: 34, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Works once, for one hour. On the login screen: '
              '"Forgot your password?"',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(ClipboardData(text: code)),
            child: const Text('Copy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  String? _teamLine(PasswordCodePerson p) => p.teamNumber == null
      ? null
      : '${t('Team')} \u2068${p.teamNumber}\u2069 · '
          '${p.program == Program.ftc ? 'FTC' : 'FRC'}';

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context), height: 1.4);
    final people = _people;
    return Scaffold(
      appBar: AppBar(title: const Text('Forgotten passwords')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.admin
                ? 'Tap a Leader to make a password code.'
                : 'Tap a name to make a password code. An admin makes the '
                    'code for a Leader.',
            style: muted,
          ),
          const SizedBox(height: 12),
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
          ],
          if (people == null && _error == null)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (people != null && people.isEmpty)
            Text('Nobody to show here yet.', style: muted)
          else
            for (final p in people ?? const <PasswordCodePerson>[])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: material.Text(p.name),
                subtitle:
                    _teamLine(p) == null ? null : material.Text(_teamLine(p)!),
                enabled: !_busy,
                onTap: () => _make(p),
              ),
        ],
      ),
    );
  }
}
