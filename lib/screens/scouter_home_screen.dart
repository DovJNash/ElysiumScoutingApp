import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../models/scouting_entry.dart';
import '../models/user_model.dart';
import '../models/scouting_form_config.dart';
import '../models/scouting_v4.dart';
import '../models/team_model.dart';
import '../services/app_navigation.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/sync_service.dart';
import '../theme/elysium_theme.dart';
import '../widgets/entry_detail_dialog.dart';
import '../widgets/home_button.dart';
import '../widgets/my_submissions_sheet.dart';
import '../widgets/responsive_counter_pad.dart';
import '../widgets/sync_status_badge.dart';
import '../widgets/tba_refresh_button.dart';
import '../widgets/team_picker.dart';
import '../services/locale_service.dart';
import '../widgets/match_schedule_page.dart';
import '../widgets/localized_text.dart';
import '../widgets/assigned_match_card.dart';
import '../widgets/scout_match_picker.dart';
import '../widgets/start_position_picker.dart';
import '../widgets/profile_page.dart';
import '../services/match_assignment_service.dart';
import '../services/tba_service.dart';

class ScouterHomeScreen extends StatefulWidget {
  /// Inside another role's screen (the Strategy and Leader "Match Scouting"
  /// tabs): no app bar and no own back-button handling.
  final bool embedded;

  /// Scout only this competition (the Leader screen already chose it), with
  /// no competition list.
  final CompetitionInfo? competition;

  const ScouterHomeScreen({
    super.key,
    this.embedded = false,
    this.competition,
  });

  @override
  State<ScouterHomeScreen> createState() => _ScouterHomeScreenState();
}

