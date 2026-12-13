import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import 'dart:async';

import '../models/user_model.dart';
import '../screens/ftc_home_screen.dart' show changeFtcTeamLogo;
import '../services/app_navigation.dart';
import '../services/app_settings_service.dart';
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
import 'tba_refresh_button.dart';
import 'what_is_shared_page.dart';

/// One section of a role's home (a bottom navigation item).
class ShellDestination {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final WidgetBuilder builder;

  /// Shows the event bar above the page.
  final bool eventBar;

  const ShellDestination({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.builder,
    this.eventBar = true,
  });
}

/// The home of every role: a top bar with the section name, the event bar,
/// the page, and bottom navigation (a side rail on wide screens). Pages stay
/// alive when switching, and while a form is open the navigation hides so
/// the form gets the whole screen.
class RoleShell extends StatefulWidget {
  final List<ShellDestination> destinations;
  const RoleShell({super.key, required this.destinations});

  @override
  State<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends State<RoleShell> {
  int _index = 0;
  final Set<int> _visited = {0};

  @override
  void initState() {
    super.initState();
    AppBack.instance.addListener(_refresh);
    FormFocus.instance.addListener(_refresh);
    MatchReminderService.instance.addListener(_maybeRemind);
    MatchReminderService.instance.start();
    ScheduleService.instance.watch(() => CurrentEvent.instance.competition?.id);
    _checkForUpdate();
    FormSettingsService.instance.load();
    // Admin tools appear in the account menu once the server says so.
    NetworkService.instance.refreshAdmin();
    if (AuthService.instance.currentUser?.role != UserRole.leader) {
      CurrentEvent.instance.pickFromAssignments();
    }
  }

  @override
  void dispose() {
    AppBack.instance.removeListener(_refresh);
    FormFocus.instance.removeListener(_refresh);
    MatchReminderService.instance.removeListener(_maybeRemind);
    // Logged out (or another role screen takes over and starts it again).
    MatchReminderService.instance.stop();
    super.dispose();
  }

  static bool _updateOffered = false;

  /// Once per app start: if a newer version is out, offer to install it.
  Future<void> _checkForUpdate() async {
    if (_updateOffered) return;
    await UpdateService.instance.check(quiet: true);
    final u = UpdateService.instance;
    if (!mounted || _updateOffered || u.state != UpdateState.available) return;
    if (!u.canInstall) return;
    _updateOffered = true;
    final t = LocaleService.instance.text;
    final update = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.system_update_rounded),
        title: const Text('A new version is available'),
        content: material.Text(
          '${t('Version')} \u2066${u.latest!.version}\u2069 · '
          '${t('You have')} \u2066${UpdateService.currentVersion}\u2069',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Update now'),
          ),
        ],
      ),
    );
    if (update != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(content: Text(LocaleService.instance.text('Updating...'))),
    );
    final error = await u.install();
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
        icon: const Icon(Icons.notifications_active_rounded),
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
    if (!FormFocus.instance.active) _maybeRemind();
  }

  void _select(int index) {
    if (index == _index) {
      // Tapping the open section again goes back to its start.
      AppNavigation.homeRequests.value++;
      return;
    }
    setState(() {
      _index = index;
      _visited.add(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    final focus = FormFocus.instance.active;
    final ftc = AuthService.instance.currentUser?.isFtc ?? false;
    final destination = widget.destinations[_index];
    final showNav = widget.destinations.length > 1 && !focus;

    final pages = IndexedStack(
      index: _index,
      children: [
        for (var i = 0; i < widget.destinations.length; i++)
          TickerMode(
            enabled: i == _index,
            child: _visited.contains(i)
                ? Builder(builder: widget.destinations[i].builder)
                : const SizedBox.shrink(),
          ),
      ],
    );

    final content = Column(
      children: [
        if (destination.eventBar && !focus) const EventBar(),
        Expanded(child: pages),
      ],
    );

    return PopScope(
      canPop: _index == 0 && !AppBack.instance.wantsBack,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (AppBack.instance.handle()) return;
        if (_index != 0) setState(() => _index = 0);
      },
      child: Scaffold(
        appBar: AppBar(
          // FTC (V2.1): the Elysium and BTJ logos, as on the FTC screens.
          titleSpacing: ftc ? 16 : 0,
          leading: ftc
              ? null
              : const Padding(
                  padding: EdgeInsets.all(13),
                  child: ElysiumLogo(size: 28, wordmark: false, onDark: true),
                ),
          automaticallyImplyLeading: false,
          title: ftc
              ? const FtcLogo(size: 28, onDark: true)
              : const material.Text('Elysium 1937'),
          actions: const [
            SyncStatusBadge(),
            SizedBox(width: 2),
            _AccountButton(),
            SizedBox(width: 6),
          ],
          // The sections as text tabs under the title (hidden while a form
          // is open, so the form gets the whole screen).
          bottom: showNav
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(44),
                  child: _TopTabs(
                    labels: [for (final d in widget.destinations) d.label],
                    index: _index,
                    onSelect: _select,
                  ),
                )
              : null,
        ),
        // Always a Row: changing the body's shape would rebuild every tab and
        // throw away an open form.
        body: Row(
          children: [
            Expanded(child: KeyedSubtree(key: _contentKey, child: content)),
          ],
        ),
      ),
    );
  }
}

/// The section tabs in the blue top bar: words, with a white line under the
/// open one. Scrolls sideways when they do not fit.
class _TopTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onSelect;
  const _TopTabs({
    required this.labels,
    required this.index,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    Widget tab(int i) => InkWell(
          onTap: () => onSelect(i),
          child: Container(
            height: 44,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 3,
                  color: i == index ? Colors.white : Colors.transparent,
                ),
              ),
            ),
            child: Text(
              labels[i],
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: i == index ? FontWeight.w600 : FontWeight.w400,
                color: i == index ? Colors.white : Colors.white70,
              ),
            ),
          ),
        );
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                labels.length <= 3
                    ? SizedBox(
                        width: box.maxWidth / labels.length, child: tab(i))
                    : tab(i),
            ],
          ),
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

/// Everything that used to crowd the top bar: profile, forms, refresh,
/// theme, language, Leader tools and log out.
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
        AppSettingsService.instance,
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
            if (!ftc)
              ListTile(
                title: const Text('What is shared'),
                onTap: () => open(const WhatIsSharedPage()),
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
            if (!FormFocus.instance.active)
              ListTile(
                title: const Text('Change event'),
                onTap: () {
                  Navigator.of(context).pop();
                  showEventPicker(context);
                },
              ),
            ListTile(
              title: const Text('Refresh competition data'),
              onTap: () {
                Navigator.of(context).pop();
                refreshTbaData(context);
              },
            ),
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
                          ? 'The form you are filling in will be lost.'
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
