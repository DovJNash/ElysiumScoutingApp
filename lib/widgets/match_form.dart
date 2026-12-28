import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../models/form_entries.dart';
import '../models/form_file.dart';
import '../models/match_title.dart';
import '../models/scouting_entry.dart';
import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/form_drafts.dart';
import '../services/form_library.dart';
import '../services/keep_awake.dart';
import '../services/local_db_service.dart';
import '../services/locale_service.dart';
import '../services/match_timer.dart';
import '../services/pit_alert_service.dart';
import '../services/sync_service.dart';
import '../theme/elysium_theme.dart';
import 'app_back.dart';
import 'entry_detail_dialog.dart';
import 'form_blocks.dart';
import 'localized_text.dart';
import 'step_frame.dart';
import 'step_question.dart';

String _t(String key, [Map<String, Object> values = const {}]) {
  var text = LocaleService.instance.text(key);
  values.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}

/// The steps of a match form: one for each period of the game.
const List<String> matchSteps = [
  'Pre-match',
  'Autonomous',
  'Teleop',
  'Endgame',
];

/// The questions of one of the [matchSteps], and which part of a split
/// counter is counted there.
List<(FormQuestion, String?)> questionsOfStep(
  TeamForm form,
  FormAnswers answers,
  int step,
) {
  String? partOf(FormQuestion q) => !q.split
      ? null
      : step == 1
          ? autoPeriod
          : teleopPeriod;
  bool here(FormQuestion q) => switch (step) {
        0 => q.stage == FormStage.before,
        3 => q.stage == FormStage.after,
        1 => q.stage == FormStage.during && (q.split || q.period == autoPeriod),
        _ => q.stage == FormStage.during && (q.split || q.period != autoPeriod),
      };
  return [
    for (final q in form.questions)
      if (here(q) &&
          (q.split
              ? form.isAskedIn(q, answers, partOf(q)!)
              : form.isAsked(q, answers)))
        (q, partOf(q)),
  ];
}

/// A counter that nobody touched is a 0: the robot did not do it.
void countUntouchedAsZero(TeamForm form, FormAnswers answers) {
  for (final q in form.questions) {
    if (q.kind != QuestionKind.counter ||
        answers.has(q.key) ||
        answers.isUnseen(q.key)) {
      continue;
    }
    final when = q.when;
    if (form.isAsked(q, answers) || (when != null && answers.has(when.key))) {
      answers.setCount(q.key, 0, q.split ? autoPeriod : null);
    }
  }
}

/// Scouting one robot in one match with the questions of a form file (V3):
/// the same steps, clock and buttons as the FRC form of 2026. Every answer is
/// saved on the device at once.
class MatchForm extends StatefulWidget {
  final CompetitionInfo competition;
  final TeamInfo team;
  final FormMatch match;

  /// The alliance of the robot (null: not known).
  final bool? red;
  final TeamForm form;

  /// The match with its six robots, above the first question.
  final Widget? matchCard;

  /// "Starts in about 3:20", before the match.
  final String? countdown;

  /// Go on with this unfinished form.
  final FormDraft? draft;

  /// Back from the first step. What was entered stays as an unfinished form.
  final VoidCallback onLeave;
  final VoidCallback onSubmitted;

  /// Trying a form out in the form editor: nothing is saved or sent.
  final bool preview;

  const MatchForm({
    super.key,
    required this.competition,
    required this.team,
    required this.match,
    this.red,
    required this.form,
    this.matchCard,
    this.countdown,
    this.draft,
    required this.onLeave,
    required this.onSubmitted,
    this.preview = false,
  });

  @override
  State<MatchForm> createState() => _MatchFormState();
}

class _MatchFormState extends State<MatchForm> {
  late final FormAnswers _answers =
      widget.draft?.answers.copy() ?? FormAnswers();
  late final MatchTimer _timer = MatchTimer.fromJson(
    widget.form.shared.timing,
    widget.draft?.timer ?? const {},
  );
  late bool _robotShowed = widget.draft?.robotShowed ?? true;
  late int _step = (int.tryParse(widget.draft?.page ?? '') ?? 0)
      .clamp(0, matchSteps.length - 1);

  /// The furthest step reached in this form.
  late int _maxStep = _step;
  final DateTime _openedAt = DateTime.now();
  Timer? _ticker;
  late MatchPeriod _period = _timer.periodAt(DateTime.now());

