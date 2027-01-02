import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/form_entries.dart';
import '../models/form_file.dart';
import '../models/match_title.dart';
import '../models/team_model.dart';
import '../services/form_drafts.dart';
import '../services/form_library.dart';
import '../services/keep_awake.dart';
import '../services/local_db_service.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'localized_text.dart';
import 'alliance_text.dart';
import 'question_view.dart';
import 'robot_photo.dart';
import 'team_picker.dart';

export 'alliance_text.dart' show allianceColor;

/// Forms stay narrow enough to read on a wide window.
EdgeInsets formPadding(double width, {double top = 14, double bottom = 24}) {
  final side = max(16.0, (width - 720) / 2);
  return EdgeInsets.fromLTRB(side, top, side, bottom);
}

/// "1937 — Elysium", without a name that only repeats the number.
String teamTitle(TeamInfo team) {
  final name = team.name.trim();
  return name.isEmpty ||
          name == '${team.number}' ||
          name.endsWith(' ${team.number}')
      ? '${LocaleService.instance.text('Team')} \u2066${team.number}\u2069'
      : '\u2066${team.number}\u2069 — $name';
}

/// Whose form it is: the robot, the match and its alliance.
class FormHeader extends StatelessWidget {
  final TeamInfo team;

  /// null: not about a match (a pit form).
  final FormMatch? match;
  final bool? red;
  final VoidCallback onBack;

  /// The event, to show the picture of the robot ('' : without it).
  final String event;

  const FormHeader({
    super.key,
    required this.team,
    this.match,
    this.red,
    required this.onBack,
    this.event = '',
  });

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    final under = [
      if (match case final match? when match.number > 0)
        t(fullMatchTitle(match.level, match.set, match.number)),
      if (red != null) t(red! ? 'Red alliance' : 'Blue alliance'),
    ].inLine();
    return Container(
      padding: const EdgeInsetsDirectional.only(end: 16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border:
            Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Row(children: [
        IconButton(
          onPressed: onBack,
          tooltip: t('Back'),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        TeamLogo(team: team, size: 32),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                m.Text(
                  teamTitle(team),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16.5, fontWeight: FontWeight.w700),
                ),
                if (under.isNotEmpty)
                  m.Text(
                    under,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: allianceColor(context, red),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (event.isNotEmpty) RobotPhotoThumb(event: event, team: team),
      ]),
    );
  }
}

/// The buttons under a form, always on screen.
class FormBottomBar extends StatelessWidget {
  final List<Widget> children;
  const FormBottomBar({super.key, required this.children});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border:
              Border(top: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        ),
      );
}

/// A form on one page (Super Scouting and pit forms, V2.3): the questions of
/// the form file one under the other. Every answer is saved on the device at
/// once.
class QuestionForm extends StatefulWidget {
  final FormKind kind;
  final CompetitionInfo competition;
  final TeamInfo team;
  final FormMatch? match;
  final bool? red;

  /// The pit visit it belongs to ('' for a normal form).
  final String visit;
  final TeamForm form;

  /// Questions that are not in the form file, asked before it (a pit visit).
  final List<FormQuestion> first;

  /// Go on with this unfinished form.
  final FormDraft? draft;

  /// Back without sending. What was entered stays as an unfinished form.
  final VoidCallback onLeave;

  /// Sends the form; true when it was saved.
  final Future<bool> Function(FormAnswers answers, int seconds) onSubmit;

  /// Trying a form out in the form editor: nothing is saved or sent.
  final bool preview;

  const QuestionForm({
    super.key,
    required this.kind,
    required this.competition,
    required this.team,
    this.match,
    this.red,
    this.visit = '',
    required this.form,
    this.first = const [],
    this.draft,
    required this.onLeave,
    required this.onSubmit,
    this.preview = false,
  });

  @override
  State<QuestionForm> createState() => _QuestionFormState();
}

class _QuestionFormState extends State<QuestionForm> {
  late final FormAnswers _answers =
      widget.draft?.answers.copy() ?? FormAnswers();
  final DateTime _openedAt = DateTime.now();
  bool _sending = false;

  int get _seconds =>
      (widget.draft?.seconds ?? 0) +
      DateTime.now().difference(_openedAt).inSeconds;

  FormDraft get _draft => FormDraft(
        kind: widget.kind,
        competition: widget.competition.id,
        level: widget.match?.level ?? '',
        set: widget.match?.set ?? 1,
        number: widget.match?.number ?? 0,
        team: widget.team.number,
        visit: widget.visit,
        formRef: widget.form.shared.ref,
        extraRef: widget.form.extra?.ref ?? '',
        answers: _answers.copy(),
        seconds: _seconds,
      );

