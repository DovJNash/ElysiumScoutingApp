import 'package:flutter/material.dart' hide Text;

import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// A question with two big blocks: Yes (green when picked) and No (red when
/// picked). Grey until one is picked.
class YesNoBlocks extends StatelessWidget {
  final String title;
  final bool? value;
  final ValueChanged<bool> onChanged;

  const YesNoBlocks({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final grey = dark ? Elysium.darkRaisedNow : Elysium.surface2;
    final onGrey = dark ? Elysium.darkTextNow : Elysium.text;
    Widget block(bool option) {
      final picked = value == option;
      final color = picked ? (option ? Elysium.success : Elysium.danger) : grey;
      return Expanded(
        child: SizedBox(
          height: 52,
          child: Material(
            color: color,
            borderRadius: BorderRadius.circular(4),
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => onChanged(option),
              child: Center(
                child: Text(
                  option ? 'Yes' : 'No',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: picked ? FontWeight.w700 : FontWeight.w500,
                    color: picked ? Colors.white : onGrey,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 8),
        Row(children: [block(true), const SizedBox(width: 6), block(false)]),
      ],
    );
  }
}

/// Text tabs with a line under the picked one (like the tabs at the top of
/// the app). Used to switch between views inside a screen.
class TextTabs<T> extends StatelessWidget {
  final List<(T, String)> tabs;
  final T selected;
  final ValueChanged<T> onSelected;

  const TextTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = Elysium.mutedOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          for (final (value, label) in tabs)
            Expanded(
              child: InkWell(
                onTap: () => onSelected(value),
                child: Container(
                  height: 46,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        width: 3,
                        color: value == selected
                            ? theme.colorScheme.primary
                            : Colors.transparent,
                      ),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: value == selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: value == selected
                            ? theme.colorScheme.primary
                            : muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Qualification or practice, for a match typed in by number.
class PracticeSwitch extends StatelessWidget {
  final bool practice;
  final ValueChanged<bool> onChanged;

  const PracticeSwitch({
    super.key,
    required this.practice,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: false, label: Text('Qualification')),
            ButtonSegment(value: true, label: Text('Practice')),
          ],
          selected: {practice},
          onSelectionChanged: (v) => onChanged(v.first),
        ),
      );
}
