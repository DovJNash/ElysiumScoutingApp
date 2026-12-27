import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/filled_form.dart';
import '../models/form_entries.dart';
import '../models/form_file.dart';
import '../models/match_title.dart';
import '../models/pit_scouting_entry.dart';
import '../models/scouting_entry.dart';
import '../models/scouting_form_config.dart';
import '../models/super_scouting_entry.dart';
import '../services/form_edit_service.dart';
import '../services/form_library.dart';
import '../services/form_settings_service.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'event_bar.dart' show EmptyState;
import 'localized_text.dart';
import 'question_form.dart';
import 'question_view.dart';
import 'robot_spot_picker.dart';

/// The question of a pit visit after a match (V1.5). It is about that match,
/// so it is not part of the form file.
FormQuestion malfunctionQuestion(String match) {
  final title = LocaleService.instance.text(match);
  return FormQuestion(
    key: PitScoutingV5Config.malfunctionKey,
    kind: QuestionKind.text,
    label: FormText(
      'What malfunctioned on the robot during $title?',
      'מה התקלקל ברובוט ב$title?',
    ),
    lines: 3,
  );
}

/// A submitted form with the questions it was filled in with, whatever is
/// asked today (V2.3). A Leader can correct it.
class FilledFormPage extends StatefulWidget {
  final FormKind kind;
  final FilledForm filled;

  /// "Qualification 12 · Team 1937", already in the person's language.
  final String title;
  final String scouterName;
  final String createdAt;
  final bool canEdit;

  /// A match form of a robot that was not there.
  final bool robotShowed;

  /// Questions that are not in the form file, and their answers.
  final List<FormQuestion> first;
  final Map<String, String> firstAnswers;

  final Future<void> Function(
      TeamForm form, FormAnswers answers, bool robotShowed) onSave;

  const FilledFormPage({
    super.key,
    required this.kind,
    required this.filled,
    required this.title,
    required this.scouterName,
    required this.createdAt,
    required this.canEdit,
    this.robotShowed = true,
    this.first = const [],
    this.firstAnswers = const {},
    required this.onSave,
  });

