import 'package:flutter/material.dart' hide Text;
import 'package:uuid/uuid.dart';

import '../models/form_entries.dart';
import '../models/form_file.dart';
import '../models/scouting_form_config.dart';
import '../models/super_scouting_entry.dart';
import '../models/super_scouting_v5.dart';
import '../models/team_model.dart';
import '../services/app_navigation.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/form_drafts.dart';
import '../services/form_edit_service.dart';
import '../services/form_library.dart';
import '../services/form_settings_service.dart';
import '../services/local_db_service.dart';
import '../services/locale_service.dart';
import '../services/match_assignment_service.dart';
import '../services/saved_first.dart';
import '../services/schedule_service.dart';
import '../services/sync_service.dart';
import '../services/tba_service.dart';
import 'form_blocks.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'auto_direction_text_field.dart';
import 'localized_text.dart';
import 'app_back.dart';
import 'assigned_match_card.dart';
import 'scout_match_picker.dart';
import 'question_form.dart';
import 'responsive_counter_pad.dart';
import 'team_picker.dart';

/// Super Scouting for one fixed competition: match (heat) -> robot of that
/// match -> form -> submit. The matches a Leader assigned to this Super
/// Scout are listed first. Used as a tab by the Leader and by the Strategy
/// role.
///
/// [onExit] is called by the match list's back button (e.g. to return to the
/// competition list); it does nothing by default.
class SuperScoutingPage extends StatefulWidget {
  final CompetitionInfo competition;
  final VoidCallback? onExit;

  /// Show this submitted report as it was filled in (read-only).
  /// [canEdit]: a Leader can correct it and save.
  final SuperScoutingEntry? review;
  final bool canEdit;

  const SuperScoutingPage({
    super.key,
    required this.competition,
    this.onExit,
    this.review,
    this.canEdit = false,
  });

  /// Opens [entry] in the Super Scouting form layout.
  static Future<void> openForm(
    BuildContext context,
    SuperScoutingEntry entry, {
    bool canEdit = false,
  }) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _SuperReviewScreen(entry: entry, canEdit: canEdit),
        ),
      );

  @override
  State<SuperScoutingPage> createState() => _SuperScoutingPageState();
}

