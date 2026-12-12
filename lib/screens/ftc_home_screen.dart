import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import 'dart:async';

import 'package:image_picker/image_picker.dart';

import '../models/user_model.dart';
import '../services/ftc_logo_service.dart';
import '../services/app_settings_service.dart';
import '../services/auth_service.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import '../widgets/ftc_team_badge.dart';
import '../widgets/localized_text.dart';
import '../widgets/profile_page.dart';

/// FTC home (V2.0): FTC scouting is coming soon. Shows the account and the
/// forms that are on their way.
class FtcHomeScreen extends StatefulWidget {
  const FtcHomeScreen({super.key});

  static const upcomingForms = [
    'Match scouting',
    'Pit scouting',
    'Super Scouting',
  ];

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
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    if (user == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final muted = Elysium.mutedOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final roleColor = user.role == UserRole.leader
        ? Elysium.btjRed
        : (dark ? Elysium.ftcDarkPrimary : Elysium.ftcOrange);
    final t = LocaleService.instance.text;

    return Scaffold(
      appBar: AppBar(
        title: const FtcLogo(size: 28, onDark: true),
        actions: const [_AccountButton(), SizedBox(width: 4)],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
            children: [
              Text(
                'Coming soon',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'FTC scouting is on its way.',
                style: TextStyle(fontSize: 15, color: muted),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  FtcTeamBadge(teamNumber: user.teamNumber, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: material.Text.rich(
                      TextSpan(
                        style: TextStyle(fontSize: 15, color: muted),
                        children: [
                          TextSpan(text: '${t('Your account')}: '),
                          TextSpan(
                            text: t(user.role),
                            style: TextStyle(
                              color: roleColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(
                            text: ', ${t('team')} ⁨${user.teamNumber} '
                                '${user.teamName}⁩',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                user.role == UserRole.leader
                    ? 'When the forms are ready, Leaders will run the '
                        "team's scouting from here."
                    : 'When the forms are ready, they will be filled in here.',
                style: TextStyle(fontSize: 15, color: muted),
              ),
              const SizedBox(height: 26),
              const _SectionHeading('Upcoming forms'),
              const SizedBox(height: 10),
              for (final form in FtcHomeScreen.upcomingForms) ...[
                ElysiumCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          form,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const ComingSoonTag(),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A section title with the BTJ red mark at its start.
class _SectionHeading extends StatelessWidget {
  final String title;
  const _SectionHeading(this.title);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsetsDirectional.only(start: 8),
        decoration: const BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(color: Elysium.btjRed, width: 3),
          ),
        ),
        child: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      );
}

/// "Coming soon" in BTJ red.
class ComingSoonTag extends StatelessWidget {
  const ComingSoonTag({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF3A1214) : Elysium.btjRedSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        'Coming soon',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: dark ? const Color(0xFFFF6B72) : Elysium.btjRedText,
        ),
      ),
    );
  }
}

class _AccountButton extends StatelessWidget {
  const _AccountButton();

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final name = user?.name.trim() ?? '';
    return IconButton(
      tooltip: LocaleService.instance.text('Account and settings'),
      onPressed: () => _showAccountSheet(context),
      icon: CircleAvatar(
        radius: 15,
        backgroundColor: Colors.white,
        child: material.Text(
          name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          style: const TextStyle(
            color: Elysium.ftcOrange,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// The FTC account menu: profile (name, password, delete, Google), theme,
/// language and log out.
Future<void> _showAccountSheet(BuildContext context) {
  final user = AuthService.instance.currentUser;
  if (user == null) return Future.value();
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => ListenableBuilder(
      listenable: Listenable.merge([
        AppSettingsService.instance,
        LocaleService.instance,
      ]),
      builder: (sheet, _) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: material.Text(
                user.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: material.Text(
                '${LocaleService.instance.text(user.role)} · FTC '
                '⁨${user.teamNumber} ${user.teamName}⁩',
              ),
            ),
            const Divider(),
            ListTile(
              title: const Text('Change name or password'),
              subtitle: const Text('Also: Google sign-in, delete account'),
              onTap: () {
                Navigator.of(sheet).pop();
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ProfilePage()),
                );
              },
            ),
            if (user.role == UserRole.leader) ...[
              ListTile(
                leading: FtcTeamBadge(teamNumber: user.teamNumber, size: 36),
                title: const Text('Team logo'),
                subtitle: const Text('Shown for your team in the FTC app'),
                onTap: () {
                  Navigator.of(sheet).pop();
                  unawaited(_changeTeamLogo(context));
                },
              ),
            ],
            const Divider(),
            SwitchListTile(
              title: const Text('Dark mode'),
              value: AppSettingsService.instance.isDarkMode,
              onChanged: AppSettingsService.instance.setDarkMode,
            ),
            ListTile(
              title: const Text('Language'),
              trailing: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'he', label: material.Text('עברית')),
                  ButtonSegment(value: 'en', label: material.Text('English')),
                ],
                selected: {LocaleService.instance.locale.languageCode},
                onSelectionChanged: (s) =>
                    LocaleService.instance.setLocale(Locale(s.first)),
              ),
            ),
            const Divider(),
            ListTile(
              title: const Text(
                'Log out',
                style: TextStyle(color: Elysium.danger),
              ),
              onTap: () async {
                Navigator.of(sheet).pop();
                await AuthService.instance.logout();
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: material.Text(
                '${LocaleService.instance.text('Version')} '
                '⁦${Elysium.version}⁩',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: Elysium.mutedOf(sheet),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Leader: pick an image for the team logo, or remove the logo.
Future<void> _changeTeamLogo(BuildContext context) async {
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