  static Future<void> _open(BuildContext context, FilledFormPage page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  static String _title(String match, int team) {
    final t = LocaleService.instance.text;
    return [
      if (match.isNotEmpty) t(match),
      '${t('Team')} \u2066$team\u2069',
    ].join(' · ');
  }

  static Future<void> openMatch(BuildContext context, ScoutingEntry e,
          {bool canEdit = false}) =>
      _open(
        context,
        FilledFormPage(
          kind: FormKind.match,
          filled: e.form,
          title: _title(
              fullMatchTitle(e.matchLevel, e.matchSet, e.matchNum), e.teamNum),
          scouterName: e.scouterName,
          createdAt: e.createdAt,
          canEdit: canEdit,
          robotShowed: e.robotShowed,
          onSave: (form, answers, robotShowed) => FormEditService.saveMatch(
            matchEntry(
              form,
              answers,
              FormStamp(
                id: e.id,
                uniqueKey: e.uniqueKey,
                competition: e.competition,
                scouterId: e.scouterId,
                scouterName: e.scouterName,
                team: e.teamNum,
                seconds: e.durationSeconds,
                createdAt: e.createdAt,
                isSynced: true,
              ),
              (level: e.matchLevel, set: e.matchSet, number: e.matchNum),
              robotShowed: robotShowed,
            ),
          ),
        ),
      );

  static Future<void> openSuper(BuildContext context, SuperScoutingEntry e,
      {bool canEdit = false}) {
    final old = e.v5;
    final match = (
      level: old?.matchLevel ?? 'qm',
      set: old?.matchSet ?? 1,
      number: old?.matchNumber ?? 0,
    );
    return _open(
      context,
      FilledFormPage(
        kind: FormKind.superScouting,
        filled: e.form,
        title: _title(
          match.number > 0
              ? fullMatchTitle(match.level, match.set, match.number)
              : '',
          e.teamNum,
        ),
        scouterName: e.scouterName,
        createdAt: e.createdAt,
        canEdit: canEdit,
        onSave: (form, answers, _) => FormEditService.saveSuper(
          superEntry(
            form,
            answers,
            FormStamp(
              id: e.id,
              uniqueKey: e.uniqueKey,
              competition: e.competition,
              scouterId: e.scouterId,
              scouterName: e.scouterName,
              team: e.teamNum,
              seconds: e.durationSeconds,
              createdAt: e.createdAt,
              isSynced: true,
            ),
            match,
          ),
        ),
      ),
    );
  }

  static Future<void> openPit(BuildContext context, PitScoutingEntry e,
      {bool canEdit = false}) {
    final old = e.v5Fields ?? const <String, String>{};
    final visit = old[PitScoutingV5Config.visitMatchKey] ?? '';
    const broken = PitScoutingV5Config.malfunctionKey;
    return _open(
      context,
      FilledFormPage(
        kind: FormKind.pit,
        filled: e.form,
        title: _title('', e.teamNum),
        scouterName: e.scouterName,
        createdAt: e.createdAt,
        canEdit: canEdit,
        first: [if (visit.isNotEmpty) malfunctionQuestion(visit)],
        firstAnswers: {broken: old[broken] ?? ''},
        onSave: (form, answers, _) => FormEditService.savePit(
          pitEntry(
            form,
            answers,
            FormStamp(
              id: e.id,
              uniqueKey: e.uniqueKey,
              competition: e.competition,
              scouterId: e.scouterId,
              scouterName: e.scouterName,
              team: e.teamNum,
              seconds: e.durationSeconds,
              createdAt: e.createdAt,
              isSynced: true,
            ),
            visitMatch: visit,
            malfunction: answers.textOf(broken).trim(),
          ),
        ),
      ),
    );
  }

  @override
  State<FilledFormPage> createState() => _FilledFormPageState();
}

class _FilledFormPageState extends State<FilledFormPage> {
  late FormAnswers _answers = _original();
  late bool _robotShowed = widget.robotShowed;
  bool _editing = false;
  bool _changed = false;
  bool _saving = false;

  FormAnswers _original() {
    final answers = widget.filled.read().copy();
    for (final e in widget.firstAnswers.entries) {
      if (e.value.trim().isNotEmpty) answers.set(e.key, e.value);
    }
    return answers;
  }