class _SuperScoutingPageState extends State<SuperScoutingPage>
    with AutomaticKeepAliveClientMixin {
  TbaMatch? _match;
  TeamInfo? _team;
  DateTime? _startedAt;

  List<TbaMatch> _matches = [];
  List<MatchAssignment> _assignments = [];

  /// To-do list / by match / by team (null: the to-do list when there is
  /// one).
  ScoutPickMode? _mode;
  bool _loadingMatches = true;
  bool _submitting = false;
  SuperV5Data _form = SuperV5Data();

  final _shootingNote = TextEditingController();
  final _defensiveNote = TextEditingController();
  final _facesDefenseNote = TextEditingController();
  final _brokeNote = TextEditingController();
  final _collectionNote = TextEditingController();
  final _defenseNotes = TextEditingController();
  final _drivingNotes = TextEditingController();
  final _generalNotes = TextEditingController();
  final _conclusions = TextEditingController();
  final _foulsNote = TextEditingController();

  // Keeps what has been typed when the user switches to another tab.
  @override
  bool get wantKeepAlive => true;

  /// Review of a submitted report ([SuperScoutingPage.review]).
  bool get _reviewing => widget.review != null;
  bool _editing = false;
  bool get _readOnly => _reviewing && !_editing;

  void _loadReview(SuperScoutingEntry e) {
    final data = e.v5 ?? SuperV5Data();
    _form = data;
    _team = TeamInfo.unlisted(e.teamNum);
    _match = TbaMatch(
      key: '',
      competitionKey: e.competition,
      matchLevel: data.matchLevel,
      matchNumber: data.matchNumber,
      setNumber: data.matchSet,
      redTeams: const [],
      blueTeams: const [],
      scheduledAt: null,
      redScore: null,
      blueScore: null,
    );
    _shootingNote.text = data.shootingNote;
    _defensiveNote.text = data.defensiveNote;
    _facesDefenseNote.text = data.facesDefenseNote;
    _brokeNote.text = data.brokeNote;
    _collectionNote.text = data.collectionTechnique;
    _defenseNotes.text = data.defenseNotes;
    _drivingNotes.text = data.drivingNotes;
    _generalNotes.text = data.generalNotes;
    _conclusions.text = data.conclusions;
    _foulsNote.text = data.foulsNote;
    _loadingMatches = false;
  }

  @override
  void initState() {
    super.initState();
    if (widget.review case final review?) {
      _loadReview(review);
      return;
    }
    TbaService.instance.refreshTick.addListener(_loadMatches);
    ScheduleService.instance.changed.addListener(_loadMatches);
    AppNavigation.scoutRequest.addListener(_onScoutRequest);
    FormSettingsService.instance.addListener(_onFormSettings);
    FormSettingsService.instance.load();
    _loadMatches();
  }

  void _onFormSettings() {
    if (mounted) setState(() {});
  }

  /// "Start scouting" from the match reminder: open that match (and the
  /// robot, when one was assigned), unless a report is open.
  void _onScoutRequest() {
    final request = AppNavigation.scoutRequest.value;
    if (!mounted || request == null || !request.isSuper) return;
    if (request.competitionId != widget.competition.id) return;
    if (_loadingMatches) return; // tried again once the matches are loaded
    AppNavigation.scoutRequest.value = null;
    if (_team != null) return;
    final match = _matches
        .where((m) =>
            m.matchLevel == request.matchLevel &&
            m.setNumber == request.setNumber &&
            m.matchNumber == request.matchNumber)
        .firstOrNull;
    setState(() => _match = match ??
        _unlistedMatch(
            request.matchLevel, request.setNumber, request.matchNumber));
    if (request.hasTeam) _startForm(_teamInfo(request.teamNumber));
  }

  @override
  void didUpdateWidget(covariant SuperScoutingPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.competition.id != widget.competition.id) {
      // Another event was chosen: never carry the old match / answers over.
      _clearForm();
      _team = null;
      _match = null;
      _loadMatches();
    }
  }

  Future<void> _loadMatches() async {
    final competitionId = widget.competition.id;
    setState(() => _loadingMatches = true);
    List<TbaMatch> matches;
    try {
      matches = await freshOrSaved(
        ScheduleService.instance.matchesFor(competitionId),
        () => ScheduleService.instance.cachedMatchesFor(competitionId),
      );
    } catch (_) {
      matches = await ScheduleService.instance.cachedMatchesFor(competitionId);
    }
    List<MatchAssignment> ofEvent(List<MatchAssignment> all) => [
          for (final a in all)
            if (a.competitionId == competitionId && a.isSuper) a,
        ];
    // Leaders can be assigned Super Scouting too (V1.4.4).
    var assignments = <MatchAssignment>[];
    try {
      assignments = await freshOrSaved(
        MatchAssignmentService.instance.loadMine(refresh: true),
        MatchAssignmentService.instance.loadSaved,
        onLate: (fresh) {
          if (!mounted || competitionId != widget.competition.id) return;
          setState(() => _assignments = ofEvent(fresh));
        },
      );
    } catch (_) {
      try {
        assignments = await MatchAssignmentService.instance.loadMine();
      } catch (_) {}
    }
    if (!mounted || competitionId != widget.competition.id) return;
    setState(() {
      _matches = matches;
      _assignments = ofEvent(assignments);
      _loadingMatches = false;
    });
    _onScoutRequest();
  }

  MatchAssignment? _assignmentFor(TbaMatch match) {
    for (final a in _assignments) {
      if (a.matches(
        competitionId: widget.competition.id,
        matchLevel: match.matchLevel,
        setNumber: match.setNumber,
        matchNumber: match.matchNumber,
      )) {
        return a;
      }
    }
    return null;
  }

  /// Robots of [match] this account already wrote a report for.
  Set<int> _doneIn(TbaMatch match) {
    final me = AuthService.instance.currentUser?.id;
    return {
      for (final e in DataRepository.instance.superScouting)
        if (e.scouterId == me &&
            e.competition == widget.competition.id &&
            e.isForMatch(
              matchLevel: match.matchLevel,
              matchSet: match.setNumber,
              matchNumber: match.matchNumber,
            ))
          e.teamNum,
    };
  }

  TeamInfo _teamInfo(int number) =>
      widget.competition.teams.where((t) => t.number == number).firstOrNull ??
      TeamInfo.unlisted(number);

  /// V2.3: the questions of this event's game, and the unfinished form of
  /// this match and robot. Fixed while the form is open.
  TeamForm? _formFile;
  FormDraft? _draft;

  void _startForm(TeamInfo team) => setState(() {
        _clearForm(); // never carry the previous robot's answers over
        _team = team;
        _startedAt = DateTime.now();
        final match = _match!;
        final library = FormLibrary.instance;
        _draft = FormDrafts.instance[FormDraft.keyOf(
          FormKind.superScouting,
          widget.competition.id,
          match.matchLevel,
          match.setNumber,
          match.matchNumber,
          team.number,
        )];
        _formFile = (_draft == null
                ? null
                : library.formOfDraft(_draft!.formRef, _draft!.extraRef)) ??
            library.formFor(FormKind.superScouting, widget.competition.id);
      });

  void _continueDraft(FormDraft draft) {
    setState(
      () => _match = _matches
              .where((m) =>
                  m.matchLevel == draft.level &&
                  m.setNumber == draft.set &&
                  m.matchNumber == draft.number)
              .firstOrNull ??
          _unlistedMatch(draft.level, draft.set, draft.number),
    );
    _startForm(_teamInfo(draft.team));
  }

  /// Sends a V2.3 report. Throws when it could not be saved on the device.
  Future<bool> _send(FormAnswers answers, int seconds) async {
    final user = AuthService.instance.currentUser;
    final team = _team, match = _match, form = _formFile;
    if (user == null || team == null || match == null || form == null) {
      return false;
    }
    final uniqueKey = SuperScoutingEntry.buildUniqueKey(
      competition: widget.competition.id,
      teamNum: team.number,
      scouterId: user.id,
      matchLevel: match.matchLevel,
      matchSet: match.setNumber,
      matchNumber: match.matchNumber,
    );
    if (!await _mayReplace(uniqueKey, team, match) || !mounted) return false;
    final entry = superEntry(
      form,
      answers,
      FormStamp(
        id: const Uuid().v4(),
        uniqueKey: uniqueKey,
        competition: widget.competition.id,
        scouterId: user.id,
        scouterName: user.name,
        team: team.number,
        seconds: seconds,
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      (
        level: match.matchLevel,
        set: match.setNumber,
        number: match.matchNumber,
      ),
    );
    final synced = await SyncService.instance.submitSuperScouting(entry);
    if (mounted) _sent(team, match, synced);
    return true;
  }

  /// Asks before a second report about the same robot and match.
  Future<bool> _mayReplace(
      String uniqueKey, TeamInfo team, TbaMatch match) async {
    if (!DataRepository.instance.superScouting
        .any((e) => e.uniqueKey == uniqueKey)) {
      return true;
    }
    return confirmDialog(
      context,
      title: 'Report already exists',
      message:
          'You already wrote a Super Scouting report for Team ${team.number} in ${match.title}. Replace it?',
      confirmLabel: 'Replace',
    );
  }

  /// Back to the to-do list (or the match list), ready for the next one.
  void _sent(TeamInfo team, TbaMatch match, bool synced) {
    setState(() {
      _submitting = false;
      _team = null;
      _match = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          synced
              ? 'Super Scouting for Team ${team.number} (${match.title}) saved & synced!'
              : 'Saved on this device. It will upload when internet returns.',
        ),
      ),
    );
  }

  /// No schedule loaded (e.g. offline): type the match number (a
  /// qualification or a practice match) and pick the robot from every team
  /// of the competition.
  Future<void> _enterMatchManually() async {
    final match = await askMatchNumber(context);
    if (match == null || !mounted) return;
    setState(() => _match = _unlistedMatch(match.level, 1, match.number));
  }

  /// A match that is not in the schedule on this device.
  TbaMatch _unlistedMatch(String level, int set, int number) => TbaMatch(
        key: '${widget.competition.id}_$level$number',
        competitionKey: widget.competition.id,
        matchLevel: level,
        matchNumber: number,
        setNumber: set,
        redTeams: const [],
        blueTeams: const [],
        scheduledAt: null,
        redScore: null,
        blueScore: null,
      );

  @override
  void dispose() {
    TbaService.instance.refreshTick.removeListener(_loadMatches);
    ScheduleService.instance.changed.removeListener(_loadMatches);
    AppNavigation.scoutRequest.removeListener(_onScoutRequest);
    FormSettingsService.instance.removeListener(_onFormSettings);
    _shootingNote.dispose();
    _defensiveNote.dispose();
    _facesDefenseNote.dispose();
    _brokeNote.dispose();
    _collectionNote.dispose();
    _defenseNotes.dispose();
    _drivingNotes.dispose();
    _generalNotes.dispose();
    _conclusions.dispose();
    _foulsNote.dispose();
    super.dispose();
  }

  void _clearForm() {
    _form = SuperV5Data();
    _shootingNote.clear();
    _defensiveNote.clear();
    _facesDefenseNote.clear();
    _brokeNote.clear();
    _collectionNote.clear();
    _defenseNotes.clear();
    _drivingNotes.clear();
    _generalNotes.clear();
    _conclusions.clear();
    _foulsNote.clear();
  }

  Future<void> _submit() async {
    if (_submitting || _team == null || _match == null) return;
    if (_reviewing) return _saveEdit();
    final user = AuthService.instance.currentUser!;
    final comp = widget.competition;
    final team = _team!;
    final match = _match!;

    final uniqueKey = SuperScoutingEntry.buildUniqueKey(
      competition: comp.id,
      teamNum: team.number,
      scouterId: user.id,
      matchLevel: match.matchLevel,
      matchSet: match.setNumber,
      matchNumber: match.matchNumber,
    );
    if (!await _mayReplace(uniqueKey, team, match)) return;
    setState(() => _submitting = true);

    final duration = _startedAt == null
        ? 90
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
      synced = await SyncService.instance.submitSuperScouting(entry);
    } catch (_) {
      // The report stays open with its answers (V3.1: it used to be cleared).
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(FormNotSaved.message)),
      );
      return;
    }

    _clearForm();
    if (mounted) _sent(team, match, synced);
  }

  /// Leader: saves the corrected report (it keeps its scouter).
  Future<void> _saveEdit() async {
    final original = widget.review!;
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
      await FormEditService.saveSuper(entry);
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

  SuperScoutingEntry _buildEntry({
    required String id,
    required String uniqueKey,
    required String scouterId,
    required String scouterName,
    required String createdAt,
    required int duration,
  }) {
    final comp = widget.competition;
    final team = _team!;
    final match = _match!;
    final form = _form
      ..shootingNote = _shootingNote.text
      ..defensiveNote = _defensiveNote.text
      ..facesDefenseNote = _facesDefenseNote.text
      ..brokeNote = _brokeNote.text
      ..collectionTechnique = _collectionNote.text
      ..defenseNotes = _defenseNotes.text
      ..drivingNotes = _drivingNotes.text
      ..generalNotes = _generalNotes.text
      ..conclusions = _conclusions.text
      ..foulsNote = _foulsNote.text
      ..matchLevel = match.matchLevel
      ..matchSet = match.setNumber
      ..matchNumber = match.matchNumber;
    final legacy = form.legacyColumns();

    return SuperScoutingEntry(
      id: id,
      uniqueKey: uniqueKey,
      competition: comp.id,
      scouterId: scouterId,
      scouterName: scouterName,
      teamNum: team.number,
      auto: legacy['auto']!,
      autoExitPath: legacy['autoExitPath']!,
      bps: legacy['bps']!,
      shootingLimits: legacy['shootingLimits']!,
      missPercent: legacy['missPercent']!,
      intakeSpeed: legacy['intakeSpeed']!,
      robotCap: legacy['RobotCap']!,
      robotLimits: legacy['robotLimits']!,
      driverSkills: legacy['driverSkills']!,
      penalties: legacy['penalties']!,
      bumpSpeed: legacy['bumpSpeed']!,
      driverTechnique: legacy['DriverTechnique']!,
      defenceStyle: legacy['defenceStyle']!,
      shootingWhileMoving: legacy['shootingWhileMoving']!,
      climbCapability: legacy['climbCapability']!,
      v5Data: form.encode(),
      durationSeconds: duration,
      createdAt: createdAt,
      isSynced: _reviewing,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // required by AutomaticKeepAliveClientMixin
    if (_reviewing) {
      // A Leader who changed the report confirms before leaving.
      return PopScope(
        canPop: !_editing,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final navigator = Navigator.of(context);
          final leave = await confirmDialog(
            context,
            title: 'Leave without saving?',
            message: 'Your changes to this form will be lost.',
            confirmLabel: 'Leave',
          );
          if (leave) navigator.pop();
        },
        child: _page(),
      );
    }
    // Back button: form -> robots -> matches.
    return BackHandler(
      enabled: _match != null,
      onBack: () {
        if (_team != null) {
          _leaveForm();
        } else {
          setState(() => _match = null);
        }
      },
      child: _page(),
    );
  }

  /// Back from the form to the robots, after asking.
  /// (V2.3 keeps an unfinished form, so nothing is lost).
  Future<void> _leaveForm() async {
    final leave = _formFile != null ||
        await confirmDialog(
          context,
          title: 'Leave this form?',
          message: 'The answers you entered for this match will be lost.',
          confirmLabel: 'Leave',
        );
    if (leave && mounted) {
      setState(() {
        _team = null;
        _match = null; // back to the list it was chosen from
      });
    }
  }

  Widget _page() {
    final theme = Theme.of(context);
    if (_match == null) return _matchList();
    if (_team == null) {
      if (_match!.allTeams.isEmpty) {
        // Match typed by hand: any team of the competition.
        return TeamPicker(
          competition: widget.competition,
          accent: Elysium.primary,
          onBack: () => setState(() => _match = null),
          onSelected: _startForm,
        );
      }
      return _robotPicker(_match!);
    }

    final team = _team!;
    if (_reviewing) return _reviewView(team);
    if (_formFile case final form?) {
      final match = _match!;
      return FormFocusMarker(
        child: QuestionForm(
          key: ValueKey('${match.key}|${team.number}'),
          kind: FormKind.superScouting,
          competition: widget.competition,
          team: team,
          match: (
            level: match.matchLevel,
            set: match.setNumber,
            number: match.matchNumber,
          ),
          red: match.redTeams.contains(team.number)
              ? true
              : match.blueTeams.contains(team.number)
                  ? false
                  : null,
          form: form,
          draft: _draft,
          onLeave: _leaveForm,
          onSubmit: _send,
        ),
      );
    }
    return FormFocusMarker(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(bottom: BorderSide(color: theme.dividerColor)),
            ),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: _leaveForm,
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: const Text('Back'),
                ),
                TeamLogo(team: team, size: 32),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${LocaleService.instance.text(_match!.title)} • '
                    '${team.number}'
                    '${team.name.isEmpty || team.name == '${team.number}' ? '' : ' (${team.name})'}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ..._formFields(),
                const SizedBox(height: 4),
                SizedBox(
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _submitting ? null : _submit,
                    icon: const Icon(Icons.cloud_upload_rounded),
                    label: Text(
                      _submitting ? 'Submitting...' : 'Submit Super Scouting',
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A submitted report: who filled it in, the answers as they were given
  /// (read-only), and Edit / Save changes for a Leader.
  Widget _reviewView(TeamInfo team) {
    final review = widget.review!;
    final title = _match!.matchNumber > 0
        ? '${LocaleService.instance.text(_form.matchTitle)} • ${team.number}'
        : '${LocaleService.instance.text('Team')} ${team.number}';
    return Scaffold(
      appBar: TopBar(
        title: Text(_editing ? 'Edit form' : 'Super Scouting report'),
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
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 10),
                AbsorbPointer(
                  absorbing: _readOnly,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _formFields(),
                  ),
                ),
                if (_editing)
                  SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed: _submitting ? null : _saveEdit,
                      icon: const Icon(Icons.save_rounded),
                      label: Text(
                        _submitting ? 'Saving...' : 'Save changes',
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Step 1 (V1.4.7), like match scouting: the to-do list of assigned
  /// matches (in shifts), or a match of the event, or a team and then one of
  /// its matches.
  Widget _matchList() {
    if (_loadingMatches) {
      return const Center(child: CircularProgressIndicator());
    }
    final hasTodo = _assignments.isNotEmpty;
    var mode =
        _mode ?? (hasTodo ? ScoutPickMode.assigned : ScoutPickMode.byMatch);
    if (!hasTodo && mode == ScoutPickMode.assigned) {
      mode = ScoutPickMode.byMatch;
    }
    final header = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        UnfinishedForms(
          kind: FormKind.superScouting,
          competition: widget.competition,
          onContinue: _continueDraft,
        ),
        ScoutModeSwitch(
          mode: mode,
          showAssigned: hasTodo,
          onChanged: (m) => setState(() => _mode = m),
        ),
      ],
    );
    if (mode == ScoutPickMode.assigned) {
      return AssignedMatchesPage(
        competition: widget.competition,
        assignments: _assignments,
        superScouting: true,
        header: header,
        onBack: widget.onExit,
        onSelfPick: () => setState(() => _mode = ScoutPickMode.byMatch),
        onPick: _pickAssigned,
      );
    }
    return ScoutMatchPicker(
      key: ValueKey(mode),
      competition: widget.competition,
      byTeam: mode == ScoutPickMode.byTeam,
      superScouting: true,
      header: header,
      onBack: widget.onExit,
      onManual: _enterMatchManually,
      onPick: (match, team) {
        setState(() => _match = match);
        _startForm(team);
      },
    );
  }

  /// A match of the to-do list: straight to its assigned robot.
  void _pickAssigned(MatchAssignment assignment, TbaMatch? match) {
    final level = assignment.matchLevel;
    setState(
      () => _match = match ??
          TbaMatch(
            key: '${widget.competition.id}_$level${assignment.matchNumber}',
            competitionKey: widget.competition.id,
            matchLevel: level,
            matchNumber: assignment.matchNumber,
            setNumber: assignment.setNumber,
            redTeams: const [],
            blueTeams: const [],
            scheduledAt: null,
            redScore: null,
            blueScore: null,
          ),
    );
    if (assignment.hasTeam) _startForm(_teamInfo(assignment.teamNumber));
  }

  /// Step 2: the six robots of the chosen match.
  Widget _robotPicker(TbaMatch match) {
    final assignment = _assignmentFor(match);
    Widget robot(int number, Color color, Set<int> done) {
      final team = _teamInfo(number);
      final isAssigned = assignment?.teamNumber == number;
      final notes = [
        if (isAssigned) 'Your assigned robot',
        if (match.surrogateTeams.contains(number)) 'Surrogate',
      ];
      return ElysiumCard(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          shape: RoundedRectangleBorder(
            side: BorderSide(
              color: isAssigned ? Elysium.warning : color,
              width: isAssigned ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          leading: TeamLogo(team: team, size: 36),
          title: Text(
            '${team.number}  ${team.name}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: notes.isEmpty ? null : Text(notes.inLine(' • ')),
          trailing: done.contains(number)
              ? const Icon(Icons.check_circle_rounded, color: Elysium.success)
              : const Icon(Icons.chevron_right_rounded),
          onTap: () => _startForm(team),
        ),
      );
    }

    Widget alliance(
            String label, List<int> numbers, Color color, Set<int> done) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            for (final number in numbers) robot(number, color, done),
          ],
        );

    return ListenableBuilder(
      listenable: DataRepository.instance,
      builder: (context, _) {
        final done = _doneIn(match);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: LocaleService.instance.text('Back'),
                  onPressed: () => setState(() => _match = null),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                Expanded(
                  child: SectionTitle(
                    match.title,
                    subtitle: 'Choose the robot to Super Scout',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            alliance(
              'Red alliance',
              match.redTeams,
              allianceColor(context, true),
              done,
            ),
            const SizedBox(height: 8),
            alliance(
              'Blue alliance',
              match.blueTeams,
              allianceColor(context, false),
              done,
            ),
          ],
        );
      },
    );
  }

  static const Widget _gap = SizedBox(height: 14);

  /// Every question can be skipped: tapping the chosen answer again clears
  /// it.
  List<Widget> _formFields() {
    final f = _form;
    // Questions the team removed (Leader tools → Form Customization).
    bool shows(String key) => FormSettingsService.instance.shows('super.$key');
    return [
      Text(
        'Every question is optional. Skip what you did not see.',
        style: TextStyle(color: Elysium.mutedOf(context)),
      ),
      const SizedBox(height: 10),
      if (shows('shooterType'))
        ElysiumCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Does the robot have a turret or a static shooter?',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              _chipGroup(
                SuperV5Data.shooterTypes,
                f.shooterType,
                (value) => setState(
                  () => f.shooterType = f.shooterType == value ? '' : value,
                ),
              ),
            ],
          ),
        ),
      if (shows('shooting')) ...[
        _gap,
        _yesNo(
          'Does the robot shoot?',
          f.shooting,
          (value) => setState(() => f.shooting = value),
        ),
      ],
      if (f.shooting == true && shows('shooting')) ...[
        _gap,
        _sliderCard(
          'Shooting rate (balls per second)',
          f.bps,
          SuperScoutingV5Config.bpsDescriptions,
          (v) => setState(() => f.bps = v),
        ),
        _gap,
        _sliderCard(
          'Shooting accuracy',
          f.accuracy,
          SuperScoutingV5Config.accuracyDescriptions,
          (v) => setState(() => f.accuracy = v),
        ),
        _gap,
        _sliderCard(
          'Shooting while moving',
          f.shootingWhileMoving,
          SuperScoutingV5Config.movingShotDescriptions,
          (v) => setState(() => f.shootingWhileMoving = v),
        ),
        const SizedBox(height: 8),
        _noteField(
          _shootingNote,
          'Shooting details (optional)',
          'In a sentence: mechanism, range, anything unusual...',
        ),
      ],
      if (shows('collectionTechnique')) _gap,
      if (shows('collectionTechnique'))
        _noteField(
          _collectionNote,
          'Collection technique',
          'How does it collect? For example: drives through the balls, from the outpost...',
        ),
      if (shows('climbing')) ...[
        _gap,
        _yesNo(
          'Does the robot climb?',
          f.climbing,
          (value) => setState(() => f.climbing = value),
        ),
      ],
      if (f.climbing == true && shows('climbing')) ...[
        const SizedBox(height: 8),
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
              _chipGroup(
                ScoutingFormConfig.climbLevels,
                f.climbLevel,
                (value) => setState(() => f.climbLevel = value),
              ),
            ],
          ),
        ),
      ],
      // A turret shoots while it collects, so "emptied its container" says
      // nothing about it.
      if (!f.hasTurret && shows('containerEmptied')) ...[
        _gap,
        ResponsiveCounterPad(
          label: 'Times the robot emptied its container',
          value: f.containerEmptied,
          accentColor: Elysium.accent,
          onChanged: (v) => setState(() => f.containerEmptied = v),
        ),
      ],
      if (shows('defensiveRole')) ...[
        _gap,
        _yesNo(
          'Does the robot switch to a defensive role?',
          f.defensiveRole,
          (value) => setState(() => f.defensiveRole = value),
        ),
      ],
      if (f.defensiveRole == true && shows('defensiveRole')) ...[
        const SizedBox(height: 8),
        _noteField(
          _defensiveNote,
          'How does it play defense?',
          'In a sentence or two: when it switches and how effective it is...',
        ),
      ],
      if (shows('facesDefense')) ...[
        _gap,
        _yesNo(
          'Does the robot face defense?',
          f.facesDefense,
          (value) => setState(() => f.facesDefense = value),
        ),
      ],
      if (f.facesDefense == true && shows('facesDefense')) ...[
        const SizedBox(height: 8),
        _noteField(
          _facesDefenseNote,
          'How does it deal with defense?',
          'In a sentence or two: does it get stuck, escape, adapt...',
        ),
      ],
      if (shows('defenseNotes')) ...[
        _gap,
        _noteField(
          _defenseNotes,
          'Defense notes',
          'Anything else about defense, in your own words...',
        ),
      ],
      if (shows('driving')) ...[
        _gap,
        _sliderCard(
          'How is the robot driving?',
          f.driving,
          SuperScoutingV5Config.drivingDescriptions,
          (v) => setState(() => f.driving = v),
        ),
      ],
      if (shows('drivingNotes')) ...[
        _gap,
        _noteField(
          _drivingNotes,
          'Driving notes',
          'Anything else about the driving, in your own words...',
        ),
      ],
      if (shows('broke')) ...[
        _gap,
        _yesNo(
          'Did the robot break?',
          f.broke,
          (value) => setState(() => f.broke = value),
        ),
      ],
      if (f.broke == true && shows('broke')) ...[
        const SizedBox(height: 8),
        _noteField(
          _brokeNote,
          'What broke?',
          'In a sentence: what failed and when...',
        ),
      ],
      if (shows('fouls')) ...[
        _gap,
        ElysiumCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Did the robot commit any fouls?',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              _chipGroup(
                ScoutingFormConfig.foulAnswers,
                f.fouls,
                (value) =>
                    setState(() => f.fouls = f.fouls == value ? '' : value),
              ),
            ],
          ),
        ),
      ],
      if (f.committedFouls && shows('fouls')) ...[
        const SizedBox(height: 8),
        _noteField(
          _foulsNote,
          'Describe the fouls',
          'In a sentence: what happened and when...',
        ),
      ],
      if (shows('generalNotes')) ...[
        _gap,
        _noteField(
          _generalNotes,
          'General notes',
          'Anything else about the robot or the match: strategy, strengths, weaknesses...',
          lines: 4,
        ),
      ],
      if (shows('conclusions')) ...[
        _gap,
        _noteField(
          _conclusions,
          'Conclusions',
          'What do you conclude about this robot? For example: a good partner for..., watch out for...',
          lines: 4,
        ),
      ],
      _gap,
    ];
  }

  Widget _noteField(
    TextEditingController controller,
    String label,
    String hint, {
    int lines = 2,
  }) =>
      AutoDirectionTextField(
        controller: controller,
        minLines: lines,
        maxLines: lines + 4,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: LocaleService.instance.text(label),
          hintMaxLines: 3,
          // A submitted report: an empty box was left blank.
          hintText: LocaleService.instance
              .text(_readOnly && controller.text.isEmpty ? 'Left blank' : hint),
          hintStyle: _readOnly
              ? const TextStyle(
                  color: Elysium.warning,
                  fontStyle: FontStyle.italic,
                )
              : null,
          floatingLabelBehavior:
              _readOnly ? FloatingLabelBehavior.always : null,
          alignLabelWithHint: true,
        ),
      );

  /// 1-5 rating with the explanation of the chosen value. null = not rated
  /// yet (the question is skipped).
  Widget _sliderCard(
    String label,
    int? value,
    List<String> descriptions,
    ValueChanged<int?> onChanged,
  ) {
    final muted = Elysium.mutedOf(context);
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (value == null)
                Text('Not rated', style: TextStyle(color: muted))
              else ...[
                Text(
                  '$value / 5',
                  style: TextStyle(
                    color: Elysium.blueTextOf(context),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                IconButton(
                  tooltip: LocaleService.instance.text('Clear'),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => onChanged(null),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ],
          ),
          Slider(
            value: (value ?? 3).toDouble(),
            min: 1,
            max: 5,
            divisions: 4,
            label: '${value ?? 3}',
            activeColor: value == null ? muted.fade(0.5) : null,
            onChanged: (next) => onChanged(next.round()),
          ),
          Text(
            value == null
                ? 'Move the slider to rate, or skip it.'
                : LocaleService.instance
                    .text(descriptions[(value - 1).clamp(0, 4)]),
            style: value == null ? TextStyle(color: muted) : null,
          ),
        ],
      ),
    );
  }

  /// Yes / No that can be left empty: tapping the chosen answer clears it.
  Widget _yesNo(String title, bool? value, ValueChanged<bool?> onChanged) {
    final blocks = YesNoBlocks(
      title: title,
      value: value,
      onChanged: (picked) => onChanged(picked == value ? null : picked),
    );
    if (!_readOnly || value != null) return blocks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [blocks, const LeftBlankLabel()],
    );
  }

  Widget _chipGroup(
    List<String> options,
    String selected,
    ValueChanged<String> onPick,
  ) =>
      _readOnly && selected.isEmpty
          ? const LeftBlankLabel()
          : Wrap(
              spacing: 8,
              children: options
                  .map(
                    (option) => ChoiceChip(
                      label: Text(option),
                      selected: selected == option,
                      onSelected: (_) => onPick(option),
                      showCheckmark: false,
                      selectedColor: Theme.of(context).colorScheme.primary,
                      labelStyle: TextStyle(
                        color: selected == option
                            ? Theme.of(context).colorScheme.onPrimary
                            : Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  )
                  .toList(),
            );
}

/// A submitted Super Scouting report shown in its form layout.
class _SuperReviewScreen extends StatelessWidget {
  final SuperScoutingEntry entry;
  final bool canEdit;

  const _SuperReviewScreen({required this.entry, required this.canEdit});

  @override
  Widget build(BuildContext context) => SuperScoutingPage(
        competition: CompetitionInfo(
          id: entry.competition,
          name: entry.competition,
          teams: const [],
        ),
        review: entry,
        canEdit: canEdit,
      );
}
