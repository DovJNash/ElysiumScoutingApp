import 'dart:math' show max;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import 'dart:async';

import '../models/user_model.dart';
import '../screens/ftc_home_screen.dart' show changeFtcTeamLogo;
import '../services/app_navigation.dart';
import '../services/auth_service.dart';
import '../services/form_settings_service.dart';
import '../services/current_event.dart';
import '../services/schedule_service.dart';
import '../services/data_repository.dart';
import '../services/locale_service.dart';
import '../services/match_reminder_service.dart';
import '../services/network_service.dart';
import '../services/update_service.dart';
import '../theme/elysium_theme.dart';
import 'admin_tools_page.dart';
import 'app_back.dart';
import 'entry_detail_dialog.dart';
import 'event_bar.dart';
import 'ftc_team_badge.dart';
import 'leader_operations_page.dart';
import 'localized_text.dart';
import 'my_submissions_sheet.dart';
import 'profile_page.dart';
import 'sync_status_badge.dart';
import 'top_bar_buttons.dart';

/// One section of a role's home (a bottom navigation item).
class ShellDestination {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final WidgetBuilder builder;

  /// The page is about the event: its name is in the header.
  final bool eventBar;

  const ShellDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.builder,
    this.eventBar = true,
  });
}

/// The home of every role: a top bar with the event, the page, and the
/// sections at the bottom of a phone or at the side of a laptop (V2.3; FTC
/// too since V3). Pages stay alive when switching, and while a form is open the
/// navigation hides so the form gets the whole screen.
class RoleShell extends StatefulWidget {
  final List<ShellDestination> destinations;
  const RoleShell({super.key, required this.destinations});

