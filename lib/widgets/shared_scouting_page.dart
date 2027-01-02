import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/all_teams_data_service.dart';
import '../services/auth_service.dart';
import '../services/locale_service.dart';
import '../services/network_service.dart';
import '../theme/elysium_theme.dart';
import 'analytics_dashboard.dart' show MatchFormNumbers;
import 'app_back.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'role_shell.dart';
import 'team_numbers_view.dart' show TeamListChoice;
import 'what_is_shared_page.dart';

/// The sections of a Leader or of Strategy. A team that shares also gets
/// "Shared", left of Strategy (V3.2); nothing else in the app is about it.
class SectionsWithShared extends StatelessWidget {
  final List<ShellDestination> destinations;
  const SectionsWithShared({super.key, required this.destinations});

  static final _shared = ShellDestination(
    icon: Icons.groups_outlined,
    selectedIcon: Icons.groups_rounded,
    label: 'Shared',
    builder: (_) => WithCurrentEvent(
      builder: (_, competition) => SharedScoutingPage(
        key: ValueKey(competition.id),
        competition: competition,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable:
            Listenable.merge([NetworkService.instance, LocaleService.instance]),
        builder: (context, _) {
          final all = [...destinations];
          if (NetworkService.instance.shares) {
            final strategy = all.indexWhere((d) => d.label == 'Strategy');
            // Left of it on the screen, in both languages.
            final rtl = LocaleService.instance.isHebrew;
            all.insert(rtl ? strategy + 1 : strategy, _shared);
          }
          return RoleShell(destinations: all);
        },
      );
}

/// Shared scouting: the numbers from the match forms of all the teams that
/// share, at one event.
class SharedScoutingPage extends StatefulWidget {
  final CompetitionInfo competition;
  const SharedScoutingPage({super.key, required this.competition});

  @override
  State<SharedScoutingPage> createState() => _SharedScoutingPageState();
}

class _SharedScoutingPageState extends State<SharedScoutingPage> {
  final _choice = TeamListChoice();
  late Future<AllTeamsData> _load = _ask();

  Future<AllTeamsData> _ask({bool refresh = false}) =>
      AllTeamsDataService.instance
          .load(widget.competition.id, refresh: refresh);

  Future<void> _refresh() async {
    final load = _ask(refresh: true);
    setState(() => _load = load);
    await load.then((_) {}, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Shared scouting',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) => const WhatIsSharedPage()),
                  ),
                  child: const Text('What is shared'),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<AllTeamsData>(
              future: _load,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final error = snapshot.error;
                if (error is AllTeamsNotOpen) {
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView(
                      children: [
                        const SizedBox(height: 40),
                        EmptyState(
                          icon: Icons.lock_outline_rounded,
                          title: 'All teams\' data opens after your team '
                              'sends match forms here.',
                          message: LocaleService.instance
                              .text('Your team sent {sent} of {needed} match '
                                  'forms at this event.')
                              .replaceAll('{sent}', '${error.teamForms}')
                              .replaceAll('{needed}', '${error.needed}'),
                        ),
                      ],
                    ),
                  );
                }
                if (error != null) {
                  return EmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'Could not load the forms of all teams.',
                    message: error is StateError ? error.message : null,
                    action: FilledButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Try again'),
                    ),
                  );
                }
                final data = snapshot.data;
                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: MatchFormNumbers(
                    competition: widget.competition,
                    forms: data?.entries ?? const [],
                    choice: _choice,
                    shared: true,
                    savedAt: data?.savedCopy == true ? data?.updatedAt : null,
                  ),
                );
              },
            ),
          ),
        ],
      );
}

/// Around the home of a Leader (V3.2): a window that asks if the team wants
/// shared scouting, when the team did not choose yet.
class SharingQuestion extends StatefulWidget {
  final Widget child;
  const SharingQuestion({super.key, required this.child});

  /// The accounts that were asked in this run.
  static final Set<String> _asked = {};

