import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../models/scouting_entry.dart';
import '../models/user_model.dart';
import '../models/scouting_form_config.dart';
import '../models/scouting_v4.dart';
import '../models/team_model.dart';
import '../services/app_navigation.dart';
import '../services/auth_service.dart';
import '../services/current_event.dart';
import '../services/data_repository.dart';
import '../services/sync_service.dart';
import '../widgets/assignments_overview.dart';
import '../widgets/form_blocks.dart';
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
import '../widgets/app_back.dart';
import '../widgets/auto_direction_text_field.dart';
import '../widgets/assigned_match_card.dart';
import '../widgets/event_bar.dart';
import '../widgets/match_schedule_page.dart' as schedule;
import '../widgets/my_submissions_sheet.dart' as forms;
import '../widgets/role_shell.dart';
import '../widgets/scout_hub.dart';
import '../widgets/scout_match_picker.dart';
import '../widgets/start_position_picker.dart';
import '../widgets/profile_page.dart';
import '../services/match_assignment_service.dart';
import '../services/match_clock.dart';
import '../services/form_settings_service.dart';
import '../services/nexus_service.dart';
import '../services/pit_alert_service.dart';
import '../services/form_edit_service.dart';
import '../services/tba_service.dart';

class ScouterHomeScreen extends StatefulWidget {
  /// Inside another role's screen (the Strategy and Leader "Match Scouting"
  /// tabs): no app bar and no own back-button handling.
  final bool embedded;

  /// Scout only this competition (the Leader screen already chose it), with
  /// no competition list.
  final CompetitionInfo? competition;

  /// Show this submitted form as it was filled in (read-only), instead of
  /// scouting. [canEdit]: a Leader can correct it and save.
  final ScoutingEntry? review;
  final bool canEdit;

  const ScouterHomeScreen({
    super.key,
    this.embedded = false,
    this.competition,
    this.review,
    this.canEdit = false,
  });

