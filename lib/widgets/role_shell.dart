import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/user_model.dart';
import '../services/app_navigation.dart';
import '../services/app_settings_service.dart';
import '../services/auth_service.dart';
import '../services/current_event.dart';
import '../services/data_repository.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'app_back.dart';
import 'entry_detail_dialog.dart';
import 'event_bar.dart';
import 'leader_operations_page.dart';
import 'localized_text.dart';
import 'my_submissions_sheet.dart';
import 'profile_page.dart';
import 'sync_status_badge.dart';
import 'tba_refresh_button.dart';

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
    if (AuthService.instance.currentUser?.role != UserRole.leader) {
      CurrentEvent.instance.pickFromAssignments();
    }
  }

  @override
  void dispose() {
    AppBack.instance.removeListener(_refresh);
    FormFocus.instance.removeListener(_refresh);
    super.dispose();
  }

  final _contentKey = GlobalKey();

  void _refresh() {
    if (mounted) setState(() {});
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
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final focus = FormFocus.instance.active;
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
          titleSpacing: wide ? 16 : 4,
          leading: const Padding(
            padding: EdgeInsets.all(12),
            child: ElysiumLogo(size: 28, wordmark: false, onDark: true),
          ),
          title: _Title(label: destination.label),
          actions: const [
            SyncStatusBadge(),
            SizedBox(width: 4),
            _AccountButton(),
            SizedBox(width: 8),
          ],
        ),
        // Always a Row: changing the body's shape would rebuild every tab and
        // throw away an open form.
        body: Row(
                children: [
                  if (wide && showNav) ...[
                  NavigationRail(
                    selectedIndex: _index,
                    onDestinationSelected: _select,
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (final d in widget.destinations)
                        NavigationRailDestination(
                          icon: Icon(d.icon),
                          selectedIcon: Icon(d.selectedIcon),
                          label: Text(d.label),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  ],
                  Expanded(child: KeyedSubtree(key: _contentKey, child: content)),
                ],
              ),
        bottomNavigationBar: !wide && showNav
            ? NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: _select,
                destinations: [
                  for (final d in widget.destinations)
                    NavigationDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selectedIcon),
                      label: LocaleService.instance.text(d.label),
                      tooltip: '',
                    ),
                ],
              )
            : null,
      ),
    );
  }
}

class _Title extends StatelessWidget {
  final String label;
  const _Title({required this.label});

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (user != null)
          Text(
            '${user.name} · ${LocaleService.instance.text(user.role)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
              color: Colors.white70,
            ),
          ),
      ],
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
        radius: 16,
        backgroundColor: Colors.white,
        child: material.Text(
          initial,
          style: const TextStyle(
            color: Elysium.primary,
            fontWeight: FontWeight.w900,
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
      ]),
      builder: (sheet, _) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: CircleAvatar(
                radius: 24,
                backgroundColor: Elysium.primary,
                child: material.Text(
                  user.name.trim().isEmpty
                      ? '?'
                      : user.name.trim().characters.first.toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              title: Text(
                user.name,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              subtitle: Text(
                '${LocaleService.instance.text(user.role)} · '
                '${LocaleService.instance.text('Team')} ${user.teamNumber}'
                '${user.teamName.isEmpty ? '' : ' ${user.teamName}'}',
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.manage_accounts_rounded),
              title: const Text('Profile and sign-in'),
              subtitle: const Text('Name, password, fingerprint, Google'),
              onTap: () => open(const ProfilePage()),
            ),
            if (user.role != UserRole.scouter)
              ListTile(
                leading: const Icon(Icons.history_rounded),
                title: const Text('My submitted forms'),
                onTap: () {
                  Navigator.of(context).pop();
                  showMySubmissionsSheet(context, superMode: false, all: true);
                },
              ),
            if (isLeader)
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_rounded),
                title: const Text('Leader tools'),
                subtitle: const Text('Members, assignments and access codes'),
                onTap: () => open(const LeaderOperationsPage()),
              ),
            if (!FormFocus.instance.active)
            ListTile(
              leading: const Icon(Icons.emoji_events_rounded),
              title: const Text('Change event'),
              onTap: () {
                Navigator.of(context).pop();
                showEventPicker(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.sync_rounded),
              title: const Text('Refresh competition data'),
              subtitle: const Text('Load the latest events, teams and matches'),
              onTap: () {
                Navigator.of(context).pop();
                refreshTbaData(context);
              },
            ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.dark_mode_rounded),
              title: const Text('Dark mode'),
              value: AppSettingsService.instance.isDarkMode,
              onChanged: AppSettingsService.instance.setDarkMode,
            ),
            ListTile(
              leading: const Icon(Icons.language_rounded),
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
              leading: const Icon(Icons.logout_rounded, color: Elysium.danger),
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
          ],
        ),
      ),
    ),
  );
}
