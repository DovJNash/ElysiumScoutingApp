import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import 'package:image_picker/image_picker.dart';

import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/ftc_logo_service.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import '../widgets/ftc_team_badge.dart';
import '../widgets/localized_text.dart';
import 'leader_home_screen.dart';
import 'scouter_home_screen.dart';
import 'strategy_home_screen.dart';

/// FTC home (V3): the same screens as FRC, for the same three roles. Only the
/// form is another one (the BIOBUZZ match form), and there is no Super
/// Scouting and no Pit Scouting yet.
class FtcHomeScreen extends StatefulWidget {
  const FtcHomeScreen({super.key});

  @override
  State<FtcHomeScreen> createState() => _FtcHomeScreenState();
}

class _FtcHomeScreenState extends State<FtcHomeScreen> {
  @override
  void initState() {
    super.initState();
    unawaited(FtcLogoService.instance.refresh());
  }

  @override
  Widget build(BuildContext context) =>
      switch (AuthService.instance.currentUser?.role) {
        UserRole.leader => const LeaderHomeScreen(),
        UserRole.strategy => const StrategyHomeScreen(),
        _ => const ScouterShell(),
      };
}

/// Leader: pick an image for the team logo, or remove the logo.
Future<void> changeFtcTeamLogo(BuildContext context) async {
  final user = AuthService.instance.currentUser;
  if (user == null) return;
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger.showSnackBar(
        SnackBar(content: material.Text(LocaleService.instance.text(text))),
      );
  final hasLogo = FtcLogoService.instance.logoOf(user.teamNumber) != null;
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FtcTeamBadge(teamNumber: user.teamNumber, size: 72),
          ),
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('Choose an image'),
            subtitle: const Text('It is cut to a square'),
            onTap: () => Navigator.of(sheet).pop('pick'),
          ),
          if (hasLogo)
            ListTile(
              leading: const Icon(Icons.delete_outline, color: Elysium.danger),
              title: const Text(
                'Remove logo',
                style: TextStyle(color: Elysium.danger),
              ),
              onTap: () => Navigator.of(sheet).pop('remove'),
            ),
        ],
      ),
    ),
  );
  try {
    if (choice == 'remove') {
      await FtcLogoService.instance.setOwnLogo(null);
      say('Team logo removed');
    } else if (choice == 'pick') {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final png = FtcLogoService.squarePng(await file.readAsBytes());
      if (png == null) {
        say('That file is not an image.');
        return;
      }
      await FtcLogoService.instance.setOwnLogo(png);
      say('Team logo saved');
    }
  } catch (e) {
    say(e.toString().replaceFirst('Exception: ', ''));
  }
}