  /// Opens [entry] in the match form layout.
  static Future<void> openForm(
    BuildContext context,
    ScoutingEntry entry, {
    bool canEdit = false,
  }) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ScouterHomeScreen(review: entry, canEdit: canEdit),
        ),
      );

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

  /// Free choice: pick a team first, then one of its matches.
  bool _byTeam = false;

  ScoutPickMode get _pickMode => !_selfPick
      ? ScoutPickMode.assigned
      : _byTeam
          ? ScoutPickMode.byTeam
          : ScoutPickMode.byMatch;

  /// Assigned / By match / By team, above the lists.
  Widget _modeSwitch() => ScoutModeSwitch(
        mode: _pickMode,
        onChanged: (mode) => setState(() {
          _selfPick = mode != ScoutPickMode.assigned;
          _byTeam = mode == ScoutPickMode.byTeam;
          _modeSet = true;
          _manualEntry = false;
        }),
      );

  /// Whether [_selfPick] was set from the role and assignments yet (the
  /// person may change it afterwards).
  bool _modeSet = false;

  /// Free choice, but the match is not in the schedule: choose the robot
  /// from all teams and type the match number.
  bool _manualEntry = false;

  /// A typed-in match is a practice match (V1.4.1).
  bool _manualPractice = false;
  TeamInfo? _team;
  final List<MatchAssignment> _myAssignments = [];
  MatchAssignment? _selectedAssignment;
  TbaMatch? _pickedMatch;
  int _year = CurrentEvent.instance.year;
  bool _loadingCompetitions = true;
  String? _assignmentError;

  int _step = 0;

  /// The furthest step reached in this form (the step bar can jump back to
  /// any step up to here).
  int _maxStep = 0;
  DateTime? _startedAt;

  final _matchController = TextEditingController();
  final _notesController = TextEditingController();

  bool _robotShowed = true;
  String _startZone = '';
  AutoV4 _auto = AutoV4();
  TeleopPhaseV4 _transition = TeleopPhaseV4(active: true);
  List<TeleopPhaseV4> _activePhases = _newActivePhases();
  List<TeleopPhaseV4> _inactivePhases = _newInactivePhases();
  EndgameV4 _endgame = EndgameV4();

  /// V1.4.7: Teleop is ONE step. Everything the robot did while its Hub was
  /// active (the Transition and the active shifts) goes in [_teleActive],
  /// everything while it was inactive in [_teleInactive].
  TeleopPhaseV4 _teleActive = TeleopPhaseV4(active: true);
  TeleopPhaseV4 _teleInactive = TeleopPhaseV4(active: false);

  /// How well the robot was driven, 1..5 (0 = not answered).
  int _driverSkill = 0;

  /// Reviewing a form from before V1.4.7: it keeps its shift by shift
  /// layout (Transition, Phase 1..4).
  bool _legacyTeleop = false;

  static List<TeleopPhaseV4> _newActivePhases() =>
      [TeleopPhaseV4(active: true), TeleopPhaseV4(active: true)];
  static List<TeleopPhaseV4> _newInactivePhases() =>
      [TeleopPhaseV4(active: false), TeleopPhaseV4(active: false)];

  bool _submitting = false;

  /// Review of a submitted form ([ScouterHomeScreen.review]).
  bool get _reviewing => widget.review != null;

  /// A Leader pressed Edit.
  bool _editing = false;
  bool get _readOnly => _reviewing && !_editing;

  /// Fills the form with the answers of the reviewed form.
  void _loadReview(ScoutingEntry e) {
    _competition = CompetitionInfo(
      id: e.competition,
      name: e.competition,
      teams: const [],
    );
    _team = TeamInfo.unlisted(e.teamNum);
    _selectedAssignment = MatchAssignment(
      competitionId: e.competition,
      matchLevel: e.matchLevel,
      setNumber: e.matchSet,
      matchNumber: e.matchNum,
      teamNumber: e.teamNum,
    );
    _selfPick = true;
    _robotShowed = e.robotShowed;
    final notes = e.notes.trim();
    _notesController.text = notes == 'Robot did not show up.' ? '' : notes;
    // Forms from before V1.4.7 open in the one-step Teleop layout too.
    final v4 = e.v4?.asCombined();
    if (v4 != null) {
      _startZone = v4.startZone;
      _auto = v4.auto;
      _legacyTeleop = !v4.combinedTeleop;
      _teleActive = v4.teleopActive;
      _teleInactive = v4.teleopInactive;
      _driverSkill = v4.driverSkill;
      _transition = v4.transition ?? TeleopPhaseV4(active: true);
      final active = v4.phases.where((p) => p.active).toList();
      final inactive = v4.phases.where((p) => !p.active).toList();
      _activePhases = [
        ...active.take(2),
        for (var i = active.length; i < 2; i++) TeleopPhaseV4(active: true),
      ];
      _inactivePhases = [
        ...inactive.take(2),
        for (var i = inactive.length; i < 2; i++) TeleopPhaseV4(active: false),
      ];
      _endgame = v4.endgame;
    }
    _step = 0;
    _maxStep = _lastStep;
  }

  /// Leader: saves the corrected form (it keeps its scouter).
  Future<void> _saveEdit() async {
    final original = widget.review!;
    if (_submitting) return;
    setState(() => _submitting = true);
    final entry = _buildEntry(
      id: original.id,
      uniqueKey: original.uniqueKey,
      scouterId: original.scouterId,
      scouterName: original.scouterName,
      createdAt: original.createdAt,
      duration: original.durationSeconds,
    );
    try {
      await FormEditService.saveMatch(entry);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('The form was saved.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(FormEditService.describe(e))),
      );
    }
  }

  /// The 2:40 match clock, started by the scouter when the match begins.
  /// It shows the time and period only; the page changes only with Next.
  DateTime? _clockStart;
  Timer? _clockTicker;

  /// The period the clock showed last (a new one vibrates once).
  int _clockStep = 0;

  /// Nexus times for the match being scouted, for the "Starts in about"
  /// countdown before the timer is started (Nexus has no live match clock,
  /// only an estimated start).
  NexusMatch? _nexus;
  String? _nexusKey;
  Timer? _nexusTicker;
  int _nexusTicks = 0;

  void _onNexusTick() {
    if (!mounted) return;
    final event = _competition;
    final number = _matchNum;
    if (_team == null ||
        _clockStart != null ||
        event == null ||
        number == null ||
        CompetitionRepository.isCustom(event.id)) {
      if (_nexus != null) setState(() => _nexus = null);
      _nexusKey = null;
      return;
    }
    final key = '${event.id}|$_matchLevel|$_matchSet|$number';
    if (key != _nexusKey || _nexusTicks++ % 20 == 0) {
      if (key != _nexusKey) {
        _nexusKey = key;
        _nexusTicks = 1;
        _nexus = null;
      }
      final level = _matchLevel, set = _matchSet;
      NexusService.instance.matchesFor(event.id).then((matches) {
        if (!mounted || _nexusKey != key) return;
        NexusMatch? found;
        for (final m in matches ?? const <NexusMatch>[]) {
          if (m.matches(level, set, number)) found = m;
        }
        setState(() => _nexus = found);
      });
    }
    // The countdown moves every second.
    if (_nexus != null) setState(() {});
  }

  /// "Starts in about 3:20 · On deck", or null without Nexus times.
  String? _nexusCountdown() {
    final start = _nexus?.startTime;
    if (start == null) return null;
    final left = start.difference(DateTime.now());
    final t = LocaleService.instance.text;
    // Old matches keep their times: show nothing once it surely ended.
    if (left < const Duration(minutes: -5) || left > const Duration(hours: 6)) {
      return null;
    }
    final status = _nexus!.status.isEmpty ? '' : ' · ${t(_nexus!.status)}';
    if (left <= Duration.zero) return '${t('Should start now')}$status';
    final h = left.inHours, m = left.inMinutes % 60, sec = left.inSeconds % 60;
    final time = h > 0
        ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}'
        : '$m:${sec.toString().padLeft(2, '0')}';
    return '${t('Starts in about')} \u2066$time\u2069$status';
  }

  Duration get _clockElapsed => _clockStart == null
      ? Duration.zero
      : DateTime.now().difference(_clockStart!);

  /// The scout stopped the clock: the Autonomous page does not start it
  /// again by itself (the start button still does).
  bool _clockStoppedByUser = false;

  void _startClock() {
    _clockTicker?.cancel();
    _clockStoppedByUser = false;
    setState(() {
      _clockStart = DateTime.now();
      _clockStep = MatchClock.firstStep;
    });
    _clockTicker =
        Timer.periodic(const Duration(milliseconds: 250), (_) => _onClock());
    // The match has started: go to Autonomous (if Pre-match is complete).
    if (_step == 0) _next();
  }

  void _stopClock() {
    _clockTicker?.cancel();
    _clockTicker = null;
    _clockStart = null;
    _clockStep = 0;
  }

  void _onClock() {
    if (!mounted || _team == null || _clockStart == null) {
      _stopClock();
      return;
    }
    final elapsed = _clockElapsed;
    final target = MatchClock.stepAt(elapsed);
    // V1.5: the timer only shows the time and the period. It never changes
    // the page: the scout moves on with Next. A new period vibrates once.
    setState(() {
      if (target != _clockStep) {
        _clockStep = target;
        HapticFeedback.mediumImpact();
      }
    });
    if (MatchClock.isOver(elapsed)) {
      _clockTicker?.cancel();
      _clockTicker = null;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.review case final review?) {
      _loadReview(review);
      return;
    }
    _competition = widget.competition;
    AppNavigation.homeRequests.addListener(_onHomeRequested);
    AppNavigation.scoutRequest.addListener(_onScoutRequest);
    FormSettingsService.instance.addListener(_onFormSettings);
    FormSettingsService.instance.load();
    TbaService.instance.refreshTick.addListener(_onTbaRefreshed);
    _loadCompetitions();
    _nexusTicker =
        Timer.periodic(const Duration(seconds: 1), (_) => _onNexusTick());
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScoutRequest());
  }

  void _onFormSettings() {
    if (mounted) setState(() {});
  }

  /// Whether the team shows the question [key] (Form Customization).
  bool _shows(String key) => FormSettingsService.instance.shows('match.$key');

  /// "Start scouting" from the match reminder: open the form of that match
  /// (unless another form is open).
  void _onScoutRequest() {
    final request = AppNavigation.scoutRequest.value;
    final competition = _competition;
    if (!mounted || request == null || request.isSuper) return;
    if (competition == null || competition.id != request.competitionId) return;
    AppNavigation.scoutRequest.value = null;
    if (_team != null) return;
    setState(() {
      _selfPick = false;
      _manualEntry = false;
      _selectedAssignment = request;
      _pickedMatch = null;
      _team = competition.teams
              .where((t) => t.number == request.teamNumber)
              .firstOrNull ??
          TeamInfo.unlisted(request.teamNumber);
      _resetForm();
    });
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
    } else if (widget.competition != oldWidget.competition) {
      // Same event, edited (name or teams): keep the form.
      setState(() => _competition = widget.competition);
    }
  }

  /// Home button: back to the competition list (not to the login screen).
  Future<void> _onHomeRequested() async {
    // Only the section on screen answers a second tap on its tab.
    if (!mounted || !TickerMode.getNotifier(context).value) return;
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
    AppNavigation.scoutRequest.removeListener(_onScoutRequest);
    FormSettingsService.instance.removeListener(_onFormSettings);
    TbaService.instance.refreshTick.removeListener(_onTbaRefreshed);
    _matchController.dispose();
    _notesController.dispose();
    _clockTicker?.cancel();
    _nexusTicker?.cancel();
    super.dispose();
  }

  void _resetForm() {
    _stopClock();
    _clockStoppedByUser = false;
    _teleActive = TeleopPhaseV4(active: true);
    _teleInactive = TeleopPhaseV4(active: false);
    _driverSkill = 0;
    _legacyTeleop = false;
    _step = 0;
    _maxStep = 0;
    _startedAt = DateTime.now();
    _matchController.clear();
    _notesController.clear();
    _robotShowed = true;
    _startZone = '';
    _auto = AutoV4();
    _transition = TeleopPhaseV4(active: true);
    _activePhases = _newActivePhases();
    _inactivePhases = _newInactivePhases();
    _endgame = EndgameV4();
  }

  /// The steps of the form, one per game period, in the order they happen.
  List<String> get _stepTitles {
    if (!_legacyTeleop) {
      return const ['Pre-match', 'Autonomous', 'Teleop', 'Endgame'];
    }
    final order = ScoutingV4Data.phaseOrder(
      allianceWon: _auto.allianceWon ?? false,
    );
    return [
      'Pre-match',
      'Autonomous',
      'Transition',
      for (var n = 0; n < order.length; n++)
        '${LocaleService.instance.text('Phase')} ${n + 1}',
      'Endgame',
    ];
  }

  int get _lastStep => _stepTitles.length - 1;

  /// Whether the back button has somewhere to go inside this screen.
  bool get _canGoBack =>
      _team != null ||
      _manualEntry ||
      (_competition != null && widget.competition == null);

  /// Something was entered in the open form.
  bool get _formTouched =>
      _maxStep > 0 ||
      _startZone.isNotEmpty ||
      !_robotShowed ||
      _notesController.text.isNotEmpty;

  /// Android back button / swipe: go up one level instead of closing the app.
  Future<void> _goBack() async {
    if (_reviewing) {
      if (_step > 0) {
        setState(() => _step--);
        return;
      }
      if (_editing) {
        final leave = await confirmDialog(
          context,
          title: 'Leave without saving?',
          message: 'Your changes to this form will be lost.',
          confirmLabel: 'Leave',
        );
        if (!leave || !mounted) return;
      }
      Navigator.of(context).pop();
      return;
    }
    if (_team != null && _step == 0 && _formTouched) {
      final leave = await confirmDialog(
        context,
        title: 'Leave this form?',
        message: 'The answers you entered for this match will be lost.',
        confirmLabel: 'Leave',
      );
      if (!leave || !mounted) return;
    }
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
  String get _matchLevel =>
      _selectedAssignment?.matchLevel ?? (_manualPractice ? 'pm' : 'qm');
  int get _matchSet => _selectedAssignment?.setNumber ?? 1;

  void _warn(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(LocaleService.instance.text(message))),
    );
  }

  /// The match of this form is valid (checked before leaving step 0).
  bool _matchOk() {
    if (_matchNum == null || _matchNum! <= 0) {
      _warn('Enter a valid match number first.');
      return false;
    }
    if (_limitedToAssignments &&
        (_selectedAssignment == null ||
            _selectedAssignment!.competitionId != _competition?.id)) {
      _warn('Choose a match assigned to you.');
      return false;
    }
    return true;
  }


  /// Step bar: jump to a step already reached.
  void _jumpTo(int step) {
    if (_reviewing) {
      setState(() => _step = step);
      return;
    }
    if (_step == 0 && step > 0) {
      if (!_matchOk()) return;
      if (_robotShowed && _startZone.isEmpty) {
        _warn('Tap the robot starting position on the field image.');
        return;
      }
    }
    setState(() => _step = step);
  }

  void _next() {
    if (_reviewing) {
      final last = _step == _lastStep || (_step == 0 && !_robotShowed);
      if (!last) {
        setState(() => _step++);
      } else if (_editing) {
        _saveEdit();
      } else {
        Navigator.of(context).maybePop();
      }
      return;
    }
    if (_step == 0) {
      if (!_matchOk()) return;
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
    // Only the shift by shift layout of older forms depends on who won
    // Autonomous.
    if (_legacyTeleop && _step == 1 && _auto.allianceWon == null) {
      _warn('Did the robot alliance win the autonomous period?');
      return;
    }
    if (_legacyTeleop && _step == _lastStep) {
      if (_auto.allianceWon == null) {
        // The clock can move past Autonomous before it was answered.
        setState(() => _step = 1);
        _warn('Did the robot alliance win the autonomous period?');
        return;
      }
    }
    if (_step < _lastStep) {
      setState(() {
        _step++;
        if (_step > _maxStep) _maxStep = _step;
      });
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
    if (!_legacyTeleop) {
      return ScoutingV4Data.combined(
        startZone: _startZone,
        auto: _auto,
        active: _teleActive,
        inactive: _teleInactive,
        endgame: _endgame,
        driverSkill: _driverSkill,
      );
    }
    final order = ScoutingV4Data.phaseOrder(
      allianceWon: _auto.allianceWon ?? false,
    );
    var activeIndex = 0;
    var inactiveIndex = 0;
    return ScoutingV4Data(
      startZone: _startZone,
      auto: _auto,
      transition: _transition,
      phases: [
        for (final active in order)
          active
              ? _activePhases[activeIndex++]
              : _inactivePhases[inactiveIndex++],
      ],
      endgame: _endgame,
      driverSkill: _driverSkill,
    );
  }

  /// "Send to Pit Scouting" was sent for this form.
  bool _pitSent = false;

  /// Asks the team's Strategy members and Leaders to visit this robot's pit
  /// after something unusual in this match (V1.5).
  Future<void> _sendToPit() async {
    final matchNum = _matchNum;
    final team = _team;
    final comp = _competition;
    if (matchNum == null || matchNum <= 0 || team == null || comp == null) {
      _warn('Enter a valid match number first.');
      return;
    }
    final t = LocaleService.instance.text;
    final send = await confirmDialog(
      context,
      title: 'Send to Pit Scouting?',
      message: LocaleService.instance.isHebrew
          ? 'חשבונות האסטרטגיה והמנהלים של הקבוצה יתבקשו לבקר בפיט של קבוצה \u2066${team.number}\u2069.'
          : 'Strategy members and Leaders will be asked to visit the pit of '
              'Team ${team.number}.',
      confirmLabel: 'Send',
    );
    if (!send || !mounted) return;
    final result = await PitAlertService.instance.send(
      competition: comp.id,
      matchLevel: _matchLevel,
      setNumber: _matchSet,
      matchNumber: matchNum,
      reportedTeam: team.number,
    );
    if (!mounted) return;
    if (result.ok) setState(() => _pitSent = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: m.Text(t(result.message))),
    );
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final matchNum = _matchNum;
    if (matchNum == null || matchNum <= 0) {
      setState(() => _step = 0);
      _warn('Enter a valid match number first.');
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

    final entry = _buildEntry(
      id: const Uuid().v4(),
      uniqueKey: uniqueKey,
      scouterId: user.id,
      scouterName: user.name,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      duration: duration,
    );

    bool synced = false;
    try {
      synced = await SyncService.instance.submitScouting(entry);
    } catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Could not save the form. Check your answers and try again.'),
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

  /// The form as a [ScoutingEntry] (a new form, or the corrected one).
  ScoutingEntry _buildEntry({
    required String id,
    required String uniqueKey,
    required String scouterId,
    required String scouterName,
    required String createdAt,
    required int duration,
  }) {
    final comp = _competition!;
    final team = _team!;
    final matchNum = _matchNum ?? 0;
    final showed = _robotShowed;
    final v4 = showed ? _buildV4() : null;
    return ScoutingEntry(
      id: id,
      uniqueKey: uniqueKey,
      competition: comp.id,
      scouterId: scouterId,
      scouterName: scouterName,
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
      driverSkill: v4?.driverSkillOutOf10 ?? 0,
      notes: showed ? _notesController.text.trim() : 'Robot did not show up.',
      v4Data: v4?.encode() ?? '',
      durationSeconds: duration,
      createdAt: createdAt,
      isSynced: !_reviewing ? false : true,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.review case final review?) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _goBack();
        },
        child: Scaffold(
          appBar: AppBar(
            title: Text(_editing ? 'Edit form' : 'Match form'),
            actions: [
              if (widget.canEdit && !_editing)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  onPressed: () => setState(() => _editing = true),
                  icon: const Icon(Icons.edit_rounded),
                  label: const Text('Edit'),
                ),
            ],
          ),
          body: Column(
            children: [
              FilledByBanner(
                name: review.scouterName,
                createdAt: review.createdAt,
                editing: _editing,
              ),
              Expanded(child: _wizard()),
            ],
          ),
        ),
      );
    }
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
              tooltip: LocaleService.instance.text('Submitted forms'),
              onPressed: () =>
                  showMySubmissionsSheet(context, superMode: false),
              icon: const Icon(Icons.history_rounded),
            ),
            IconButton(
              tooltip: LocaleService.instance.text('Account'),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const ProfilePage())),
              icon: const Icon(Icons.account_circle_rounded),
            ),
            IconButton(
              tooltip: LocaleService.instance.text('Match Schedule'),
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

  Widget _body() => BackHandler(
        enabled: widget.embedded && _canGoBack,
        onBack: _goBack,
        child: _content(),
      );

  /// Assignments in other events, for the empty to-do list of this one.
  Widget? _otherEventsHint() {
    final here = _competition?.id;
    final elsewhere = <String>{
      for (final a in _myAssignments)
        if (a.competitionId != here) a.competitionId,
    };
    if (elsewhere.isEmpty) return null;
    final events = [
      for (final c in _allCompetitions)
        if (elsewhere.contains(c.id)) c,
    ];
    if (events.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          const Text(
            'You have matches in another event:',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          for (final event in events)
            OutlinedButton.icon(
              onPressed: () => CurrentEvent.instance.openById(event.id),
              icon: const Icon(Icons.swap_horiz_rounded),
              label: material_text(
                '${LocaleService.instance.text('Switch to')} ${event.name}',
              ),
            ),
        ],
      ),
    );
  }

  /// The to-do list is still loading, or could not load.
  bool get _assignmentsPending =>
      _limitedToAssignments &&
      _myAssignments.isEmpty &&
      (_loadingCompetitions || _assignmentError != null);

  Widget _assignmentsStatus() => _loadingCompetitions
      ? const Center(child: CircularProgressIndicator())
      : EmptyState(
          icon: Icons.cloud_off_rounded,
          title: 'Could not load your assigned matches.',
          message: _assignmentError,
          action: FilledButton.icon(
            onPressed: _loadCompetitions,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        );

  Widget _content() => _competition == null
      ? _competitionMenu()
      : _team == null && _assignmentsPending
          ? _assignmentsStatus()
          : _team == null
              ? (_limitedToAssignments
                  ? AssignedMatchesPage(
                      competition: _competition!,
                      assignments: _myAssignments
                          .where((a) => a.competitionId == _competition!.id)
                          .toList(),
                      onBack: widget.competition != null
                          ? null
                          : () => setState(() => _competition = null),
                      emptyExtra: _otherEventsHint(),
                      header: _modeSwitch(),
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
                          header: _modeSwitch(),
                          byTeam: _byTeam,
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
              : FormFocusMarker(child: _wizard());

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
              title: Text(
                comp.name,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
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

  /// The match clock: a start button before the match, then the time left in
  /// the match and in the current period.
  Widget _clockBar() {
    final theme = Theme.of(context);
    if (_clockStart == null) {
      final countdown = _nexusCountdown();
      final button = SizedBox(
        height: 44,
        child: OutlinedButton.icon(
          onPressed: _startClock,
          icon: const Icon(Icons.timer_outlined),
          label: const Text('The match started: start the timer'),
        ),
      );
      if (countdown == null) return button;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Icon(Icons.schedule_rounded,
                    size: 18, color: Elysium.mutedOf(context)),
                const SizedBox(width: 6),
                Expanded(
                  child: material_text(
                    countdown,
                    style: TextStyle(
                      color: Elysium.mutedOf(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          button,
        ],
      );
    }
    final elapsed = _clockElapsed;
    final over = MatchClock.isOver(elapsed);
    final periodNames = _stepTitles.sublist(MatchClock.firstStep);
    final period = MatchClock.periodAt(elapsed);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? Elysium.darkRaisedNow
            : Elysium.surface2,
        borderRadius: BorderRadius.circular(Elysium.radius),
      ),
      child: Row(
        children: [
          Icon(Icons.timer_outlined,
              size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          material_text(
            MatchClock.format(MatchClock.remaining(elapsed)),
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: material_text(
              over
                  ? LocaleService.instance.text('Match over')
                  : '${period < periodNames.length ? LocaleService.instance.text(periodNames[period]) : ''}'
                      ' · ${MatchClock.format(MatchClock.periodRemaining(elapsed))}',
              style: TextStyle(color: Elysium.mutedOf(context)),
            ),
          ),
          IconButton(
            tooltip: LocaleService.instance.text('Stop the timer'),
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() {
              _stopClock();
              _clockStoppedByUser = true;
            }),
            icon: const Icon(Icons.stop_rounded),
          ),
        ],
      ),
    );
  }

  Widget _wizard() {
    final team = _team!;
    final titles = _stepTitles;
    final last = _step == _lastStep || (_step == 0 && !_robotShowed);
    final theme = Theme.of(context);
    final match = _matchNum;
    // V1.5: the Autonomous page starts the match clock as soon as it shows
    // (if it was not started already).
    if (_step == MatchClock.firstStep &&
        _clockStart == null &&
        !_clockStoppedByUser &&
        _robotShowed &&
        !_reviewing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _step == MatchClock.firstStep &&
            _clockStart == null &&
            !_clockStoppedByUser &&
            !_reviewing) {
          _startClock();
        }
      });
    }
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  TeamLogo(team: team, size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        material_text(
                          '${LocaleService.instance.text('Team')} ${team.number}'
                          '${team.name.isEmpty || team.name == '${team.number}' ? '' : ' · ${team.name}'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        if (match != null && match > 0)
                          material_text(
                            '${LocaleService.instance.text('Match')} $match',
                            style: const TextStyle(
                              color: Elysium.muted,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  material_text(
                    '${_step + 1}/${titles.length}',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // The steps: tap one you already reached to jump back to it.
              Row(
                children: [
                  for (var i = 0; i < titles.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: i <= _maxStep && i != _step
                            ? () => _jumpTo(i)
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 6,
                          ),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            height: 6,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(6),
                              color: i == _step
                                  ? theme.colorScheme.primary
                                  : i <= _maxStep
                                      ? theme.colorScheme.primary.fade(0.4)
                                      : theme.dividerColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                titles[_step],
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (_robotShowed && !_reviewing) ...[
                const SizedBox(height: 8),
                _clockBar(),
              ],
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            // Review: the answers as they were filled in, not changeable.
            child: AbsorbPointer(absorbing: _readOnly, child: _stepBody()),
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // V1.5: ask Strategy / Leaders to visit this robot's pit.
                if (last && _step == _lastStep && !_reviewing) ...[
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: OutlinedButton.icon(
                      onPressed: _pitSent ? null : _sendToPit,
                      icon: Icon(
                        _pitSent
                            ? Icons.check_rounded
                            : Icons.build_circle_outlined,
                      ),
                      label: Text(
                        _pitSent
                            ? 'Sent to Pit Scouting'
                            : 'Send to Pit Scouting',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: OutlinedButton.icon(
                      onPressed: _goBack,
                      icon: Icon(
                        _step > 0
                            ? Icons.arrow_back_rounded
                            : Icons.swap_horiz_rounded,
                      ),
                      // One line on narrow phones (shrinks instead of wrapping).
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _step > 0
                              ? 'Back'
                              : _reviewing
                                  ? 'Close'
                                  : 'Change robot',
                          maxLines: 1,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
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
                        !last
                            ? Icons.arrow_forward_rounded
                            : _readOnly
                                ? Icons.check_rounded
                                : Icons.cloud_upload_rounded,
                      ),
                      label: Text(
                        !last
                            ? 'Next'
                            : _readOnly
                                ? 'Close'
                                : _editing
                                    ? (_submitting
                                        ? 'Saving...'
                                        : 'Save changes')
                                    : (_submitting
                                        ? 'Submitting...'
                                        : 'Submit'),
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                ),
              ],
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
          backgroundColor: dark ? Elysium.darkRaisedNow : Elysium.surface2,
          showCheckmark: false,
          side: BorderSide(
            color: selected
                ? theme.colorScheme.primary
                : dark
                    ? Elysium.darkLine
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
    final phases = ScoutingV4Data.phaseOrder(
      allianceWon: _auto.allianceWon ?? false,
    );
    if (_step == 0) return _preMatchStep();
    if (_step == 1) return _autoStep();
    if (!_legacyTeleop) return _step == 2 ? _teleopStep() : _endgameStep();
    if (_step == 2) return _transitionStep(phases);
    final n = _step - 3;
    if (n < phases.length) return _phaseStep(phases, n);
    return _endgameStep();
  }

  /// The phase object of phase [n] (active and inactive phases are kept in
  /// separate lists, in the order they are played).
  TeleopPhaseV4 _phaseAt(List<bool> order, int n) {
    final active = order[n];
    var index = 0;
    for (var i = 0; i < n; i++) {
      if (order[i] == active) index++;
    }
    return active ? _activePhases[index] : _inactivePhases[index];
  }

  Widget _transitionStep(List<bool> order) {
    final won = _auto.allianceWon ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _phaseHeader('Hub active for both alliances', Elysium.accent),
        const SizedBox(height: 8),
        ElysiumCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                won
                    ? 'Alliance won autonomous: the order is'
                    : 'Alliance did not win autonomous: the order is',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                won
                    ? ScoutingFormConfig.sequenceWon
                    : ScoutingFormConfig.sequenceLost,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        _gap,
        ..._activePhaseFields(_transition),
      ],
    );
  }

  Widget _phaseStep(List<bool> order, int n) {
    final active = order[n];
    final phase = _phaseAt(order, n);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _phaseHeader(
          active
              ? 'Hub active for this alliance'
              : 'Hub inactive for this alliance',
          active ? Elysium.success : Elysium.warning,
        ),
        const SizedBox(height: 8),
        ...(active ? _activePhaseFields(phase) : _inactivePhaseFields(phase)),
      ],
    );
  }

  /// V1.4.7: the whole Teleop on one page: what the robot did while its Hub
  /// was active, then while it was inactive.
  Widget _teleopStep() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _phaseHeader('While the Hub was active', Elysium.success),
          const SizedBox(height: 4),
          Text(
            'The Transition and the shifts when this alliance could score.',
            style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13),
          ),
          const SizedBox(height: 10),
          ..._activePhaseFields(_teleActive, wholeTeleop: true),
          const SizedBox(height: 24),
          _phaseHeader('While the Hub was inactive', Elysium.warning),
          const SizedBox(height: 4),
          Text(
            'The shifts when only the other alliance could score.',
            style: TextStyle(color: Elysium.mutedOf(context), fontSize: 13),
          ),
          const SizedBox(height: 10),
          ..._inactivePhaseFields(_teleInactive, wholeTeleop: true),
        ],
      );

  Widget _driverSkillCard() {
    const descriptions = ScoutingFormConfig.driverSkillDescriptions;
    final theme = Theme.of(context);
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'How well was the robot driven?',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var level = 1; level <= descriptions.length; level++) ...[
                if (level > 1) const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: _driverSkill == level
                        ? FilledButton(
                            style: FilledButton.styleFrom(
                              padding: EdgeInsets.zero,
                            ),
                            // Tapping the chosen level again clears it.
                            onPressed: () => setState(() => _driverSkill = 0),
                            child: material_text(
                              '$level',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          )
                        : OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: () =>
                                setState(() => _driverSkill = level),
                            child: material_text(
                              '$level',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _driverSkill == 0
                ? '1 = poor, 5 = excellent.'
                : descriptions[_driverSkill - 1],
            style: TextStyle(
              color: _driverSkill == 0
                  ? Elysium.mutedOf(context)
                  : theme.colorScheme.primary,
              fontWeight: _driverSkill == 0 ? null : FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _endgameStep() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._endgameFields(_endgame),
          // Older forms had no driver rating: a review shows none.
          if (_shows('driverSkill') && (!_reviewing || _driverSkill > 0)) ...[
            const SizedBox(height: 18),
            _driverSkillCard(),
          ],
          if (_shows('notes')) ...[
            const SizedBox(height: 18),
            AutoDirectionTextField(
              controller: _notesController,
              minLines: 3,
              maxLines: 10,
              decoration: InputDecoration(
                labelText: LocaleService.instance.text('Notes about the match'),
                hintMaxLines: 3,
                hintText: LocaleService.instance.text(
                  'Add notes about the robot or match...',
                ),
                alignLabelWithHint: true,
              ),
            ),
          ],
        ],
      );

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
        else ...[
          PracticeSwitch(
            practice: _manualPractice,
            onChanged: (v) => setState(() => _manualPractice = v),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _matchController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: LocaleService.instance.text(
                _manualPractice ? 'Practice match number' : 'Match Number',
              ),
              hintMaxLines: 3,
              hintText: LocaleService.instance.text('e.g., 14'),
              prefixIcon: const Icon(Icons.tag_rounded),
            ),
          ),
        ],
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
          if (_shows('auto.cycles')) ...[
            _gap,
            ResponsiveCounterPad(
              label: 'Number of cycles',
              value: auto.cycles,
              accentColor: Elysium.accent,
              onChanged: (v) => setState(() => auto.cycles = v),
            ),
          ],
          if (_shows('auto.ballsShot')) ...[
            _gap,
            _ballsCounter(
              'Number of balls shot by the robot',
              auto.ballsShot,
              (v) => setState(() => auto.ballsShot = v),
            ),
          ],
          if (_shows('auto.collected')) _gap,
          if (_shows('auto.collected'))
            _yesNo(
              'Did the robot collect balls during the autonomous period?',
              auto.collected,
              (value) => setState(() => auto.collected = value),
            ),
          if (auto.collected && _shows('auto.collected')) ...[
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
          if (_shows('auto.climbed')) ...[
            _gap,
            _yesNo(
              'Did the robot climb?',
              auto.climbed,
              (value) => setState(() => auto.climbed = value),
            ),
          ],
          if (auto.climbed && _shows('auto.climbed')) ...[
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

  /// Phase title with a short line in the phase color under it.
  Widget _phaseHeader(String title, Color color) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: 32,
              height: 3,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      );

  /// [wholeTeleop]: the questions are about the whole Teleop while the Hub
  /// was active (V1.4.7), not about one shift.
  List<Widget> _activePhaseFields(
    TeleopPhaseV4 phase, {
    bool wholeTeleop = false,
  }) =>
      [
        if (_shows('phase.scored')) ...[
          _yesNo(
            wholeTeleop
                ? 'Did the robot score while the Hub was active?'
                : 'Did the robot score during this phase?',
            phase.scored,
            (value) => setState(() => phase.scored = value),
          ),
          if (phase.scored) ...[
            _gap,
            _ballsCounter(
              wholeTeleop
                  ? 'How many balls were shot in Teleop?'
                  : 'How many balls were shot?',
              phase.ballsShot,
              (v) => setState(() => phase.ballsShot = v),
            ),
          ],
          _gap,
        ],
        if (_shows('phase.collectSources')) ...[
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
        ],
        if (_shows('phase.defended')) ...[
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
        ],
        if (_shows('phase.facedDefense')) ...[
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
        ],
      ];

  List<Widget> _inactivePhaseFields(
    TeleopPhaseV4 phase, {
    bool wholeTeleop = false,
  }) =>
      [
        if (!_shows('inactive.actions'))
          Text(
            wholeTeleop
                ? 'Nothing to fill in here.'
                : 'Nothing to fill in for this shift.',
            style: TextStyle(color: Elysium.mutedOf(context)),
          )
        else
          ElysiumCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  wholeTeleop
                      ? 'What did the robot do while the Hub was inactive?'
                      : 'What did the robot do during this phase?',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  'Select all that apply.',
                  style: TextStyle(color: Elysium.mutedOf(context)),
                ),
                const SizedBox(height: 10),
                _chips(
                  ScoutingFormConfig.inactiveActions,
                  phase.actions.contains,
                  (action) => setState(() => phase.toggleAction(action)),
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
            wholeTeleop
                ? 'How many balls were delivered in Teleop?'
                : 'How many balls were delivered?',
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
    final showActions = _shows('endgame.actions');
    final showClimb = _shows('endgame.climbed');
    return [
      if (showActions)
        ElysiumCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'What did the robot do during the Endgame?',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              _chips(actions, isOn, toggle),
            ],
          ),
        ),
      if (endgame.shot && showActions) ...[
        _gap,
        _ballsCounter(
          'How many balls were shot?',
          endgame.ballsShot,
          (v) => setState(() => endgame.ballsShot = v),
        ),
      ],
      if (endgame.defense && showActions) ...[
        _gap,
        _scaleSlider(
          'How effective was the defense?',
          endgame.defenseEffectiveness,
          5,
          ScoutingFormConfig.defenseDescriptions,
          (v) => setState(() => endgame.defenseEffectiveness = v),
        ),
      ],
      if (endgame.delivery && showActions) ...[
        _gap,
        _ballsCounter(
          'How many balls were delivered?',
          endgame.ballsDelivered,
          (v) => setState(() => endgame.ballsDelivered = v),
        ),
      ],
      if (showClimb) ...[
        if (showActions) _gap,
        _yesNo(
          'Did the robot climb?',
          endgame.climbed,
          (value) => setState(() => endgame.climbed = value),
        ),
      ],
      if (endgame.climbed && showClimb) ...[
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
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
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
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            _chipGroup(ScoutingFormConfig.climbLevels, selected, onPick),
          ],
        ),
      );

  Widget _yesNo(String title, bool? value, ValueChanged<bool> onChanged) {
    return YesNoBlocks(title: title, value: value, onChanged: onChanged);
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
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '$value / $max',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  fontFeatures: [FontFeature.tabularFigures()],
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

/// A Scouter's home: scouting (the to-do list first), the schedule and their
/// own forms.
class ScouterShell extends StatelessWidget {
  const ScouterShell({super.key});

  @override
  Widget build(BuildContext context) => RoleShell(
        destinations: [
          ShellDestination(
            icon: Icons.sports_score_outlined,
            selectedIcon: Icons.sports_score_rounded,
            label: 'Scout',
            builder: (_) => const ScoutHub(kinds: [ScoutKind.match]),
          ),
          ShellDestination(
            icon: Icons.calendar_month_outlined,
            selectedIcon: Icons.calendar_month_rounded,
            label: 'Schedule',
            builder: (_) => WithCurrentEvent(
              builder: (_, competition) =>
                  ScheduleSection(competition: competition),
            ),
          ),
          ShellDestination(
            icon: Icons.history_outlined,
            selectedIcon: Icons.history_rounded,
            label: 'My forms',
            eventBar: false,
            builder: (_) => const forms.MySubmissionsList(),
          ),
        ],
      );
}

/// Plain (not translated) text, for text built from translated parts.
// ignore: non_constant_identifier_names
Widget material_text(
  String text, {
  TextStyle? style,
  int? maxLines,
  TextDirection? textDirection,
}) =>
    m.Text(
      text,
      style: style,
      maxLines: maxLines,
      textDirection: textDirection,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
