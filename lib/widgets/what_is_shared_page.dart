import 'package:flutter/material.dart' hide Text;

import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// What the shared scouting network shares with other teams, and what
/// stays with the team (V2.2.1 beta).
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
            'Only teams that sent 10 match forms at that event get the '
            'forms of all teams there.',
          ),
          SizedBox(height: 16),
          SectionTitle('What stays with your team'),
          Text(
            'Super Scouting, pit scouting, the names of your scouts and your '
            'team\'s assignments.',
          ),
          SizedBox(height: 16),
          SectionTitle('Coordinators and admins'),
          Text(
            'Coordinators are Leaders that an admin names for one event. '
            'They see the names of the scouts the teams gave to the shared '
            'plan, and their assignments at that event.',
          ),
          gap,
          Text('Admins approve new teams and name the coordinators.'),
          SizedBox(height: 16),
          SectionTitle('Scouts are minors'),
          Text('Use a first name or a nickname for each account.'),
          SizedBox(height: 16),
          SectionTitle('On this device'),
          Text(
            'The forms of all teams are saved on the device so they work '
            'without internet. They are removed when you log out.',
          ),
        ],
      ),
    );
  }
}