  Future<void> _save(TeamForm form) async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      await widget.onSave(form, _answers, _robotShowed);
      if (!mounted) return;
      _changed = false;
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('The form was saved.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text(FormEditService.describe(e))),
      );
    }
  }

  Future<void> _leave() async {
    final navigator = Navigator.of(context);
    if (_changed) {
      final leave = await confirmDialog(
        context,
        title: 'Leave without saving?',
        message: 'Your changes to this form will be lost.',
        confirmLabel: 'Leave',
      );
      if (!leave || !mounted) return;
    }
    if (_editing) {
      setState(() {
        _editing = false;
        _changed = false;
        _answers = _original();
        _robotShowed = widget.robotShowed;
      });
    } else {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        // The version it was filled in with may still be downloading.
        listenable: FormLibrary.instance,
        builder: (context, _) {
          final form = FormLibrary.instance.formOf(widget.filled);
          return PopScope(
            canPop: !_editing,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) _leave();
            },
            child: Scaffold(
              appBar: AppBar(
                title: Text(_editing ? 'Edit form' : widget.kind.title),
                actions: [
                  if (widget.canEdit && !_editing && (form?.exact ?? false))
                    TextButton.icon(
                      style:
                          TextButton.styleFrom(foregroundColor: Colors.white),
                      onPressed: () => setState(() => _editing = true),
                      icon: const Icon(Icons.edit_rounded),
                      label: const Text('Edit'),
                    ),
                ],
              ),
              body: Column(children: [
                FilledByBanner(
                  name: widget.scouterName,
                  createdAt: widget.createdAt,
                  editing: _editing,
                ),
                Expanded(
                  child: form == null
                      ? const EmptyState(
                          icon: Icons.cloud_off_rounded,
                          title: 'This form cannot be shown yet',
                          message: 'It was filled in with questions that are '
                              'not on this device. Connect to the internet '
                              'and open it again.',
                        )
                      : LayoutBuilder(
                          builder: (context, box) => ListView(
                            padding: formPadding(box.maxWidth),
                            children: _rows(context, form),
                          ),
                        ),
                ),
                if (_editing && form != null)
                  FormBottomBar(children: [
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton(
                        onPressed: _saving ? null : () => _save(form),
                        child: Text(_saving ? 'Saving...' : 'Save changes'),
                      ),
                    ),
                  ]),
              ]),
            ),
          );
        },
      );

  List<Widget> _rows(BuildContext context, TeamForm form) {
    final settings = FormSettingsService.instance;
    final asked = [
      ...widget.first,
      for (final q in form.asked(_answers))
        // A question the team leaves out was not asked.
        if (!q.optional ||
            _answers.isDone(q.key) ||
            settings.shows('${widget.kind.id}.${q.key}'))
          q,
    ];
    return [
      m.Text(
        widget.title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      ),
      if (!form.exact)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            'It was filled in with other questions that are not on this '
            'device yet. Connect to the internet to see all of it.',
            style: TextStyle(color: Elysium.mutedOf(context)),
          ),
        ),
      const SizedBox(height: 12),
      if (_editing && widget.kind == FormKind.match) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: !_robotShowed,
          onChanged: (absent) => setState(() {
            _robotShowed = !absent;
            _changed = true;
          }),
          title: const Text("Robot didn't show up"),
        ),
        const SizedBox(height: 12),
      ],
      if (!_robotShowed && !_editing)
        const Text("Robot didn't show up",
            style: TextStyle(fontWeight: FontWeight.w600)),
      if (_robotShowed)
        for (final q in asked)
          if (_editing)
            Padding(
              key: ValueKey('question-${q.key}'),
              padding: const EdgeInsets.only(bottom: 24),
              child: QuestionView(
                question: q,
                answers: _answers,
                canMiss: widget.kind == FormKind.match,
                onChanged: () => setState(() => _changed = true),
              ),
            )
          else
            AnswerRow(question: q, answers: _answers),
    ];
  }
}

/// One question and its answer, to read.
class AnswerRow extends StatelessWidget {
  final FormQuestion question;
  final FormAnswers answers;
  const AnswerRow({super.key, required this.question, required this.answers});

  @override
  Widget build(BuildContext context) {
    final q = question;
    final muted = Elysium.mutedOf(context);
    final text = answers.shown(q);
    final value = text.isEmpty
        ? const LeftBlankLabel()
        : m.Text(
            text,
            style: TextStyle(
              fontSize: 16,
              fontWeight: q.kind == QuestionKind.text ? null : FontWeight.w600,
              color: answers.isUnseen(q.key) ? muted : null,
            ),
          );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border:
            Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(q.title, style: TextStyle(color: muted, fontSize: 13.5)),
          const SizedBox(height: 2),
          if (q.kind == QuestionKind.field &&
              q.option(answers.textOf(q.key)) != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: IgnorePointer(
                child: FieldAnswer(
                  question: q,
                  picked: answers.textOf(q.key),
                  onPicked: (_) {},
                  maxHeight: 280,
                ),
              ),
            )
          else if (q.kind == QuestionKind.robot && text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox(
                  width: 280,
                  child: RobotSpotPicker(
                    question: q,
                    picked: answers.textOf(q.key),
                    onPicked: (_) {},
                    readOnly: true,
                  ),
                ),
              ),
            )
          else
            value,
        ],
      ),
    );
  }
}