  @override
  State<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends State<RoleShell> {
  /// From this width the sections are at the side.
  static const _sideWidth = 840.0;

  /// The open section, by its name: a section can come or go (V3.2).
  late String _open = widget.destinations.first.label;
  late final Set<String> _visited = {_open};

  int get _index =>
      max(0, widget.destinations.indexWhere((d) => d.label == _open));

  @override
  void initState() {
    super.initState();
    AppNavigation.sectionRequest.addListener(_onSectionRequest);
    // A notification that opened the app asked for a section already.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onSectionRequest());
    AppBack.instance.addListener(_refresh);
    FormFocus.instance.addListener(_refresh);
    MatchReminderService.instance.addListener(_maybeRemind);
    MatchReminderService.instance.start();
    ScheduleService.instance.watch(() => CurrentEvent.instance.competition?.id);
    UpdateService.instance.addListener(_offerUpdate);
    UpdateService.instance.check(quiet: true);
    FormSettingsService.instance.load();
    // Admin tools appear in the account menu once the server says so.
    NetworkService.instance.refreshAdmin();
    if (AuthService.instance.currentUser?.role != UserRole.leader) {
      CurrentEvent.instance.pickFromAssignments();
    }
  }

  @override
  void dispose() {
    AppNavigation.sectionRequest.removeListener(_onSectionRequest);
    AppBack.instance.removeListener(_refresh);
    FormFocus.instance.removeListener(_refresh);
    MatchReminderService.instance.removeListener(_maybeRemind);
    UpdateService.instance.removeListener(_offerUpdate);
    // Logged out (or another role screen takes over and starts it again).
    MatchReminderService.instance.stop();
    super.dispose();
  }

  /// The home screen opens a section (V2.3).
  void _onSectionRequest() {
    final label = AppNavigation.sectionRequest.value;
    if (label == null || !mounted) return;
    AppNavigation.sectionRequest.value = null;
    final i = widget.destinations.indexWhere((d) => d.label == label);
    if (i >= 0 && i != _index) _select(i);
  }

  /// What was already asked in this run: the update of a version, and its
  /// installation after the download.
  static final Set<String> _updateAsked = {};
  bool _askingUpdate = false;

  /// Once per app start: if a newer version is out, offer it. Once more when
  /// it is downloaded, but never in the middle of a form.
  Future<void> _offerUpdate() async {
    final u = UpdateService.instance;
    final ready = u.state == UpdateState.ready;
    if (!mounted || _askingUpdate || FormFocus.instance.active) return;
    if (!u.canInstall || !(ready || u.state == UpdateState.available)) return;
    final version = u.latest!.version;
    if (!_updateAsked.add(ready ? 'install $version' : version)) return;
    _askingUpdate = true;
    final t = LocaleService.instance.text;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.system_update_rounded),
        title: ready
            ? material.Text(
                t('Version {version} is downloaded')
                    .replaceFirst('{version}', '\u2066$version\u2069'),
              )
            : const Text('A new version is available'),
        content: material.Text(
          ready
              ? '${t('You have')} \u2066${UpdateService.currentVersion}\u2069'
              : '${t('Version')} \u2066$version\u2069 · '
                  '${t('You have')} \u2066${UpdateService.currentVersion}\u2069',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(ready ? 'Install now' : 'Update now'),
          ),
        ],
      ),
    );
    _askingUpdate = false;
    if (yes != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!ready && u.platform != UpdatePlatform.web) {
      messenger.showSnackBar(
        SnackBar(
          content: material.Text(
            t('Downloading. You can go on using the app.'),
          ),
        ),
      );
    }
    final error = await (ready ? u.install() : u.download());
    if (error != null) {
      messenger.showSnackBar(SnackBar(content: material.Text(t(error))));
    }
  }

  bool _reminding = false;

  /// A match assigned to this account is starting: ask to scout it (not in
  /// the middle of another form; the reminder waits until it is closed).
  Future<void> _maybeRemind() async {
    final reminder = MatchReminderService.instance.due;
    if (!mounted || _reminding || reminder == null) return;
    if (FormFocus.instance.active) return;
    _reminding = true;
    final t = LocaleService.instance.text;
    final a = reminder.assignment;
    final when = reminder.startsAt == null
        ? ''
        : ' ${t('at')} ${MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(reminder.startsAt!),
            alwaysUse24HourFormat: true,
          )}';
    final start = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: Icon(
          Icons.notifications_active_rounded,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: const Text('Your match is starting'),
        content: material.Text(
          '${t(reminder.matchTitle)}$when'
          '${a.hasTeam ? '\n${t('Your robot')}: ${a.teamNumber}' : ''}'
          '${a.isSuper ? '\n${t('Super Scouting')}' : ''}',
          style: const TextStyle(fontSize: 16),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Start scouting'),
          ),
        ],
      ),
    );
    _reminding = false;
    MatchReminderService.instance.dismiss(reminder);
    if (start != true || !mounted) return;
    final scout = widget.destinations.indexWhere((d) => d.label == 'Scout');
    if (scout >= 0 && scout != _index) _select(scout);
    AppNavigation.scoutRequest.value = a;
  }

  final _contentKey = GlobalKey();

  void _refresh() {
    if (mounted) setState(() {});
    // A form was closed: a waiting reminder can be shown now.
    if (!FormFocus.instance.active) {
      _maybeRemind();
      _offerUpdate();
    }
  }

  void _select(int index) {
    if (index == _index) {
      // Tapping the open section again goes back to its start.
      AppNavigation.homeRequests.value++;
      return;
    }
    setState(() {
      _open = widget.destinations[index].label;
      _visited.add(_open);
    });
  }

  @override
  Widget build(BuildContext context) {
    final focus = FormFocus.instance.active;
    final ftc = AuthService.instance.currentUser?.isFtc ?? false;
    final destination = widget.destinations[_index];
    final showNav = widget.destinations.length > 1 && !focus;
    final side = MediaQuery.sizeOf(context).width >= _sideWidth;

    final pages = IndexedStack(
      index: _index,
      children: [
        for (final (i, d) in widget.destinations.indexed)
          TickerMode(
            // The page stays alive when a section comes or goes before it.
            key: ValueKey(('section', d.label)),
            enabled: i == _index,
            child: i == _index || _visited.contains(d.label)
                ? Builder(builder: d.builder)
                : const SizedBox.shrink(),
          ),
      ],
    );

    final content = Column(
      children: [
        Expanded(child: pages),
      ],
    );

    return PopScope(
      canPop: _index == 0 && !AppBack.instance.wantsBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (AppBack.instance.handle()) return;
        if (_index != 0) _select(0);
      },
      child: Scaffold(
        // The live match screen has a top of its own.
        appBar: FormFocus.instance.fullScreen
            ? null
            : TopBar(
                toolbarHeight: focus ? null : EventTitle.height,
                // FTC: the Elysium and BTJ logos are where FRC has the name.
                titleSpacing: ftc ? 16 : 0,
                leadingWidth: 46,
                leading: ftc
                    ? null
                    : const Center(
                        child: ElysiumLogo(
                            size: 30, wordmark: false, onDark: true),
                      ),
                automaticallyImplyLeading: false,
                title: focus || !destination.eventBar
                    ? const AppName()
                    : const EventTitle(),
                actions: const [
                  SyncStatusBadge(),
                  TopBarButtons(),
                  _AccountButton(),
                ],
              ),
        bottomNavigationBar: showNav && !side
            ? DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                child: NavigationBar(
                  selectedIndex: _index,
                  onDestinationSelected: _select,
                  destinations: [
                    for (final d in widget.destinations)
                      NavigationDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selectedIcon),
                        label: LocaleService.instance.text(d.label),
                        // It would only repeat the label.
                        tooltip: '',
                      ),
                  ],
                ),
              )
            : null,
        // Always a Row: changing the body's shape would rebuild every tab and
        // throw away an open form.
        body: Row(
          children: [
            if (showNav && side) ...[
              NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: _select,
                labelType: NavigationRailLabelType.all,
                useIndicator: false,
                minWidth: 92,
                scrollable: true,
                destinations: [
                  for (final d in widget.destinations)
                    NavigationRailDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: Text(d.label),
                      padding: const EdgeInsets.symmetric(vertical: 4),
                    ),
                ],
              ),
              const VerticalDivider(width: 1, thickness: 1),
            ],
            Expanded(child: KeyedSubtree(key: _contentKey, child: content)),
          ],
        ),
      ),
    );
  }
}