  /// The scout stopped the clock: the Autonomous page does not start it
  /// again by itself (the start button still does).
  bool _stopped = false;
  bool _sending = false;
  bool _pitSent = false;

  TeamForm get _form => widget.form;

  @override
  void initState() {
    super.initState();
    _runTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(FormDrafts.instance.flush());
    super.dispose();
  }

  void _runTicker() {
    if (!_timer.started || _period == MatchPeriod.over) return;
    _ticker ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      final period = _timer.periodAt(DateTime.now());
      setState(() {
        // The clock only shows the time: the scout moves on with Next. A new
        // period vibrates once.
        if (period != _period) {
          _period = period;
          HapticFeedback.mediumImpact();
        }
      });
      if (period == MatchPeriod.over) _stopTicker();
    });
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  void _startClock() {
    _stopTicker();
    _stopped = false;
    _timer.start(DateTime.now());
    _period = MatchPeriod.auto;
    _runTicker();
    _changed();
    // The match has started: go to Autonomous (if Pre-match is complete).
    if (_step == 0) _next();
  }

  void _stopClock() {
    _stopTicker();
    _stopped = true;
    _timer.startedAt = null;
    _changed();
  }

  int get _seconds =>
      (widget.draft?.seconds ?? 0) +
      DateTime.now().difference(_openedAt).inSeconds;

  String get _draftKey => FormDraft.keyOf(
        FormKind.match,
        widget.competition.id,
        widget.match.level,
        widget.match.set,
        widget.match.number,
        widget.team.number,
      );

  bool get _touched =>
      _maxStep > 0 ||
      !_robotShowed ||
      _answers.values.isNotEmpty ||
      _answers.unseen.isNotEmpty;

  void _changed() {
    setState(() {});
    // "Drag the robot..." would lie over the buttons after it was done.
    if (_warned) {
      _warned = false;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
    }
    if (widget.preview) return;
    FormDrafts.instance.save(FormDraft(
      kind: FormKind.match,
      competition: widget.competition.id,
      level: widget.match.level,
      set: widget.match.set,
      number: widget.match.number,
      team: widget.team.number,
      formRef: _form.shared.ref,
      extraRef: _form.extra?.ref ?? '',
      answers: _answers.copy(),
      robotShowed: _robotShowed,
      page: '$_step',
      timer: _timer.toJson(),
      seconds: _seconds,
    ));
  }

  // ------------------------------------------------------------------ steps

  /// The message about the missing starting position is on the screen.
  bool _warned = false;

  void _warn(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  void _go(int step) {
    _step = step;
    if (step > _maxStep) _maxStep = step;
    FocusManager.instance.primaryFocus?.unfocus();
    _changed();
  }

  void _back() {
    if (_step > 0) return _go(_step - 1);
    if (!widget.preview && !_touched) {
      unawaited(FormDrafts.instance.remove(_draftKey));
    }
    widget.onLeave();
  }

  /// The robot is placed on the field before the match goes on.
  bool _startOk() {
    final place = _form.questions
        .where((q) =>
            q.stage == FormStage.before &&
            (q.kind == QuestionKind.robot || q.kind == QuestionKind.field) &&
            !q.extra)
        .firstOrNull;
    if (!_robotShowed || place == null || _answers.isDone(place.key)) {
      return true;
    }
    _warned = true;
    _warn(place.kind == QuestionKind.robot
        ? 'Drag the robot to where it starts.'
        : 'Tap the robot starting position on the field image.');
    return false;
  }

  void _jumpTo(int step) {
    if (_step == 0 && !_startOk()) return;
    _go(step);
  }

  void _next() {
    if (_step == 0) {
      if (!_robotShowed) {
        unawaited(_send(robotShowed: false));
        return;
      }
      if (!_startOk()) return;
      _warnIfAlreadySubmitted();
    }
    if (_step < matchSteps.length - 1) {
      _go(_step + 1);
    } else {
      unawaited(_submit());
    }
  }

  /// Tells the scouter right away (not only at Submit) that this match and
  /// robot were already submitted from this account.
  void _warnIfAlreadySubmitted() {
    final user = AuthService.instance.currentUser;
    if (widget.preview || user == null) return;
    final key = ScoutingEntry.buildUniqueKey(
      competition: widget.competition.id,
      teamNum: widget.team.number,
      matchNum: widget.match.number,
      matchLevel: widget.match.level,
      matchSet: widget.match.set,
      scouterId: user.id,
    );
    if (DataRepository.instance.scouting.any((e) => e.uniqueKey == key)) {
      _warn(
        'You already submitted this match for Team ${widget.team.number}. '
        'Submitting again replaces your earlier form.',
      );
    }
  }

  // --------------------------------------------------------------- sending

  List<FormQuestion> get _missing => [
        for (final q in _form.asked(_answers))
          if (!q.optional &&
              q.kind != QuestionKind.text &&
              q.kind != QuestionKind.counter &&
              !_answers.isDone(q.key))
            q,
      ];

  Future<void> _submit() async {
    if (_sending) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final missing = _missing;
    if (missing.isNotEmpty) {
      final send = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _MissingSheet(missing),
      );
      if (!mounted) return;
      if (send != true) {
        // To the first question that has no answer.
        for (var step = 0; step < matchSteps.length; step++) {
          if (questionsOfStep(_form, _answers, step)
              .any((e) => missing.contains(e.$1))) {
            return _go(step);
          }
        }
        return;
      }
      for (final q in missing) {
        _answers.setUnseen(q.key, true);
      }
    }
    countUntouchedAsZero(_form, _answers);
    _changed();
    await _send(robotShowed: true);
  }

  Future<void> _send({required bool robotShowed}) async {
    final messenger = ScaffoldMessenger.of(context);
    if (widget.preview) {
      messenger.showSnackBar(const SnackBar(
        content: Text('This was only a preview. Nothing was sent.'),
      ));
      widget.onSubmitted();
      return;
    }
    final user = AuthService.instance.currentUser;
    if (user == null) return;
    final match = widget.match, team = widget.team.number;
    final uniqueKey = ScoutingEntry.buildUniqueKey(
      competition: widget.competition.id,
      teamNum: team,
      matchNum: match.number,
      matchLevel: match.level,
      matchSet: match.set,
      scouterId: user.id,
    );
    if (DataRepository.instance.scouting.any((e) => e.uniqueKey == uniqueKey)) {
      final replace = await confirmDialog(
        context,
        title: 'Already submitted',
        message: 'You already scouted Team $team in match ${match.number}. '
            'Replace your earlier form?',
        confirmLabel: 'Replace',
      );
      if (!replace || !mounted) return;
    }
    setState(() => _sending = true);
    final entry = matchEntry(
      _form,
      _answers,
      FormStamp(
        id: const Uuid().v4(),
        uniqueKey: uniqueKey,
        competition: widget.competition.id,
        scouterId: user.id,
        scouterName: user.name,
        team: team,
        seconds: _seconds.clamp(5, 3600),
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      match,
      robotShowed: robotShowed,
    );
    final bool synced;
    try {
      synced = await SyncService.instance.submitScouting(entry);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      messenger.showSnackBar(SnackBar(
        content: Text(e is FormNotSaved
            ? FormNotSaved.message
            : 'Could not save the form. Check your answers and try again.'),
      ));
      return;
    }
    await FormDrafts.instance.remove(_draftKey);
    messenger.showSnackBar(SnackBar(
      content: Text(
        synced
            ? 'Match ${match.number} • Team $team submitted & synced!'
            : 'Saved on this device. It will upload automatically when internet returns.',
      ),
    ));
    if (mounted) widget.onSubmitted();
  }

  Future<void> _sendToPit() async {
    final team = widget.team.number;
    final send = await confirmDialog(
      context,
      title: 'Send to Pit Scouting?',
      message: LocaleService.instance.isHebrew
          ? 'חשבונות האסטרטגיה והמנהלים של הקבוצה יתבקשו לבקר בפיט של קבוצה \u2066$team\u2069.'
          : 'Strategy members and Leaders will be asked to visit the pit of '
              'Team $team.',
      confirmLabel: 'Send',
    );
    if (!send || !mounted) return;
    final result = await PitAlertService.instance.send(
      competition: widget.competition.id,
      matchLevel: widget.match.level,
      setNumber: widget.match.set,
      matchNumber: widget.match.number,
      reportedTeam: team,
    );
    if (!mounted) return;
    if (result.ok) setState(() => _pitSent = true);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(result.message)));
  }

  // ----------------------------------------------------------------- pages

  @override
  Widget build(BuildContext context) {
    // The Autonomous page starts the match clock as soon as it shows (if it
    // was not started already).
    if (_step == 1 && !_timer.started && !_stopped) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _step == 1 && !_timer.started && !_stopped) {
          _startClock();
        }
      });
    }
    final last =
        _step == matchSteps.length - 1 || (_step == 0 && !_robotShowed);
    final match = widget.match;
    final page = StepFrame(
      team: widget.team,
      event: widget.preview ? '' : widget.competition.id,
      matchLine: match.number > 0
          ? _t(fullMatchTitle(match.level, match.set, match.number))
          : null,
      titles: matchSteps,
      step: _step,
      maxStep: _maxStep,
      onJump: _jumpTo,
      clock: _robotShowed ? _clock() : null,
      body: _body(),
      extra: last && _step > 0 && !widget.preview && !_isFtc
          ? SendToPitButton(sent: _pitSent, onSend: _sendToPit)
          : null,
      onBack: _back,
      backLabel: _step > 0
          ? 'Back'
          : widget.preview
              ? 'Close'
              : 'Change robot',
      onNext: _sending ? null : _next,
      nextLabel: !last
          ? 'Next'
          : _sending
              ? 'Submitting...'
              : 'Submit',
      nextIcon: last ? Icons.cloud_upload_rounded : Icons.arrow_forward_rounded,
    );
    if (widget.preview) return SafeArea(child: page);
    return FormFocusMarker(
      child: KeepAwake(
        child: BackHandler(enabled: true, onBack: _back, child: page),
      ),
    );
  }

  /// FTC has no Pit Scouting yet.
  bool get _isFtc => _form.shared.program == 'ftc';

  Widget _clock() {
    final now = DateTime.now();
    final timing = _form.shared.timing;
    final elapsed = _timer.elapsed(now);
    Duration until(int seconds) {
      final left = Duration(seconds: seconds) - elapsed;
      return left.isNegative ? Duration.zero : left;
    }

    final total = timing.auto + timing.pause + timing.teleop;
    final period = _timer.periodAt(now);
    final periodLeft = until(switch (period) {
      MatchPeriod.before || MatchPeriod.auto => timing.auto,
      MatchPeriod.teleop => total - timing.endgame,
      _ => total,
    });
    return MatchClockBar(
      left: _timer.started ? until(total) : null,
      period: period == MatchPeriod.over
          ? _t(period.title)
          : '${_t(period.title)} · ${MatchTimer.format(periodLeft)}',
      countdown: widget.countdown,
      onStart: _startClock,
      onStop: _stopClock,
    );
  }

  Widget _body() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_step == 0) ...[
            if (widget.matchCard case final card?) ...[
              card,
              const SizedBox(height: 14),
            ],
            YesNoBlocks(
              title: 'Did the robot show up to the match?',
              value: _robotShowed,
              onChanged: (value) {
                _robotShowed = value;
                _changed();
              },
            ),
            if (!_robotShowed) ...[
              const SizedBox(height: 12),
              const ElysiumCard(
                padding: EdgeInsets.all(14),
                child: Text(
                  'Selecting No will submit this match with empty gameplay values and a note that the robot did not show up.',
                ),
              ),
            ] else
              const SizedBox(height: 14),
          ],
          if (_robotShowed)
            for (final (q, part) in questionsOfStep(_form, _answers, _step))
              Padding(
                key: ValueKey('${q.key}|$part'),
                padding: const EdgeInsets.only(bottom: 14),
                child: StepQuestion(
                  question: q,
                  answers: _answers,
                  period: part,
                  red: widget.red,
                  team: widget.team.number,
                  onChanged: _changed,
                ),
              ),
        ],
      );
}

/// The questions without an answer, before the form is sent.
class _MissingSheet extends StatelessWidget {
  final List<FormQuestion> missing;
  const _MissingSheet(this.missing);

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                missing.length == 1
                    ? '1 question has no answer'
                    : _t('{n} questions have no answer', {'n': missing.length}),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              for (final q in missing)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    // The same question can be asked in both periods.
                    missing.any((o) => o.key != q.key && o.title == q.title)
                        ? '${q.title} (${_t(q.period == autoPeriod ? 'Autonomous' : 'Teleop')})'
                        : q.title,
                  ),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Go back and answer'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text("I didn't see it, send anyway"),
              ),
            ],
          ),
        ),
      );
}
