import 'package:flutter/material.dart' hide Text;

import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart' show confirmDialog;
import 'localized_text.dart';
import 'shared_scouting_page.dart' show chooseSharing;

/// What a team that shares gives to other teams, what stays with it, and
/// what is saved on this device (V2.2.1). A Leader can stop sharing here
/// (V3.2).
class WhatIsSharedPage extends StatelessWidget {
  const WhatIsSharedPage({super.key});

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 8);
    return Scaffold(
      appBar: TopBar(title: const Text('What is shared')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionTitle('What other teams get'),
          const Text(
            'The answers of your match forms at an event, marked only with '
            'your team number. No names are shared.',
          ),
          gap,
          const Text(
            'Only teams that sent 4 match forms at that event get the '
            'forms of all teams there.',
          ),
          gap,
          const Text(
              'The robot picture from Pit Scouting is seen by the teams that share.'),
          const SizedBox(height: 16),
          const SectionTitle('What stays with your team'),
          const Text(
            'Super Scouting, the answers of Pit Scouting, the names of your '
            'scouts and your team\'s assignments.',
          ),
          const SizedBox(height: 16),
          const SectionTitle('On this device'),
          const Text(
            'Saved on this phone or computer: your team\'s forms, the forms '
            'of other teams that you may see, and forms of yours that are '
            'not finished or not sent yet.',
          ),
          gap,
          const Text('They are saved so the app also works without internet.'),
          gap,
          const Text(
            'Logging out removes the forms of other teams from this device.',
          ),
          gap,
          const Text(
            'Your team\'s forms stay here. Forms you did not finish or that '
            'were not sent yet also stay, and wait until you sign in again '
            'with the same account.',
          ),
          if (AuthService.instance.currentUser?.role == UserRole.leader) ...[
            const SizedBox(height: 24),
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: _StopButton(),
            ),
          ],
        ],
      ),
    );
  }
}

class _StopButton extends StatefulWidget {
  const _StopButton();

  @override
  State<_StopButton> createState() => _StopButtonState();
}

class _StopButtonState extends State<_StopButton> {
  bool _busy = false;

  Future<void> _stop() async {
    final sure = await confirmDialog(
      context,
      title: 'Stop shared scouting?',
      message: 'Nothing of your team goes to other teams anymore, and '
          'everything about shared scouting leaves the app for the whole team.',
      confirmLabel: 'Stop',
    );
    if (!sure || !mounted) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final error = await chooseSharing(false);
    if (error != null) {
      if (mounted) setState(() => _busy = false);
      messenger.showSnackBar(SnackBar(content: Text(error)));
    } else if (mounted) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: _busy ? null : _stop,
        child: const Text('Stop shared scouting'),
      );
}