class _ScouterHomeScreenState extends State<ScouterHomeScreen>
    with AutomaticKeepAliveClientMixin {
  /// Switching tabs must not throw away a half-filled form.
  @override
  bool get wantKeepAlive => widget.embedded;

  /// Competitions with matches assigned to this scouter.
  List<CompetitionInfo> _competitions = [];

  /// Every competition (for "Choose a match myself").
  List<CompetitionInfo> _allCompetitions = [];
  CompetitionInfo? _competition;

  /// The scouter chose to pick a match and robot themselves instead of using
  /// their to-do list.
  bool _selfPick = false;

  /// Whether [_selfPick] was set from the role and assignments yet (the
  /// person may change it afterwards).
  bool _modeSet = false;

  /// Free choice, but the match is not in the schedule: choose the robot
  /// from all teams and type the match number.
  bool _manualEntry = false;
  TeamInfo? _team;
  final List<MatchAssignment> _myAssignments = [];
  MatchAssignment? _selectedAssignment;
  TbaMatch? _pickedMatch;
  int _year = 2027;
  bool _loadingCompetitions = true;
  String? _assignmentError;

  int _step = 0;
  DateTime? _startedAt;

  final _matchController = TextEditingController();
  final _notesController = TextEditingController();
  final _foulsController = TextEditingController();

  bool _robotShowed = true;
  String _startZone = '';
  AutoV4 _auto = AutoV4();
  TeleopPhaseV4 _transition = TeleopPhaseV4(active: true);
  String _fouls = '';
  List<TeleopPhaseV4> _activePhases = _newActivePhases();
  List<TeleopPhaseV4> _inactivePhases = _newInactivePhases();
  EndgameV4 _endgame = EndgameV4();

  static List<TeleopPhaseV4> _newActivePhases() =>
      [TeleopPhaseV4(active: true), TeleopPhaseV4(active: true)];
  static List<TeleopPhaseV4> _newInactivePhases() =>
      [TeleopPhaseV4(active: false), TeleopPhaseV4(active: false)];

  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _competition = widget.competition;
    AppNavigation.homeRequests.addListener(_onHomeRequested);
    TbaService.instance.refreshTick.addListener(_onTbaRefreshed);
    _loadCompetitions();
  }

  @override
  void didUpdateWidget(covariant ScouterHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.competition?.id != oldWidget.competition?.id) {
      // The Leader chose another event: never carry a form over.
      setState(() {
        _competition = widget.competition;
        _team = null;
        _selectedAssignment = null;
        _pickedMatch = null;
        _manualEntry = false;
        _step = 0;
      });
    }
  }

  /// Home button: back to the competition list (not to the login screen).
  Future<void> _onHomeRequested() async {
    if (!mounted) return;
    if (_team != null) {
      final leave = await confirmDialog(
        context,
        title: 'Leave this form?',
        message: 'The answers you entered for this match will be lost.',
        confirmLabel: 'Leave',
      );
      if (!leave || !mounted) return;
    }
    setState(() {
      _team = null;
      _competition = widget.competition;
      _selectedAssignment = null;
      _pickedMatch = null;
      _manualEntry = false;
      _selfPick = _freeByDefault;
      _step = 0;
    });
  }

  /// "Refresh TBA data" button: load the competitions (and teams) again.
  void _onTbaRefreshed() {
    if (mounted) _loadCompetitions();
  }

  bool get _isScouter {
    final role = AuthService.instance.currentUser?.role;
    return role != UserRole.leader && role != UserRole.strategy;
  }

  /// Scouters start on their to-do list. Strategy and Leader accounts choose
  /// any match, unless a Leader assigned them match scouting.
  bool get _freeByDefault => !_isScouter && _myAssignments.isEmpty;

  /// Scouting only the matches on the to-do list (until "Choose a match
  /// myself").
  bool get _limitedToAssignments => !_selfPick;

  Future<void> _loadCompetitions() async {
    setState(() => _loadingCompetitions = true);
    List<MatchAssignment> assignments = [];
    String? assignmentError;
    {
      try {
        assignments = (await MatchAssignmentService.instance.loadMine(
          refresh: true,
        ))
            // Super Scouting assignments belong to the Super Scouting tab.
            .where((a) => !a.isSuper)
            .toList();
      } catch (error) {
        // Strategy and Leader accounts scout freely; a missing to-do list is
        // only news for Scouters.
        if (_isScouter) {
          assignmentError = error.toString().replaceFirst('Exception: ', '');
        }
      }
    }
    List<CompetitionInfo> competitions;
    try {
      competitions = await CompetitionRepository.loadCompetitions(year: _year);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _assignmentError =
            assignmentError ?? error.toString().replaceFirst('Exception: ', '');
        _loadingCompetitions = false;
      });
      return;
    }
    final all = competitions;
    final assignedIds =
        assignments.map((assignment) => assignment.competitionId).toSet();
    competitions =
        competitions.where((item) => assignedIds.contains(item.id)).toList();
    if (!mounted) return;
    setState(() {
      _myAssignments
        ..clear()
        ..addAll(assignments);
      _competitions = competitions;
      _allCompetitions = all;
      _assignmentError = assignmentError;
      _loadingCompetitions = false;
      if (!_modeSet) {
        _modeSet = true;
        _selfPick = _freeByDefault;
      }
      if (widget.competition == null &&
          _competition != null &&
          !(_selfPick ? _allCompetitions : _competitions)
              .any((item) => item.id == _competition!.id)) {
        _competition = null;
        _selectedAssignment = null;
      }
    });
  }

  @override
  void dispose() {
    AppNavigation.homeRequests.removeListener(_onHomeRequested);
    TbaService.instance.refreshTick.removeListener(_onTbaRefreshed);
    _matchController.dispose();
    _notesController.dispose();
    _foulsController.dispose();
    super.dispose();
  }

  void _resetForm() {
    _step = 0;
    _startedAt = DateTime.now();
    _matchController.clear();
    _notesController.clear();
    _foulsController.clear();
    _robotShowed = true;
    _startZone = '';
    _auto = AutoV4();
    _transition = TeleopPhaseV4(active: true);
    _fouls = '';
    _activePhases = _newActivePhases();
    _inactivePhases = _newInactivePhases();
    _endgame = EndgameV4();
  }

  /// Android back button / swipe: go up one level instead of closing the app.
  void _goBack() {
    setState(() {
      if (_team != null) {
        if (_step > 0) {
          _step--;
        } else {
          _team = null;
        }
      } else if (_manualEntry) {
        _manualEntry = false;
      } else if (_competition != null && widget.competition == null) {
        _competition = null;
      }
    });
  }

  /// The match comes from the to-do list or the schedule
  /// ([_selectedAssignment]) or, for a match that is not listed, from the
  /// number typed in.
  int? get _matchNum => _selectedAssignment != null
      ? _selectedAssignment!.matchNumber
      : _limitedToAssignments
          ? null
          : int.tryParse(_matchController.text.trim());
  String get _matchLevel => _selectedAssignment?.matchLevel ?? 'qm';
  int get _matchSet => _selectedAssignment?.setNumber ?? 1;

  void _warn(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(LocaleService.instance.text(message))),
    );
  }

  void _next() {
    if (_step == 0) {
      if (_matchNum == null || _matchNum! <= 0) {
        _warn('Enter a valid match number first.');
        return;
      }
      if (_limitedToAssignments &&
          (_selectedAssignment == null ||
              _selectedAssignment!.competitionId != _competition?.id)) {
        _warn('Choose a match assigned to you.');
        return;
      }
      if (!_robotShowed) {
        _submit();
        return;
      }
      if (_startZone.isEmpty) {
        _warn('Tap the robot starting position on the field image.');
        return;
      }
      _warnIfAlreadySubmitted();
    }
    if (_step == 1 && _auto.allianceWon == null) {
      _warn('Did the robot alliance win the autonomous period?');
      return;
    }
    if (_step == ScoutingFormConfig.stepTitles.length - 1) {
      if (_fouls.isEmpty) {
        _warn('Did the robot commit any fouls?');
        return;
      }
      if (_fouls == 'Yes' && _foulsController.text.trim().isEmpty) {
        _warn('Briefly describe the fouls.');
        return;
      }
    }
    if (_step < ScoutingFormConfig.stepTitles.length - 1) {
      setState(() => _step++);
    } else {
      _submit();
    }
  }

  /// Tells the scouter right away (not only at Submit) that this match and
  /// robot were already submitted from this account.
  void _warnIfAlreadySubmitted() {
    final matchNum = _matchNum;
    final team = _team;
    final user = AuthService.instance.currentUser;
    if (matchNum == null || team == null || user == null) return;
    final key = ScoutingEntry.buildUniqueKey(
      competition: _competition!.id,
      teamNum: team.number,
      matchNum: matchNum,
      matchLevel: _matchLevel,
      matchSet: _matchSet,
      scouterId: user.id,
    );
    if (DataRepository.instance.scouting.any((e) => e.uniqueKey == key)) {
      _warn(
        'You already submitted this match for Team ${team.number}. '
        'Submitting again replaces your earlier form.',
      );
    }
  }

  ScoutingV4Data _buildV4() {
    final order = ScoutingV4Data.phaseOrder(
      allianceWon: _auto.allianceWon ?? false,
    );
    var activeIndex = 0;
    var inactiveIndex = 0;
    return ScoutingV4Data(
      startZone: _startZone,
      auto: _auto,
      transition: _transition,
      fouls: _fouls,
      foulsNote: _foulsController.text,
      phases: [
        for (final active in order)
          active
              ? _activePhases[activeIndex++]
              : _inactivePhases[inactiveIndex++],
      ],
      endgame: _endgame,
    );
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final matchNum = _matchNum;
    if (matchNum == null || matchNum <= 0) {
      setState(() => _step = 0);
      return;
    }
    final user = AuthService.instance.currentUser!;
    final comp = _competition!;
    final team = _team!;

    final uniqueKey = ScoutingEntry.buildUniqueKey(
      competition: comp.id,
      teamNum: team.number,
      matchNum: matchNum,
      matchLevel: _matchLevel,
      matchSet: _matchSet,
      scouterId: user.id,
    );

    final exists = DataRepository.instance.scouting.any(
      (e) => e.uniqueKey == uniqueKey,
    );
    if (exists) {
      final overwrite = await confirmDialog(
        context,
        title: 'Already submitted',
        message:
            'You already scouted Team ${team.number} in match $matchNum. Replace your earlier form?',
        confirmLabel: 'Replace',
      );
      if (!overwrite) return;
    }

    setState(() => _submitting = true);

    final duration = _startedAt == null
        ? 60
        : DateTime.now().difference(_startedAt!).inSeconds.clamp(5, 3600);

    final showed = _robotShowed;
    final v4 = showed ? _buildV4() : null;

    final entry = ScoutingEntry(
      id: const Uuid().v4(),
      uniqueKey: uniqueKey,
      competition: comp.id,
      scouterId: user.id,
      scouterName: user.name,
      teamNum: team.number,
      matchNum: matchNum,
      matchLevel: _matchLevel,
      matchSet: _matchSet,
      startPos: v4?.startZone ?? '',
      exitPos: v4 == null ? '' : (v4.auto.moved ? 'Moved' : 'None'),
      autoShoot: v4?.autoBallsShot ?? 0,
      autoIntake: 0,
      allianceCount: 0,
      neutralCount: 0,
      opponentCount: 0,
      teleopShoot: v4?.teleopBallsShot ?? 0,
      teleopIntake: v4?.teleopBallsDelivered ?? 0,
      robotShowed: showed,
      fuelCountsAreRanges: false,
      autoCycles: v4 != null && v4.auto.moved ? v4.auto.cycles : 0,
      teleopFuelsDelivered: v4?.teleopBallsDelivered ?? 0,
      playedDefense: v4?.playedDefense ?? false,
      defenseRating: v4?.defenseRating ?? 0,
      dealtWithDefense: v4?.facedDefense ?? false,
      defenseResilience: v4?.defenseResilience ?? 0,
      climbed: v4?.endgameClimbed ?? false,
      climbLevel: v4?.endgameClimbLevel ?? '',
      doingDefence: v4?.defenseRating ?? 0,
      standDefence: v4?.defenseResilience ?? 0,
      driverSkill: 0,
      notes: showed ? _notesController.text.trim() : 'Robot did not show up.',
      v4Data: v4?.encode() ?? '',
      durationSeconds: duration,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      isSynced: false,
    );

    bool synced = false;
    try {
      synced = await SyncService.instance.submitScouting(entry);
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save the form. Check your answers and try again.'),
        ),
      );
      return;
    }

    if (!mounted) return;
    setState(() {
      _submitting = false;
      _team = null;
      _robotShowed = true;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          synced
              ? 'Match $matchNum • Team ${team.number} submitted & synced!'
              : 'Saved on this device. It will upload automatically when internet returns.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.embedded) return _body();
    final user = AuthService.instance.currentUser!;
    final atRoot = _competition == null;

    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: const HomeButton(),
          title: ElysiumAppBarTitle('Scouter • ${user.name}'),
          actions: [
            const SyncStatusBadge(),
            const TbaRefreshButton(),
            IconButton(
              tooltip: 'Submitted forms',
              onPressed: () =>
                  showMySubmissionsSheet(context, superMode: false),
              icon: const Icon(Icons.history_rounded),
            ),
            IconButton(
              tooltip: 'Account',
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const ProfilePage())),
              icon: const Icon(Icons.account_circle_rounded),
            ),
            IconButton(
              tooltip: 'Match Schedule',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(
                      title: const Text('Match Schedule'),
                      actions: const [HomeButton()],
                    ),
                    body: const MatchSchedulePage(),
                  ),
                ),
              ),
              icon: const Icon(Icons.calendar_month_rounded),
            ),
          ],
        ),
        body: _body(),
      ),
    );
  }

  Widget _body() => _competition == null
            ? _competitionMenu()
            : _team == null
                ? (_limitedToAssignments
                    ? AssignedMatchesPage(
                        competition: _competition!,
                        assignments: _myAssignments
                            .where((a) => a.competitionId == _competition!.id)
                            .toList(),
                        onBack: () => setState(() => _competition = null),
                        onSelfPick: () => setState(() {
                          _selfPick = true;
                          _manualEntry = false;
                        }),
                        onPick: (assignment, match) => setState(() {
                          _selectedAssignment = assignment;
                          _pickedMatch = match;
                          _team = _competition!.teams
                                  .where((t) => t.number == assignment.teamNumber)
                                  .firstOrNull ??
                              TeamInfo.unlisted(assignment.teamNumber);
                          _resetForm();
                        }),
                      )
                    : _manualEntry
                        ? TeamPicker(
                            competition: _competition!,
                            accent: Elysium.primary,
                            onBack: () => setState(() => _manualEntry = false),
                            backLabel: 'Matches',
                            onSelected: (t) => setState(() {
                              _team = t;
                              _selectedAssignment = null;
                              _pickedMatch = null;
                              _resetForm();
                            }),
                          )
                        : ScoutMatchPicker(
                            competition: _competition!,
                            onBack: widget.competition != null
                                ? null
                                : () => setState(() => _competition = null),
                            header: _toDoListLink(),
                            onManual: () => setState(() => _manualEntry = true),
                            onPick: (match, team) => setState(() {
                              _pickedMatch = match;
                              _selectedAssignment = MatchAssignment(
                                competitionId: _competition!.id,
                                matchLevel: match.matchLevel,
                                setNumber: match.setNumber,
                                matchNumber: match.matchNumber,
                                teamNumber: team.number,
                              );
                              _team = team;
                              _resetForm();
                            }),
                          ))
                : _wizard();

  Widget _competitionMenu() {
    if (_loadingCompetitions) {
      return const Center(child: CircularProgressIndicator());
    }
    final competitions = _selfPick ? _allCompetitions : _competitions;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Expanded(child: SectionTitle('Select Competition')),
            DropdownButton<int>(
              value: _year,
              items: CompetitionRepository.seasons
                  .map(
                    (year) =>
                        DropdownMenuItem(value: year, child: Text('$year')),
                  )
                  .toList(),
              onChanged: (year) {
                if (year == null) return;
                setState(() {
                  _year = year;
                  _competition = null;
                });
                _loadCompetitions();
              },
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_assignmentError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _assignmentError!,
              style: const TextStyle(color: Elysium.warning),
            ),
          ),
        if (_selfPick && (_isScouter || _myAssignments.isNotEmpty)) ...[
          ElysiumCard(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                const Icon(Icons.touch_app_rounded, color: Elysium.primary),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Choose a match myself: pick any competition, then the match and the robot.',
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _selfPick = false),
                  child: const Text('My to-do list'),
                ),
              ],
            ),
          ),
        ],
        if (competitions.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
              _limitedToAssignments
                  ? 'No matches have been assigned to you.'
                  : 'No competitions found.',
              textAlign: TextAlign.center,
            ),
          ),
        ...competitions.map(
          (comp) => ElysiumCard(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 18,
                vertical: 8,
              ),
              leading: CircleAvatar(
                backgroundColor: Elysium.primary.fade(0.2),
                child: const Icon(
                  Icons.emoji_events_rounded,
                  color: Elysium.primary,
                ),
              ),
              title: Text(
                comp.name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text('${comp.teams.length} registered teams'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => setState(() {
                _competition = comp;
                _selectedAssignment = null;
                _pickedMatch = null;
              }),
            ),
          ),
        ),
        // Side option, not the default: scout a match that is not assigned.
        if (!_selfPick) ...[
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              onPressed: () => setState(() => _selfPick = true),
              icon: const Icon(Icons.touch_app_rounded),
              label: const Text('Choose a match myself'),
            ),
          ),
        ],
      ],
    );
  }

  /// In free choice: a way back to the to-do list, when there is one.
  Widget? _toDoListLink() {
    final mine = _myAssignments
        .where((a) => a.competitionId == _competition?.id)
        .length;
    if (mine == 0) return null;
    return ElysiumCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          const Icon(Icons.checklist_rounded, color: Elysium.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              mine == 1
                  ? '1 match is on your to-do list'
                  : '$mine matches are on your to-do list',
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _selfPick = false),
            child: const Text('My to-do list'),
          ),
        ],
      ),
    );
  }

  Widget _wizard() {
    final team = _team!;
    final last = _step == ScoutingFormConfig.stepTitles.length - 1 ||
        (_step == 0 && !_robotShowed);
    final theme = Theme.of(context);
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  TeamLogo(team: team, size: 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Team ${team.number} (${team.name})',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  Text(
                    ScoutingFormConfig.stepTitles[_step],
                    style: const TextStyle(
                      color: Elysium.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: (_step + 1) / ScoutingFormConfig.stepTitles.length,
                borderRadius: BorderRadius.circular(8),
                minHeight: 6,
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: _stepBody(),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(top: BorderSide(color: theme.dividerColor)),
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: OutlinedButton.icon(
                      onPressed: _goBack,
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: Text(_step > 0 ? 'Back' : 'Change robot'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _submitting ? null : _next,
                      icon: Icon(
                        last
                            ? Icons.cloud_upload_rounded
                            : Icons.arrow_forward_rounded,
                      ),
                      label: Text(
                        last
                            ? (_submitting ? 'Submitting...' : 'Submit')
                            : 'Next',
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _chipGroup(
    List<String> options,
    String selected,
    ValueChanged<String> onPick,
  ) =>
      _chips(options, (option) => option == selected, onPick);

  /// Chips for single choice ([_chipGroup]) or multiple choice questions.
  Widget _chips(
    List<String> options,
    bool Function(String option) isSelected,
    ValueChanged<String> onTap,
  ) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: options.map((o) {
        final selected = isSelected(o);
        return ChoiceChip(
          label: Text(o),
          selected: selected,
          selectedColor: theme.colorScheme.primary,
          backgroundColor:
              dark ? const Color(0xFF243A56) : Elysium.surface2,
          showCheckmark: false,
          side: BorderSide(
            color: selected
                ? theme.colorScheme.primary
                : dark
                    ? const Color(0xFF526783)
                    : Elysium.border,
          ),
          labelStyle: TextStyle(
            fontWeight: FontWeight.w700,
            color: selected
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.onSurface,
          ),
          onSelected: (_) => onTap(o),
        );
      }).toList(),
    );
  }

  static const Widget _gap = SizedBox(height: 14);

  Widget _stepBody() {
    switch (_step) {
      case 0:
        return _preMatchStep();
      case 1:
        return _autoStep();
      default:
        return _teleopStep();
    }
  }

  // ---------------------------------------------------------------- Pre-Match

  Widget _preMatchStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_selectedAssignment != null)
          AssignedMatchCard(
            assignment: _selectedAssignment!,
            match: _pickedMatch,
            competition: _competition!,
          )
        else
          TextField(
            controller: _matchController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: LocaleService.instance.text('Match Number'),
              hintText: LocaleService.instance.text('e.g., 14'),
              prefixIcon: const Icon(Icons.tag_rounded),
            ),
          ),
        _gap,
        _yesNo(
          'Did the robot show up to the match?',
          _robotShowed,
          (value) => setState(() => _robotShowed = value),
        ),
        if (!_robotShowed) ...[
          const SizedBox(height: 12),
          const ElysiumCard(
            padding: EdgeInsets.all(14),
            child: Text(
              'Selecting No will submit this match with empty gameplay values and a note that the robot did not show up.',
            ),
          ),
        ] else ...[
          _gap,
          StartPositionPicker(
            title: 'Starting Position',
            value: _startZone,
            onChanged: (zone) => setState(() => _startZone = zone),
          ),
        ],
      ],
    );
  }

  // --------------------------------------------------------------- Autonomous

  Widget _autoStep() {
    final auto = _auto;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _yesNo(
          'Did the robot move during the autonomous period?',
          auto.moved,
          (value) => setState(() => auto.moved = value),
        ),
        if (auto.moved) ...[
          _gap,
          ResponsiveCounterPad(
            label: 'Number of cycles',
            value: auto.cycles,
            accentColor: Elysium.accent,
            onChanged: (v) => setState(() => auto.cycles = v),
          ),
          _gap,
          _ballsCounter(
            'Number of balls shot by the robot',
            auto.ballsShot,
            (v) => setState(() => auto.ballsShot = v),
          ),
          _gap,
          _yesNo(
            'Did the robot collect balls during the autonomous period?',
            auto.collected,
            (value) => setState(() => auto.collected = value),
          ),
          if (auto.collected) ...[
            const SizedBox(height: 8),
            _collectSourcesCard(
              'Where did the robot collect balls from?',
              auto.collectSources,
              (source) => setState(
                () => auto.collectSources = toggleInOrder(
                  auto.collectSources,
                  source,
                  ScoutingFormConfig.collectSources,
                ),
              ),
            ),
          ],
          _gap,
          _yesNo(
            'Did the robot climb?',
            auto.climbed,
            (value) => setState(() => auto.climbed = value),
          ),
          if (auto.climbed) ...[
            const SizedBox(height: 8),
            _climbLevelCard(
              auto.climbLevel,
              (level) => setState(() => auto.climbLevel = level),
            ),
          ],
        ],
        _gap,
        _yesNo(
          'Did the robot alliance win the autonomous period?',
          auto.allianceWon,
          (value) => setState(() => auto.allianceWon = value),
        ),
      ],
    );
  }

  // ----------------------------------------------------------- Teleop + Endgame

  Widget _teleopStep() {
    final won = _auto.allianceWon ?? false;
    final order = ScoutingV4Data.phaseOrder(allianceWon: won);
    var activeIndex = 0;
    var inactiveIndex = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ElysiumCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                won
                    ? 'Alliance won autonomous: the order is'
                    : 'Alliance did not win autonomous: the order is',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                won
                    ? ScoutingFormConfig.sequenceWon
                    : ScoutingFormConfig.sequenceLost,
                style: const TextStyle(
                  color: Elysium.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        _gap,
        _phaseHeader('Transition · Hub active for both alliances', Elysium.accent),
        const SizedBox(height: 8),
        ..._activePhaseFields(_transition),
        for (var n = 0; n < order.length; n++) ...[
          _gap,
          _phaseHeader(
            'Phase ${n + 1} · ${order[n] ? 'Active' : 'Inactive'}',
            order[n] ? Elysium.success : Elysium.warning,
          ),
          const SizedBox(height: 8),
          ...(order[n]
              ? _activePhaseFields(_activePhases[activeIndex++])
              : _inactivePhaseFields(_inactivePhases[inactiveIndex++])),
        ],
        _gap,
        _phaseHeader('Endgame', Elysium.primary),
        const SizedBox(height: 8),
        ..._endgameFields(_endgame),
        _gap,
        _phaseHeader('Fouls', Elysium.danger),
        const SizedBox(height: 8),
        ElysiumCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Did the robot commit any fouls?',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              _chipGroup(
                ScoutingFormConfig.foulAnswers,
                _fouls,
                (answer) => setState(() => _fouls = answer),
              ),
            ],
          ),
        ),
        if (_fouls == 'Yes') ...[
          const SizedBox(height: 8),
          TextField(
            controller: _foulsController,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: LocaleService.instance.text('Describe the fouls'),
              hintText: LocaleService.instance.text(
                'In a sentence: what happened and when...',
              ),
              alignLabelWithHint: true,
            ),
          ),
        ],
        const SizedBox(height: 18),
        TextField(
          controller: _notesController,
          maxLines: 4,
          decoration: InputDecoration(
            labelText: LocaleService.instance.text('Notes about the match'),
            hintText: LocaleService.instance.text(
              'Add notes about the robot or match...',
            ),
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }

  Widget _phaseHeader(String title, Color color) => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          color: color.fade(0.16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 5, color: color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  List<Widget> _activePhaseFields(TeleopPhaseV4 phase) => [
        _yesNo(
          'Did the robot score during this phase?',
          phase.scored,
          (value) => setState(() => phase.scored = value),
        ),
        if (phase.scored) ...[
          _gap,
          _ballsCounter(
            'How many balls were shot?',
            phase.ballsShot,
            (v) => setState(() => phase.ballsShot = v),
          ),
        ],
        _gap,
        _collectSourcesCard(
          'Where were the balls collected from?',
          phase.collectSources,
          (source) => setState(
            () => phase.collectSources = toggleInOrder(
              phase.collectSources,
              source,
              ScoutingFormConfig.collectSources,
            ),
          ),
        ),
        _gap,
        _yesNo(
          'Did the robot play defense while the Hub was active?',
          phase.defendedWhileActive,
          (value) => setState(() => phase.defendedWhileActive = value),
        ),
        if (phase.defendedWhileActive) ...[
          const SizedBox(height: 8),
          _scaleSlider(
            'How effective was the defense?',
            phase.defenseEffectiveness,
            5,
            ScoutingFormConfig.defenseDescriptions,
            (v) => setState(() => phase.defenseEffectiveness = v),
          ),
        ],
        _gap,
        _yesNo(
          'Did the robot face defense?',
          phase.facedDefense,
          (value) => setState(() => phase.facedDefense = value),
        ),
        if (phase.facedDefense) ...[
          const SizedBox(height: 8),
          _scaleSlider(
            'How well did the robot handle the defense?',
            phase.defenseHandling,
            5,
            ScoutingFormConfig.defenseResilienceDescriptions,
            (v) => setState(() => phase.defenseHandling = v),
          ),
        ],
      ];

  List<Widget> _inactivePhaseFields(TeleopPhaseV4 phase) => [
        ElysiumCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'What did the robot do during this phase?',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              _chipGroup(
                ScoutingFormConfig.inactiveActions,
                phase.action,
                (action) => setState(() => phase.action = action),
              ),
            ],
          ),
        ),
        if (phase.playedDefense) ...[
          _gap,
          _scaleSlider(
            'How effective was the defense?',
            phase.defenseEffectiveness,
            5,
            ScoutingFormConfig.defenseDescriptions,
            (v) => setState(() => phase.defenseEffectiveness = v),
          ),
        ],
        if (phase.delivered) ...[
          _gap,
          _ballsCounter(
            'How many balls were delivered?',
            phase.ballsDelivered,
            (v) => setState(() => phase.ballsDelivered = v),
          ),
        ],
      ];

  List<Widget> _endgameFields(EndgameV4 endgame) {
    const actions = ['Shot balls', 'Defense', 'Delivery'];
    bool isOn(String action) => switch (action) {
          'Shot balls' => endgame.shot,
          'Defense' => endgame.defense,
          _ => endgame.delivery,
        };
    void toggle(String action) => setState(() {
          switch (action) {
            case 'Shot balls':
              endgame.shot = !endgame.shot;
            case 'Defense':
              endgame.defense = !endgame.defense;
            default:
              endgame.delivery = !endgame.delivery;
          }
        });
    return [
      ElysiumCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'What did the robot do during the Endgame?',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            _chips(actions, isOn, toggle),
          ],
        ),
      ),
      if (endgame.shot) ...[
        _gap,
        _ballsCounter(
          'How many balls were shot?',
          endgame.ballsShot,
          (v) => setState(() => endgame.ballsShot = v),
        ),
      ],
      if (endgame.defense) ...[
        _gap,
        _scaleSlider(
          'How effective was the defense?',
          endgame.defenseEffectiveness,
          5,
          ScoutingFormConfig.defenseDescriptions,
          (v) => setState(() => endgame.defenseEffectiveness = v),
        ),
      ],
      if (endgame.delivery) ...[
        _gap,
        _ballsCounter(
          'How many balls were delivered?',
          endgame.ballsDelivered,
          (v) => setState(() => endgame.ballsDelivered = v),
        ),
      ],
      _gap,
      _yesNo(
        'Did the robot climb?',
        endgame.climbed,
        (value) => setState(() => endgame.climbed = value),
      ),
      if (endgame.climbed) ...[
        const SizedBox(height: 8),
        _climbLevelCard(
          endgame.climbLevel,
          (level) => setState(() => endgame.climbLevel = level),
        ),
      ],
    ];
  }

  /// Counter for "how many balls": -1 / +1 plus -10, -5, +5, +10.
  Widget _ballsCounter(
    String label,
    int value,
    ValueChanged<int> onChanged,
  ) =>
      ResponsiveCounterPad(
        label: label,
        value: value,
        extraDeltas: ScoutingFormConfig.ballDeltas,
        onChanged: onChanged,
      );

  Widget _collectSourcesCard(
    String title,
    List<String> selected,
    ValueChanged<String> onToggle,
  ) =>
      ElysiumCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text(
              'Select all that apply.',
              style: TextStyle(fontSize: 12, color: Elysium.muted),
            ),
            const SizedBox(height: 10),
            _chips(
              ScoutingFormConfig.collectSources,
              selected.contains,
              onToggle,
            ),
          ],
        ),
      );

  Widget _climbLevelCard(String selected, ValueChanged<String> onPick) =>
      ElysiumCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Climb level',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            _chipGroup(ScoutingFormConfig.climbLevels, selected, onPick),
          ],
        ),
      );

  Widget _yesNo(String title, bool? value, ValueChanged<bool> onChanged) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final option in [true, false]) ...[
                Expanded(
                  child: ChoiceChip(
                    label: Center(child: Text(option ? 'Yes' : 'No')),
                    selected: value == option,
                    onSelected: (_) => onChanged(option),
                    showCheckmark: false,
                    selectedColor: theme.colorScheme.primary,
                    backgroundColor: dark
                        ? const Color(0xFF243A56)
                        : Elysium.surface2,
                    side: BorderSide(
                      color: value == option
                          ? theme.colorScheme.primary
                          : dark
                              ? const Color(0xFF526783)
                              : Elysium.border,
                    ),
                    labelStyle: TextStyle(
                      color: value == option
                          ? theme.colorScheme.onPrimary
                          : theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (option) const SizedBox(width: 10),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _scaleSlider(
    String title,
    int value,
    int max,
    List<String> descriptions,
    ValueChanged<int> onChanged, {
    int min = 1,
  }) {
    assert(descriptions.length == max - min + 1);
    final index = (value.clamp(min, max) - min).toInt();
    final description = descriptions[index];
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Elysium.primary.fade(0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$value / $max',
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    color: Elysium.primary,
                  ),
                ),
              ),
            ],
          ),
          Slider(
            value: value.toDouble().clamp(min, max).toDouble(),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            label: descriptions[index],
            onChanged: (v) => onChanged(v.round()),
          ),
          Text(
            LocaleService.instance.text(description),
            style: const TextStyle(
              color: Elysium.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
