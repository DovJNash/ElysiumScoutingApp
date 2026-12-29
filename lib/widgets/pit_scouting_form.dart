import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../models/form_entries.dart';
import '../models/form_file.dart';
import '../models/pit_scouting_entry.dart';
import '../models/scouting_form_config.dart';
import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/form_drafts.dart';
import '../services/form_edit_service.dart';
import '../services/form_library.dart';
import '../services/form_settings_service.dart';
import '../services/local_db_service.dart';
import '../services/locale_service.dart';
import '../services/pit_scouting_service.dart';
import '../theme/elysium_theme.dart';
import 'auto_direction_text_field.dart';
import 'form_blocks.dart';
import 'entry_detail_dialog.dart';
import 'filled_form_page.dart';
import 'localized_text.dart';
import 'question_form.dart';
import 'team_picker.dart';

/// Pit Scouting form (V5) for one team: every question is a short paragraph.
/// Shared by the Strategy and Leader screens.
class PitScoutingForm extends StatefulWidget {
  final CompetitionInfo competition;
  final TeamInfo team;

  /// The user went back without submitting.
  final VoidCallback onBack;

  /// The form was saved (and is uploading / waiting for internet).
  final VoidCallback onSubmitted;

  /// Show this submitted form as it was filled in (read-only).
  /// [canEdit]: a Leader can correct it and save.
  final PitScoutingEntry? review;
  final bool canEdit;

  /// V1.5 pit visit after "Send to Pit Scouting": the match it is about
  /// (e.g. 'Qualification 12') and a short tag for it ('qm1-12'). The form
  /// then also asks what malfunctioned on the robot in that match.
  final String? visitMatch;
  final String visitTag;

  const PitScoutingForm({
    super.key,
    required this.competition,
    required this.team,
    required this.onBack,
    required this.onSubmitted,
    this.review,
    this.canEdit = false,
    this.visitMatch,
    this.visitTag = '',
  });

  /// Opens [entry] in the pit form layout.
  static Future<void> openForm(
    BuildContext context,
    PitScoutingEntry entry, {
    bool canEdit = false,
  }) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (context) => PitScoutingForm(
            competition: CompetitionInfo(
              id: entry.competition,
              name: entry.competition,
              teams: const [],
            ),
            team: TeamInfo.unlisted(entry.teamNum),
            onBack: () => Navigator.of(context).maybePop(),
            onSubmitted: () {},
            review: entry,
            canEdit: canEdit,
          ),
        ),
      );

  @override
  State<PitScoutingForm> createState() => _PitScoutingFormState();
}

class _PitScoutingFormState extends State<PitScoutingForm> {
  final DateTime _startedAt = DateTime.now();
  bool _submitting = false;

  /// Text questions.
  final Map<String, TextEditingController> _controllers = {
    for (final field in PitScoutingV5Config.fields)
      if (field.kind == PitFieldKind.text ||
          field.kind == PitFieldKind.paragraph ||
          field.kind == PitFieldKind.number)
        field.key: TextEditingController(),
    PitScoutingV5Config.malfunctionKey: TextEditingController(),
  };

  /// The match of a pit visit ('' for a regular pit form).
  String get _visitMatch =>
      widget.visitMatch ?? _choices[PitScoutingV5Config.visitMatchKey] ?? '';

  /// Choice and toggle questions (a choice is its name, several choices are
  /// joined with ", ", a toggle is Yes / No).
  final Map<String, String> _choices = {};

  bool get _reviewing => widget.review != null;
  bool _editing = false;
  bool get _readOnly => _reviewing && !_editing;

  /// V2.3: the questions of this event's game, and the unfinished form of
  /// this team. Fixed while the form is open. The questions below (V5) are
  /// only for forms that were filled in before V2.3.
  TeamForm? _formFile;
  FormDraft? _draft;

  void _openFormFile() {
    final library = FormLibrary.instance;
    final draft = _draft = FormDrafts.instance[FormDraft.keyOf(FormKind.pit,
        widget.competition.id, '', 1, 0, widget.team.number, widget.visitTag)];
    _formFile = (draft == null
            ? null
            : library.formOfDraft(draft.formRef, draft.extraRef)) ??
        library.formFor(FormKind.pit, widget.competition.id);
  }

