import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../services/locale_service.dart';
import 'localized_text.dart';

/// A list with checkboxes and a search, to choose several of [items] from
/// (V3.2). Null when it was closed without "Done".
Future<Set<T>?> pickSeveral<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> items,
  required Set<T> picked,
}) =>
    showDialog<Set<T>>(
      context: context,
      builder: (_) =>
          _PickSeveral<T>(title: title, items: items, picked: picked),
    );

class _PickSeveral<T> extends StatefulWidget {
  final String title;
  final List<(T, String)> items;
  final Set<T> picked;
  const _PickSeveral({
    required this.title,
    required this.items,
    required this.picked,
  });

  @override
  State<_PickSeveral<T>> createState() => _PickSeveralState<T>();
}

class _PickSeveralState<T> extends State<_PickSeveral<T>> {
  late final Set<T> _picked = {...widget.picked};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final shown = [
      for (final item in widget.items)
        if (item.$2.toLowerCase().contains(query)) item,
    ];
    return AlertDialog(
      title: Text(widget.title),
      contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      content: SizedBox(
        width: 360,
        // The same height while searching.
        height: min(440, 72 + 56.0 * widget.items.length),
        child: Column(children: [
          // Takes Hebrew too: there are scouts with a Hebrew name.
          TextField(
            // Hebrew too: accounts can still have Hebrew names.
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              isDense: true,
              hintText: LocaleService.instance.text('Search'),
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              for (final (value, label) in shown)
                CheckboxListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: m.Text(label, style: const TextStyle(fontSize: 15)),
                  value: _picked.contains(value),
                  onChanged: (on) => setState(
                      () => on! ? _picked.add(value) : _picked.remove(value)),
                ),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _picked),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