  @visibleForTesting
  static void debugReset() => _asked.clear();

  @override
  State<SharingQuestion> createState() => _SharingQuestionState();
}

class _SharingQuestionState extends State<SharingQuestion> {
  Timer? _again;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    NetworkService.instance.addListener(_next);
    FormFocus.instance.addListener(_next);
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  @override
  void dispose() {
    _again?.cancel();
    NetworkService.instance.removeListener(_next);
    FormFocus.instance.removeListener(_next);
    super.dispose();
  }

  Future<void> _next() async {
    _again?.cancel();
    final user = AuthService.instance.currentUser;
    if (!mounted ||
        _open ||
        user == null ||
        user.isFtc ||
        user.role != UserRole.leader ||
        !NetworkService.instance.asksSharing ||
        SharingQuestion._asked.contains(user.id) ||
        FormFocus.instance.active) {
      return;
    }
    // Another question or page is open: after it.
    if (ModalRoute.of(context)?.isCurrent == false) {
      _again = Timer(const Duration(seconds: 2), _next);
      return;
    }
    SharingQuestion._asked.add(user.id);
    _open = true;
    final answer = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Does your team want shared scouting?'),
        content: const SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Yes: your team and other teams get each other\'s match forms '
                'and robot pictures. Without names, only the team number.',
              ),
              SizedBox(height: 10),
              Text(
                'No: nothing of your team goes to other teams, and you get '
                'nothing of theirs.',
              ),
              SizedBox(height: 10),
              Text('The answer is for the whole team.'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );
    _open = false;
    if (answer == null || !mounted) return;
    final error = await chooseSharing(answer);
    if (error == null) return;
    SharingQuestion._asked.remove(user.id);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Admin tools (V3.2): the teams that said No, each with a switch that turns
/// shared scouting on again. Nothing at all when there is no such team.
class PrivateTeamsSection extends StatefulWidget {
  /// Other answers than the server's, for tests.
  final Future<List<PrivateTeam>> Function()? load;
  final Future<void> Function(int team)? turnOn;
  const PrivateTeamsSection({super.key, this.load, this.turnOn});

  @override
  State<PrivateTeamsSection> createState() => _PrivateTeamsSectionState();
}

class _PrivateTeamsSectionState extends State<PrivateTeamsSection> {
  List<PrivateTeam> _teams = const [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final teams =
          await (widget.load ?? NetworkService.instance.privateTeams)();
      if (mounted) setState(() => _teams = teams);
    } catch (_) {
      // The page itself says when the server can't be reached.
    }
  }

  Future<void> _turnOn(PrivateTeam team) async {
    String text(String key) => LocaleService.instance
        .text(key)
        .replaceAll('{team}', '\u2068${team.number}\u2069');
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: material.Text(text('Turn on shared scouting for team {team}?')),
        content: const Text(
          'Other teams get its match forms, also those that were already '
          'sent, and its robot pictures. The team gets theirs.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Yes'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await (widget.turnOn ??
          NetworkService.instance.turnSharingOn)(team.number);
      if (!mounted) return;
      setState(() => _teams = [
            for (final other in _teams)
              if (other != team) other,
          ]);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: material.Text(text('Shared scouting is on for team {team}.')),
      ));
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_teams.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Shared scouting'),
          Text(
            'These teams said No. Turn it on only when a Leader of the team '
            'asks.',
            style: TextStyle(color: Elysium.mutedOf(context), height: 1.4),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          for (final team in _teams)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: material.Text(
                  '\u2068${team.number}\u2069 \u2068${team.name}\u2069'),
              value: false,
              onChanged: _busy ? null : (_) => _turnOn(team),
            ),
        ],
      ),
    );
  }
}

/// Saves the choice of the team. The answer is the error, if any.
Future<String?> chooseSharing(bool value) async {
  try {
    await NetworkService.instance.setSharing(value);
    return null;
  } catch (e) {
    return NetworkService.messageOf(e);
  }
}