  /// Sends a V2.3 form.
  Future<bool> _send(FormAnswers answers, int seconds) async {
    final user = AuthService.instance.currentUser;
    if (user == null) return false;
    final entry = pitEntry(
      _formFile!,
      answers,
      FormStamp(
        id: const Uuid().v4(),
        uniqueKey: PitScoutingEntry.buildUniqueKey(
          competition: widget.competition.id,
          teamNum: widget.team.number,
          scouterId: user.id,
          visit: widget.visitTag,
        ),
        competition: widget.competition.id,
        scouterId: user.id,
        scouterName: user.name,
        team: widget.team.number,
        seconds: seconds,
        createdAt: DateTime.now().toUtc().toIso8601String(),
      ),
      visitMatch: _visitMatch,
      malfunction: _visitMatch.isEmpty
          ? ''
          : answers.textOf(PitScoutingV5Config.malfunctionKey).trim(),
    );
    final messenger = ScaffoldMessenger.of(context);
    await PitScoutingService.instance.submit(entry);
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Pit scouting saved locally and synced when available'),
      ),
    );
    if (mounted) widget.onSubmitted();
    return true;
  }

  @override
  void initState() {
    super.initState();
    if (!_reviewing) _openFormFile();
    if (widget.review?.v5Fields case final answers?) {
      for (final MapEntry(:key, :value) in answers.entries) {
        final controller = _controllers[key];
        if (controller != null) {
          controller.text = value;
        } else {
          _choices[key] = value;
        }
      }
    }
    FormSettingsService.instance.addListener(_onFormSettings);
    FormSettingsService.instance.load();
  }

  /// Leader: saves the corrected form (it keeps its scouter).
  Future<void> _saveEdit() async {
    final original = widget.review!;
    setState(() => _submitting = true);
    final answers = _answers();
    final entry = PitScoutingEntry(
      id: original.id,
      uniqueKey: original.uniqueKey,
      competition: original.competition,
      scouterId: original.scouterId,
      scouterName: original.scouterName,
      teamNum: original.teamNum,
      autonomousTypes: (answers['autonomous'] ?? '').trim(),
      strengths: original.strengths,
      difficulties: original.difficulties,
      defense: original.defense,
      otherNotes: original.otherNotes,
      v5Data: PitScoutingEntry.encodeV5(answers),
      durationSeconds: original.durationSeconds,
      createdAt: original.createdAt,
      isSynced: true,
    );
    try {
      await FormEditService.savePit(entry);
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

  void _onFormSettings() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    FormSettingsService.instance.removeListener(_onFormSettings);
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Map<String, String> _answers() => {
        // Every question is optional: one that was skipped stays empty.
        ..._choices,
        for (final entry in _controllers.entries) entry.key: entry.value.text,
        if (_visitMatch.isNotEmpty)
          PitScoutingV5Config.visitMatchKey: _visitMatch,
      };

  /// "What malfunctioned on the robot during Qualification 12?"
  Widget _malfunctionField() {
    final match = LocaleService.instance.text(_visitMatch);
    return AutoDirectionTextField(
      controller: _controllers[PitScoutingV5Config.malfunctionKey]!,
      minLines: 3,
      maxLines: 10,
      decoration: InputDecoration(
        labelText: LocaleService.instance.isHebrew
            ? 'מה התקלקל ברובוט ב$match?'
            : 'What malfunctioned on the robot during $match?',
        alignLabelWithHint: true,
      ),
    );
  }

  List<String> _picked(String key) {
    final value = _choices[key] ?? '';
    return value.isEmpty ? <String>[] : value.split(', ');
  }

  void _toggleOption(PitScoutingFieldSchema field, String option) {
    final picked = _picked(field.key).toSet();
    if (!picked.add(option)) picked.remove(option);
    if (field.options.contains(PitScoutingV5Config.none)) {
      // "Nothing" excludes every other choice.
      if (option == PitScoutingV5Config.none) {
        picked
          ..clear()
          ..addAll(_picked(field.key).contains(option) ? {} : {option});
      } else {
        picked.remove(PitScoutingV5Config.none);
      }
    }
    setState(
      () =>
          _choices[field.key] = field.options.where(picked.contains).join(', '),
    );
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final missing = PitScoutingV5Config.fields.where(
      (field) =>
          field.required &&
          PitScoutingEntry.isAsked(field, _answers()) &&
          (_answers()[field.key] ?? '').trim().isEmpty,
    );
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_label(missing.first))),
      );
      return;
    }
    setState(() => _submitting = true);
    final user = AuthService.instance.currentUser!;
    final answers = _answers();
    final duration =
        DateTime.now().difference(_startedAt).inSeconds.clamp(5, 3600);
    final entry = PitScoutingEntry(
      id: const Uuid().v4(),
      uniqueKey: PitScoutingEntry.buildUniqueKey(
        competition: widget.competition.id,
        teamNum: widget.team.number,
        scouterId: user.id,
        visit: widget.visitTag,
      ),
      competition: widget.competition.id,
      scouterId: user.id,
      scouterName: user.name,
      teamNum: widget.team.number,
      // Older screens only know this column, so it is filled as well.
      autonomousTypes: (answers['autonomous'] ?? '').trim(),
      strengths: '',
      difficulties: '',
      defense: '',
      otherNotes: '',
      v5Data: PitScoutingEntry.encodeV5(answers),
      durationSeconds: duration,
      createdAt: DateTime.now().toUtc().toIso8601String(),
      isSynced: false,
    );
    try {
      await PitScoutingService.instance.submit(entry);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(FormNotSaved.message)),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _submitting = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pit scouting saved locally and synced when available'),
      ),
    );
    widget.onSubmitted();
  }

  @override
  Widget build(BuildContext context) {
    if (_reviewing) return _reviewView();
    if (_formFile case final form?) {
      return QuestionForm(
        kind: FormKind.pit,
        competition: widget.competition,
        team: widget.team,
        visit: widget.visitTag,
        form: form,
        first: [if (_visitMatch.isNotEmpty) malfunctionQuestion(_visitMatch)],
        draft: _draft,
        onLeave: widget.onBack,
        onSubmit: _send,
      );
    }
    final theme = Theme.of(context);
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(bottom: BorderSide(color: theme.dividerColor)),
          ),
          child: Row(
            children: [
              TextButton.icon(
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Back'),
              ),
              TeamLogo(team: widget.team, size: 32),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pit scouting • Team ${widget.team.number}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_visitMatch.isNotEmpty)
                Padding(
                  key: const ValueKey('pit-malfunction'),
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _malfunctionField(),
                ),
              for (final field in PitScoutingV5Config.fields)
                if (FormSettingsService.instance.showsPit(field) &&
                    PitScoutingEntry.isAsked(field, _answers()))
                  // Keyed by question: when a follow-up question appears,
                  // the text boxes below it keep their own text, cursor and
                  // scroll position (V1.4.7).
                  Padding(
                    key: ValueKey('pit-${field.key}'),
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _fieldWidget(field),
                  ),
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: _submitting ? null : _submit,
                  icon: const Icon(Icons.cloud_upload_rounded),
                  label: Text(
                    _submitting ? 'Submitting...' : 'Submit Pit Scouting',
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ],
    );
  }

  /// A submitted form: who filled it in, the answers as they were given
  /// (read-only), and Edit / Save changes for a Leader.
  Widget _reviewView() {
    final review = widget.review!;
    final answers = _answers();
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
      child: Scaffold(
        appBar: AppBar(
          title: Text(_editing ? 'Edit form' : 'Pit Scouting form'),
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
                    'Pit scouting • Team ${widget.team.number}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                    ),
                  ),
                  const SizedBox(height: 12),
                  AbsorbPointer(
                    absorbing: _readOnly,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_visitMatch.isNotEmpty)
                          Padding(
                            key: const ValueKey('pit-malfunction'),
                            padding: const EdgeInsets.only(bottom: 14),
                            child: _malfunctionField(),
                          ),
                        for (final field in PitScoutingV5Config.fields)
                          // Everything that was asked, even a question the
                          // team removed later.
                          if (PitScoutingEntry.isAsked(field, answers))
                            Padding(
                              key: ValueKey('pit-${field.key}'),
                              padding: const EdgeInsets.only(bottom: 14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _fieldWidget(field),
                                  if (_readOnly &&
                                      (answers[field.key] ?? '').trim().isEmpty)
                                    const LeftBlankLabel(),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),
                  if (_editing)
                    SizedBox(
                      height: 52,
                      child: ElevatedButton.icon(
                        onPressed: _submitting ? null : _saveEdit,
                        icon: const Icon(Icons.save_rounded),
                        label: Text(_submitting ? 'Saving...' : 'Save changes'),
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A follow-up question names the answer it asks about, e.g.
  /// "Double: what kind exactly?".
  String _label(PitScoutingFieldSchema field) {
    final t = LocaleService.instance.text;
    final key = field.showWhenKey;
    if (key == null || field.showWhenValue != null) return t(field.label);
    final answer = _choices[key] ?? '';
    return answer.isEmpty ? t(field.label) : '${t(answer)}: ${t(field.label)}';
  }

  Widget _fieldWidget(PitScoutingFieldSchema field) {
    switch (field.kind) {
      case PitFieldKind.single:
        return _choiceCard(
          field,
          selected: (option) => _choices[field.key] == option,
          // Tapping the chosen answer again clears it.
          onTap: (option) => setState(() => _choices[field.key] =
              _choices[field.key] == option ? '' : option),
        );
      case PitFieldKind.multi:
        return _choiceCard(
          field,
          selected: (option) => _picked(field.key).contains(option),
          onTap: (option) => _toggleOption(field, option),
          hint: 'Select all that apply.',
        );
      case PitFieldKind.toggle:
        final answer = _choices[field.key];
        // Tapping the chosen answer again clears it.
        return YesNoBlocks(
          title: field.label,
          value: answer == null || answer.isEmpty ? null : answer == 'Yes',
          onChanged: (yes) => setState(() {
            final picked = yes ? 'Yes' : 'No';
            _choices[field.key] = _choices[field.key] == picked ? '' : picked;
          }),
        );
      case PitFieldKind.number:
        return TextField(
          textDirection: TextDirection.ltr,
          controller: _controllers[field.key],
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: LocaleService.instance.text(field.label),
          ),
        );
      case PitFieldKind.text:
        return AutoDirectionTextField(
          controller: _controllers[field.key]!,
          decoration: InputDecoration(
            labelText: _label(field),
            hintMaxLines: 3,
            hintText: LocaleService.instance.text(field.hint),
          ),
        );
      case PitFieldKind.paragraph:
        // Grows with the answer instead of scrolling inside a fixed box.
        return AutoDirectionTextField(
          controller: _controllers[field.key]!,
          minLines: 3,
          maxLines: 10,
          decoration: InputDecoration(
            labelText: LocaleService.instance.text(field.label),
            hintMaxLines: 3,
            hintText: LocaleService.instance.text(field.hint),
            alignLabelWithHint: true,
          ),
        );
    }
  }

  Widget _choiceCard(
    PitScoutingFieldSchema field, {
    required bool Function(String option) selected,
    required void Function(String option) onTap,
    String? hint,
  }) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            field.label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (hint != null) ...[
            const SizedBox(height: 2),
            Text(
              hint,
              style: TextStyle(fontSize: 12, color: Elysium.mutedOf(context)),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in field.options)
                ChoiceChip(
                  label: Text(option),
                  selected: selected(option),
                  showCheckmark: false,
                  selectedColor: theme.colorScheme.primary,
                  backgroundColor:
                      dark ? Elysium.darkRaisedNow : Elysium.surface2,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: selected(option)
                        ? theme.colorScheme.onPrimary
                        : theme.colorScheme.onSurface,
                  ),
                  onSelected: (_) => onTap(option),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