  @override
  void dispose() {
    unawaited(FormDrafts.instance.flush());
    super.dispose();
  }

  void _changed() {
    setState(() {});
    if (!widget.preview) FormDrafts.instance.save(_draft);
  }

  void _leave() {
    if (!widget.preview && _answers.values.isEmpty && _answers.unseen.isEmpty) {
      unawaited(FormDrafts.instance.remove(_draft.key));
    }
    widget.onLeave();
  }

  Future<void> _submit() async {
    if (_sending) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.of(context);
    var sent = false;
    try {
      final answers = _answers.copy();
      countUntouchedAsZero(widget.form, answers);
      sent = await widget.onSubmit(answers, _seconds.clamp(5, 3600));
    } catch (e) {
      // Not saved on the device: the answers stay here and in the draft.
      messenger.showSnackBar(SnackBar(
        content: Text(e is FormNotSaved
            ? FormNotSaved.message
            : 'Could not save the form. Check your answers and try again.'),
      ));
    }
    if (sent && !widget.preview) {
      await FormDrafts.instance.remove(_draft.key);
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final questions = [...widget.first, ...widget.form.asked(_answers)];
    final page = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FormHeader(
          team: widget.team,
          match: widget.match,
          red: widget.red,
          onBack: _leave,
          event: widget.kind == FormKind.pit ? '' : widget.competition.id,
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => ListView(
              padding: formPadding(box.maxWidth),
              children: [
                Text(
                  widget.kind == FormKind.pit
                      ? 'Every question is optional.'
                      : 'Every question is optional. Skip what you did not see.',
                  style: TextStyle(color: Elysium.mutedOf(context)),
                ),
                const SizedBox(height: 18),
                if (widget.kind == FormKind.pit) ...[
                  RobotPhotoField(
                    event: widget.competition.id,
                    team: widget.team,
                  ),
                  const SizedBox(height: 26),
                ],
                for (final q in questions)
                  Padding(
                    // Keyed by question: when a follow-up question appears,
                    // the text boxes below it keep their text and cursor.
                    key: ValueKey('question-${q.key}'),
                    padding: const EdgeInsets.only(bottom: 24),
                    child: QuestionView(
                      question: q,
                      answers: _answers,
                      onChanged: _changed,
                    ),
                  ),
                SizedBox(
                  height: 52,
                  child: FilledButton(
                    onPressed: _sending ? null : _submit,
                    child: Text(
                      _sending ? 'Sending...' : 'Submit',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    return widget.kind == FormKind.superScouting && !widget.preview
        ? KeepAwake(child: page)
        : page;
  }
}

/// Whether leaving a form of this event keeps what was entered (every form
/// that comes from a form file).
bool keepsDrafts(FormKind kind, String competition) =>
    FormLibrary.instance.formFor(kind, competition) != null;

/// The forms of this event that were started and not sent, above the lists
/// of matches and teams.
class UnfinishedForms extends StatelessWidget {
  final FormKind kind;
  final CompetitionInfo competition;
  final ValueChanged<FormDraft> onContinue;

  const UnfinishedForms({
    super.key,
    required this.kind,
    required this.competition,
    required this.onContinue,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: FormDrafts.instance,
        builder: (context, _) {
          final drafts = FormDrafts.instance.of(kind, competition.id);
          if (drafts.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  drafts.length == 1 ? 'Unfinished form' : 'Unfinished forms',
                  style: TextStyle(
                      color: Elysium.mutedOf(context), fontSize: 13.5),
                ),
                for (final draft in drafts) _row(context, draft),
              ],
            ),
          );
        },
      );

  Widget _row(BuildContext context, FormDraft draft) {
    final team =
        competition.teams.where((t) => t.number == draft.team).firstOrNull ??
            TeamInfo.unlisted(draft.team);
    return Row(children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            m.Text(
              teamTitle(team),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            if (draft.matchTitle.isNotEmpty)
              Text(
                draft.matchTitle,
                style:
                    TextStyle(color: Elysium.mutedOf(context), fontSize: 13.5),
              ),
          ],
        ),
      ),
      TextButton(
        onPressed: () => onContinue(draft),
        child: const Text('Continue'),
      ),
      IconButton(
        tooltip: LocaleService.instance.text('Discard'),
        onPressed: () async {
          final discard = await confirmDialog(
            context,
            title: 'Discard this form?',
            message: 'The answers in it will be deleted from this device.',
            confirmLabel: 'Discard',
          );
          if (discard) await FormDrafts.instance.remove(draft.key);
        },
        icon: Icon(Icons.close_rounded, color: Elysium.mutedOf(context)),
      ),
    ]);
  }
}
