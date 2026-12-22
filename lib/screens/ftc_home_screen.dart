import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import 'dart:async';

import 'package:image_picker/image_picker.dart';

import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/ftc_logo_service.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import '../widgets/assignments_overview.dart';
import '../widgets/event_bar.dart';
import '../widgets/form_blocks.dart' show TextTabs;
import '../widgets/ftc_official_numbers_view.dart';
import '../widgets/ftc_team_badge.dart';
import '../widgets/localized_text.dart';
import '../widgets/role_shell.dart';

/// FTC home (V2.1): the same shell and tabs as FRC's Leader and Scouter
/// screens. The schedule, events, assignments and Leader tools work like
/// FRC's; the tabs built on the scouting forms say "Coming soon" until the
/// FTC forms are ready.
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
    final leader = AuthService.instance.currentUser?.role == UserRole.leader;
    return RoleShell(
      destinations: leader ? _leaderTabs : _scouterTabs,
    );
  }

  static Widget _schedule(BuildContext _) => WithCurrentEvent(
        builder: (_, competition) => ScheduleSection(competition: competition),
      );

  // The same tabs, in the same order, as FRC's Leader screen.
  static final _leaderTabs = [
    ShellDestination(
      icon: Icons.bar_chart_outlined,
      selectedIcon: Icons.bar_chart_rounded,
      label: 'Data',
      builder: (_) => WithCurrentEvent(
        builder: (_, competition) => FtcDataPage(eventKey: competition.id),
      ),
    ),
    ShellDestination(
      icon: Icons.sports_score_outlined,
      selectedIcon: Icons.sports_score_rounded,
      label: 'Scout',
      builder: (_) => const FtcComingSoonPage(showForms: true),
    ),
    ShellDestination(
      icon: Icons.folder_open_outlined,
      selectedIcon: Icons.folder_open_rounded,
      label: 'Forms',
      builder: (_) => const FtcComingSoonPage(
        message: 'Your team\'s submitted forms will show here.',
      ),
    ),
    ShellDestination(
      icon: Icons.leaderboard_outlined,
      selectedIcon: Icons.leaderboard_rounded,
      label: 'Scout Ratings',
      builder: (_) => const FtcComingSoonPage(
        message: 'Scouter ratings are worked out from the forms, so they '
            'will show here once the forms are ready.',
      ),
    ),
    const ShellDestination(
      icon: Icons.calendar_month_outlined,
      selectedIcon: Icons.calendar_month_rounded,
      label: 'Schedule',
      builder: _schedule,
    ),
  ];

  // The same tabs as FRC's Scouter screen.
  static final _scouterTabs = [
    ShellDestination(
      icon: Icons.sports_score_outlined,
      selectedIcon: Icons.sports_score_rounded,
      label: 'Scout',
      builder: (_) => const FtcComingSoonPage(showForms: true),
    ),
    const ShellDestination(
      icon: Icons.calendar_month_outlined,
      selectedIcon: Icons.calendar_month_rounded,
      label: 'Schedule',
      builder: _schedule,
    ),
    ShellDestination(
      icon: Icons.history_outlined,
      selectedIcon: Icons.history_rounded,
      label: 'My forms',
      eventBar: false,
      builder: (_) => const FtcComingSoonPage(
        message: 'The forms you send will show here.',
      ),
    ),
  ];
}

/// FTC's Data page (V2.2.4): the same tabs, in the same order, as FRC's
/// (match13 only knows FRC). It opens on "Official", the only one with data
/// until the FTC forms are ready.
class FtcDataPage extends StatefulWidget {
  final String eventKey;
  const FtcDataPage({super.key, required this.eventKey});

  @override
  State<FtcDataPage> createState() => _FtcDataPageState();
}

class _FtcDataPageState extends State<FtcDataPage> {
  int _view = 3;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          TextTabs<int>(
            tabs: const [
              (0, 'Scouting'),
              (1, 'Super'),
              (2, 'Pit'),
              (3, 'Official'),
            ],
            selected: _view,
            onSelected: (v) => setState(() => _view = v),
          ),
          Expanded(
            child: switch (_view) {
              0 => const FtcComingSoonPage(
                  message: 'The data from your team\'s forms will show here.',
                ),
              1 => const FtcComingSoonPage(
                  message: 'Your Super Scouting forms will show here.',
                ),
              2 => const FtcComingSoonPage(
                  message: 'Your pit scouting forms will show here.',
                ),
              _ => FtcOfficialNumbersView(
                  key: ValueKey(widget.eventKey),
                  eventKey: widget.eventKey,
                ),
            },
          ),
        ],
      );
}

/// A tab whose FTC version waits for the FTC forms: "Coming soon", what will
/// be here, and (on the Scout tab) the account and the forms on their way.
class FtcComingSoonPage extends StatelessWidget {
  final String? message;
  final bool showForms;
  const FtcComingSoonPage({super.key, this.message, this.showForms = false});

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

    return Align(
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
              message ?? 'FTC scouting is on its way.',
              style: TextStyle(fontSize: 15, color: muted),
            ),
            if (showForms) ...[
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
                            text: ', ${t('team')} \u2068${user.teamNumber} '
                                '${user.teamName}\u2069',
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
                    ? 'Until then, the event, its schedule and the '
                        "assignments already work. Members and access codes "
                        'are in Leader tools (account menu).'
                    : 'Until then, the event and its schedule already work.',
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
          ],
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
