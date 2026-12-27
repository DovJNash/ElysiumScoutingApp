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

  /// For many tabs: each keeps its size, and the row scrolls on a phone.
  final bool scrolls;

  const TextTabs({
    super.key,
    this.scrolls = false,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: scrolls
          ? LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: box.maxWidth),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      for (final (value, label) in tabs)
                        _tab(context, value, label),
                    ],
                  ),
                ),
              ),
            )
          : Row(
              children: [
                for (final (value, label) in tabs)
                  Expanded(child: _tab(context, value, label)),
              ],
            ),
    );
  }

  Widget _tab(BuildContext context, T value, String label) {
    final theme = Theme.of(context);
    final muted = Elysium.mutedOf(context);
    return Builder(
      builder: (context) => InkWell(
        onTap: () {
          onSelected(value);
          // A tab that is partly outside the screen moves into it.
          if (scrolls) {
            Scrollable.ensureVisible(
              context,
              alignment: 0.5,
              duration: const Duration(milliseconds: 200),
            );
          }
        },
        child: Container(
          height: 46,
          alignment: scrolls ? null : Alignment.center,
          padding: EdgeInsets.symmetric(horizontal: scrolls ? 12 : 6),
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
          child: Center(
            widthFactor: scrolls ? 1 : null,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight:
                      value == selected ? FontWeight.w600 : FontWeight.w500,
                  color: value == selected ? theme.colorScheme.primary : muted,
                ),
              ),
            ),
          ),
        ),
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

/// A match that is not in the schedule: its number, and whether it is a
/// practice match. null when the person cancelled.
Future<({String level, int number})?> askMatchNumber(
  BuildContext context,
) async {
  final controller = TextEditingController();
  var practice = false;
  final number = await showDialog<int>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialog) => AlertDialog(
        title: const Text('Match number'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PracticeSwitch(
              practice: practice,
              onChanged: (v) => setDialog(() => practice = v),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(hintMaxLines: 3, hintText: 'e.g. 12'),
              onSubmitted: (v) => Navigator.of(context).pop(int.tryParse(v)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () =>
                Navigator.of(context).pop(int.tryParse(controller.text)),
            child: const Text('Continue'),
          ),
        ],
      ),
    ),
  );
  // The dialog still shows the text while it closes.
  Future<void>.delayed(const Duration(seconds: 1), controller.dispose);
  if (number == null || number <= 0) return null;
  return (level: practice ? 'pm' : 'qm', number: number);
}
