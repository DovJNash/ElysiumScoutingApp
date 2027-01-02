import 'package:flutter/material.dart' hide Text;

import '../services/english_only.dart';
import '../services/locale_service.dart';
import '../services/network_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Asks an admin to add a team that is not on the app yet (V2.2.1 beta).
/// No account is needed.
class TeamRequestPage extends StatefulWidget {
  final int? teamNumber;
  final String? teamName;

  const TeamRequestPage({super.key, this.teamNumber, this.teamName});

  @override
  State<TeamRequestPage> createState() => _TeamRequestPageState();
}

class _TeamRequestPageState extends State<TeamRequestPage> {
  late final _number =
      TextEditingController(text: widget.teamNumber?.toString() ?? '');
  late final _name = TextEditingController(text: widget.teamName ?? '');
  final _contact = TextEditingController();
  final _leader = TextEditingController();
  final _strategy = TextEditingController();
  final _scouter = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_number, _name, _contact, _leader, _strategy, _scouter]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _send() async {
    final number = int.tryParse(_number.text.trim());
    if (number == null || number <= 0) {
      setState(() => _error = 'Enter a valid team number');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await NetworkService.instance.requestTeam(
        teamNumber: number,
        teamName: _name.text.trim(),
        contactName: _contact.text.trim(),
        leaderCode: _leader.text.trim(),
        strategyCode: _strategy.text.trim(),
        scouterCode: _scouter.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Request sent. An admin will check it.'),
      ));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _field(TextEditingController c, String label,
          {TextInputType? keyboard}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          // Codes may have other letters.
          inputFormatters: [if (!label.endsWith('code')) const EnglishOnly()],
          controller: c,
          keyboardType: keyboard,
          textInputAction: TextInputAction.next,
          decoration:
              InputDecoration(labelText: LocaleService.instance.text(label)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TopBar(title: const Text('Add your team')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'An admin checks the request. After it is approved, sign up '
            'with these codes.',
            style: TextStyle(color: Elysium.mutedOf(context)),
          ),
          const SizedBox(height: 16),
          _field(_number, 'Team number', keyboard: TextInputType.number),
          _field(_name, 'Team name'),
          _field(_contact, 'Your name'),
          _field(_leader, 'Leader code'),
          _field(_strategy, 'Strategy code'),
          _field(_scouter, 'Scouter code'),
          Text(
            'Each code needs 4 to 40 characters, with no spaces. The three '
            'codes must be different.',
            style: TextStyle(color: Elysium.mutedOf(context)),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _sending ? null : _send,
            child: Text(_sending ? 'Sending...' : 'Send the request'),
          ),
        ],
      ),
    );
  }
}