class _AccountButton extends StatelessWidget {
  const _AccountButton();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: LocaleService.instance,
        builder: (context, _) => _button(context),
      );

  Widget _button(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final initial = (user?.name.trim().isNotEmpty ?? false)
        ? user!.name.trim().characters.first.toUpperCase()
        : '?';
    return IconButton(
      tooltip: LocaleService.instance.text('Account and settings'),
      onPressed: () => showAccountSheet(context),
      icon: CircleAvatar(
        radius: 15,
        backgroundColor: Colors.white,
        child: material.Text(
          initial,
          style: TextStyle(
            color: (user?.isFtc ?? false) ? Elysium.ftcOrange : Elysium.primary,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// The account menu: profile, forms, Leader tools and log out.
Future<void> showAccountSheet(BuildContext context) {
  final user = AuthService.instance.currentUser;
  if (user == null) return Future.value();
  final isLeader = user.role == UserRole.leader;
  final ftc = user.isFtc;
  void open(Widget page) {
    Navigator.of(context).pop();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => ListenableBuilder(
      listenable: Listenable.merge([
        LocaleService.instance,
        NetworkService.instance,
      ]),
      builder: (sheet, _) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: CircleAvatar(
                radius: 22,
                backgroundColor: Theme.of(sheet).colorScheme.onSurface,
                child: material.Text(
                  user.name.trim().isEmpty
                      ? '?'
                      : user.name.trim().characters.first.toUpperCase(),
                  style: TextStyle(
                    color: Theme.of(sheet).colorScheme.surface,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              title: Text(
                user.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                '${LocaleService.instance.text(user.role)} · '
                '${ftc ? 'FTC' : LocaleService.instance.text('Team')} '
                '\u2068${user.teamNumber}'
                '${user.teamName.isEmpty ? '' : ' ${user.teamName}'}\u2069',
              ),
            ),
            const Divider(),
            ListTile(
              title: const Text('Profile and sign-in'),
              onTap: () => open(const ProfilePage()),
            ),
            // FTC has no forms yet (V2.1).
            if (user.role != UserRole.scouter && !ftc)
              ListTile(
                title: const Text('My submitted forms'),
                onTap: () {
                  Navigator.of(context).pop();
                  showMySubmissionsSheet(context, superMode: false, all: true);
                },
              ),
            if (isLeader)
              ListTile(
                title: const Text('Leader tools'),
                onTap: () => open(const LeaderOperationsPage()),
              ),
            if (!ftc && NetworkService.instance.isAdmin)
              ListTile(
                title: const Text('Admin tools'),
                onTap: () => open(const AdminToolsPage()),
              ),
            if (isLeader && ftc)
              ListTile(
                leading: FtcTeamBadge(teamNumber: user.teamNumber, size: 36),
                title: const Text('Team logo'),
                subtitle: const Text('Shown for your team in the FTC app'),
                onTap: () {
                  Navigator.of(context).pop();
                  unawaited(changeFtcTeamLogo(context));
                },
              ),
            const Divider(),
            ListTile(
              title: const Text(
                'Log out',
                style: TextStyle(color: Elysium.danger),
              ),
              onTap: () async {
                final repo = DataRepository.instance;
                final waiting = repo.scouting
                        .where((e) => e.scouterId == user.id && !e.isSynced)
                        .length +
                    repo.superScouting
                        .where((e) => e.scouterId == user.id && !e.isSynced)
                        .length;
                final sure = await confirmDialog(
                  sheet,
                  title: 'Log out?',
                  message: waiting > 0
                      ? 'Some of your forms are not uploaded yet. Connect to '
                          'the internet and wait until they upload before '
                          'logging out.'
                      : FormFocus.instance.active
                          ? 'The form you started stays on this device, for '
                              'when you sign in again.'
                          : 'You can sign in again any time.',
                  confirmLabel: 'Log out',
                );
                if (!sure || !sheet.mounted) return;
                Navigator.of(sheet).pop();
                await CurrentEvent.instance.select(null);
                await AuthService.instance.logout();
              },
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: material.Text(
                '${ftc ? '' : 'Elysium 1937 · '}'
                '${LocaleService.instance.text('Version')} '
                '\u2066${Elysium.version}\u2069',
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
