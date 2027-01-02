import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import 'package:flutter/services.dart';

import '../models/user_model.dart';
import '../services/account_names.dart';
import '../services/auth_service.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/network_service.dart';
import '../services/password_code_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// "Team 1937 · FRC · Leader", or null when the team is not known.
String? accountLine(AccountInfo a) => a.teamNumber == null
    ? null
    : [
        '${LocaleService.instance.text('Team')} \u2068${a.teamNumber}\u2069',
        a.program == Program.ftc ? 'FTC' : 'FRC',
        if (a.role != null) LocaleService.instance.text(a.role!),
      ].inLine();

/// Creates a Password Recovery Code for somebody who forgot the password
/// (V3.1): a Leader for the team, an admin for anybody (V3.2).
class PasswordCodesPage extends StatefulWidget {
  final bool admin;

  const PasswordCodesPage({super.key, this.admin = false});

  @override
  State<PasswordCodesPage> createState() => _PasswordCodesPageState();
}

class _PasswordCodesPageState extends State<PasswordCodesPage> {
  List<AccountInfo>? _people;
  String? _error;
  bool _busy = false;
  String _query = '';

  String t(String text) => LocaleService.instance.text(text);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final people = widget.admin ? await _everybody() : await _team();
      if (mounted) setState(() => _people = people);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    }
  }

  /// Not the admin's own account: whoever is signed in has the password.
  Future<List<AccountInfo>> _everybody() async {
    final me = AuthService.instance.currentUser?.id;
    return [
      for (final a in await AccountNames.instance.all())
        if (a.id != me) a,
    ];
  }

  List<AccountInfo> get _found {
    final query = _query.trim().toLowerCase();
    return [
      for (final p in _people ?? const <AccountInfo>[])
        if (query.isEmpty ||
            p.name.toLowerCase().contains(query) ||
            '${p.teamNumber ?? ''}'.contains(query))
          p,
    ];
  }

  Future<List<AccountInfo>> _team() async {
    final ftc = AuthService.instance.currentUser?.isFtc ?? false;
    return [
      for (final m in await MatchAssignmentService.instance.loadTeamMembers())
        if (m.role != UserRole.leader)
          AccountInfo(
            id: m.id,
            name: m.name,
            program: ftc ? Program.ftc : Program.frc,
          ),
    ];
  }

  Future<void> _make(AccountInfo person) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: material.Text(
            '${t('Password Recovery Code for')} \u2068${person.name}\u2069?'),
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
            child: const Text('Create a code'),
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
          ? await service.codeForAnybody(person)
          : await service.codeForMember(person);
      if (mounted) await _show(person, code);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _show(AccountInfo person, String code) {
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

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context), height: 1.4);
    final people = _people;
    return Scaffold(
      appBar: TopBar(title: const Text('Forgotten passwords')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.admin
                ? 'Tap a name to create a Password Recovery Code.'
                : 'Tap a name to create a Password Recovery Code. An admin '
                    'creates the code for a Leader.',
            style: muted,
          ),
          const SizedBox(height: 12),
          if (widget.admin && people != null) ...[
            TextField(
              // Hebrew too: accounts can still have Hebrew names.
              onChanged: (value) => setState(() => _query = value),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: t('Search by name or team'),
                prefixIcon: const Icon(Icons.search_rounded),
              ),
            ),
            const SizedBox(height: 8),
          ],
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
          else if (people != null && _found.isEmpty)
            Text('Nobody to show here yet.', style: muted)
          else
            for (final p in _found)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: material.Text(p.name),
                subtitle: accountLine(p) == null
                    ? null
                    : material.Text(accountLine(p)!),
                enabled: !_busy,
                onTap: () => _make(p),
              ),
        ],
      ),
    );
  }
}
