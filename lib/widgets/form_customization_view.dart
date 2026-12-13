import 'package:flutter/material.dart' hide Text;

import '../services/form_settings_service.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Leader tools → Forms: remove questions from the team's forms and bring
/// them back from the removed list. Saved for the whole team.
class FormCustomizationView extends StatefulWidget {
  const FormCustomizationView({super.key});

  @override
  State<FormCustomizationView> createState() => _FormCustomizationViewState();
}

class _FormCustomizationViewState extends State<FormCustomizationView> {
  FormKind _kind = FormKind.match;
  late Set<String> _hidden = {...FormSettingsService.instance.hidden};
  bool _saving = false;

  bool get _changed =>
      _hidden.length != FormSettingsService.instance.hidden.length ||
      !_hidden.containsAll(FormSettingsService.instance.hidden);

  @override
  void initState() {
    super.initState();
    FormSettingsService.instance.load().then((_) {
      if (mounted && !_changed) {
        setState(() => _hidden = {...FormSettingsService.instance.hidden});
      }
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await FormSettingsService.instance.save(_hidden);
      messenger.showSnackBar(
        const SnackBar(content: Text('Forms saved for the whole team.')),
      );
    } catch (e) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not save. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = FormCatalog.of(_kind);
    final shown = [
      for (final item in items)
        if (!_hidden.contains(item.key)) item,
    ];
    final removed = [
      for (final item in items)
        if (_hidden.contains(item.key)) item,
    ];
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Remove questions your team does not need. Removed questions '
                'stay in the list below and can be added back. Changes apply '
                'to every member of the team.',
                style: TextStyle(color: Elysium.muted),
              ),
              if (_kind == FormKind.match) ...[
                const SizedBox(height: 6),
                const Text(
                  'Questions with a lock go into the data of all teams, so '
                  'every team keeps them.',
                  style: TextStyle(color: Elysium.muted),
                ),
              ],
              const SizedBox(height: 12),
              SegmentedButton<FormKind>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: FormKind.match, label: Text('Match')),
                  ButtonSegment(
                    value: FormKind.superScouting,
                    label: Text('Super'),
                  ),
                  ButtonSegment(value: FormKind.pit, label: Text('Pit')),
                ],
                selected: {_kind},
                onSelectionChanged: (value) =>
                    setState(() => _kind = value.first),
              ),
              const SizedBox(height: 16),
              const SectionTitle('On the form'),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'All questions were removed.',
                    style: TextStyle(color: Elysium.muted),
                  ),
                ),
              ..._grouped(shown, removedList: false),
              const SizedBox(height: 16),
              const SectionTitle('Removed questions'),
              if (removed.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Nothing was removed.',
                    style: TextStyle(color: Elysium.muted),
                  ),
                ),
              ..._grouped(removed, removedList: true),
            ],
          ),
        ),
        if (_changed)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => setState(() =>
                            _hidden = {...FormSettingsService.instance.hidden}),
                    child: const Text('Undo changes'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? 'Saving...' : 'Save for the team'),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// The items with a small heading for each part of the form.
  List<Widget> _grouped(List<FormItem> items, {required bool removedList}) {
    final widgets = <Widget>[];
    String? section;
    for (final item in items) {
      if (item.section != section && _kind == FormKind.match) {
        section = item.section;
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 2),
          child: Text(
            section,
            style: TextStyle(
              color: Elysium.mutedOf(context),
              fontWeight: FontWeight.w600,
            ),
          ),
        ));
      }
      widgets.add(Card(
        margin: const EdgeInsets.symmetric(vertical: 3),
        child: ListTile(
          dense: true,
          title: Text(item.label),
          trailing: item.core
              ? Tooltip(
                  message: LocaleService.instance
                      .text('Every team keeps this question'),
                  child: Icon(
                    Icons.lock_outline_rounded,
                    color: Elysium.mutedOf(context),
                  ),
                )
              : removedList
                  ? TextButton.icon(
                      onPressed: () => setState(() => _hidden.remove(item.key)),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add back'),
                    )
                  : IconButton(
                      tooltip: LocaleService.instance.text('Remove'),
                      onPressed: () => setState(() => _hidden.add(item.key)),
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                      color: Theme.of(context).colorScheme.error,
                    ),
        ),
      ));
    }
    return widgets;
  }
}
