import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../models/pit_scouting_entry.dart';
import '../models/scouting_form_config.dart';
import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/form_settings_service.dart';
import '../services/locale_service.dart';
import '../services/pit_scouting_service.dart';
import '../theme/elysium_theme.dart';
import 'form_blocks.dart';
import 'localized_text.dart';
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

  const PitScoutingForm({
    super.key,
    required this.competition,
    required this.team,
    required this.onBack,
    required this.onSubmitted,
  });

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
  };

  /// Choice and toggle questions (a choice is its name, several choices are
  /// joined with ", ", a toggle is Yes / No).
  final Map<String, String> _choices = {};

  @override
  void initState() {
    super.initState();
    FormSettingsService.instance.addListener(_onFormSettings);
    FormSettingsService.instance.load();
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
      };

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
    await PitScoutingService.instance.submit(entry);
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
              for (final field in PitScoutingV5Config.fields)
                if (FormSettingsService.instance.showsPit(field) &&
                    PitScoutingEntry.isAsked(field, _answers()))
                  Padding(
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
          controller: _controllers[field.key],
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: LocaleService.instance.text(field.label),
          ),
        );
      case PitFieldKind.text:
        return TextField(
          controller: _controllers[field.key],
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: _label(field),
            hintMaxLines: 3,
            hintText: LocaleService.instance.text(field.hint),
          ),
        );
      case PitFieldKind.paragraph:
        return TextField(
          controller: _controllers[field.key],
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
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
              style: const TextStyle(fontSize: 12, color: Elysium.muted),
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
                  backgroundColor: dark ? Elysium.darkRaised : Elysium.surface2,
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
