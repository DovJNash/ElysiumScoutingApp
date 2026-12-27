import 'package:flutter/material.dart' hide Text;

import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// What the shared scouting network shares with other teams, and what
/// stays with the team (V2.2.1), and what is saved on this device.
class WhatIsSharedPage extends StatelessWidget {
  const WhatIsSharedPage({super.key});

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 8);
    return Scaffold(
      appBar: AppBar(title: const Text('What is shared')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          SectionTitle('What other teams get'),
          Text(
            'The answers of your match forms at an event, marked only with '
            'your team number. No names are shared.',
          ),
          gap,
          Text(
            'Only teams that sent 4 match forms at that event get the '
            'forms of all teams there.',
          ),
          gap,
          Text('The robot picture from Pit Scouting is seen by all teams.'),
          SizedBox(height: 16),
          SectionTitle('What stays with your team'),
          Text(
            'Super Scouting, the answers of Pit Scouting, the names of your '
            'scouts and your team\'s assignments.',
          ),
          SizedBox(height: 16),
          SectionTitle('On this device'),
          Text(
            'Saved on this phone or computer: your team\'s forms, the forms '
            'of other teams that you may see, and forms of yours that are '
            'not finished or not sent yet.',
          ),
          gap,
          Text('They are saved so the app also works without internet.'),
          gap,
          Text(
            'Logging out removes the forms of other teams from this device.',
          ),
          gap,
          Text(
            'Your team\'s forms stay here. Forms you did not finish or that '
            'were not sent yet also stay, and wait until you sign in again '
            'with the same account.',
          ),
        ],
      ),
    );
  }
}
