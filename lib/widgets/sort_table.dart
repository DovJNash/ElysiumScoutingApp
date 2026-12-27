import 'package:flutter/material.dart' hide Text;

import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Wide enough for a table with many columns (a laptop or a tablet).
const double tableWidth = 760;

/// One column of a [SortTable].
class SortColumn<T> {
  final String label;

  /// Shown when the mouse is over the header.
  final String meaning;
  final double width;

  /// What the column is sorted by (null: unknown, always last).
  final num? Function(T row) value;
  final Widget Function(T row) cell;

  const SortColumn({
    required this.label,
    this.meaning = '',
    this.width = 96,
    required this.value,
    required this.cell,
  });

  /// A column of plain numbers.
  SortColumn.number({
    required this.label,
    this.meaning = '',
    this.width = 96,
    required this.value,
    required String Function(num? value) text,
  }) : cell = ((row) => Text(
              text(value(row)),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ));
}

/// Puts [rows] in the order of a column; unknown values come last.
List<T> sortRows<T>(
  List<T> rows,
  num? Function(T row) value, {
  required bool highFirst,
}) {
  final known = [
    for (final (i, r) in rows.indexed)
      if (value(r) case final v?) (i, v, r),
  ]..sort((a, b) {
      final by = highFirst ? b.$2.compareTo(a.$2) : a.$2.compareTo(b.$2);
      return by != 0 ? by : a.$1.compareTo(b.$1);
    });
  return [
    for (final (_, _, r) in known) r,
    for (final r in rows)
      if (value(r) == null) r,
  ];
}

/// A real table for laptops (V2.3): click a header to sort by it, click a
/// row to open it. The first column takes the space that is left.
class SortTable<T> extends StatelessWidget {
  final List<SortColumn<T>> columns;

  /// Already in the right order, see [sortRows].
  final List<T> rows;
  final int sortedBy;
  final bool highFirst;
  final void Function(int column) onSort;
  final void Function(T row)? onTap;

  /// Greys a row out (a team that was already taken).
  final bool Function(T row)? faded;

  const SortTable({
    super.key,
    required this.columns,
    required this.rows,
    required this.sortedBy,
    required this.highFirst,
    required this.onSort,
    this.onTap,
    this.faded,
  });

  @override
  Widget build(BuildContext context) {
    final muted = Elysium.mutedOf(context);
    final line = Border(
      bottom: BorderSide(color: Theme.of(context).dividerColor),
    );

    Widget cells(List<Widget> children, double free) => Row(
          children: [
            for (final (i, child) in children.indexed)
              SizedBox(
                width: columns[i].width + (i == 0 ? free : 0),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: child,
                ),
              ),
          ],
        );

    Widget header(int i) {
      final column = columns[i];
      final on = i == sortedBy;
      final button = InkWell(
        onTap: () => onSort(i),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment:
                i == 0 ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  column.label,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: i == 0 ? TextAlign.start : TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? null : muted,
                  ),
                ),
              ),
              if (on)
                Icon(
                  highFirst
                      ? Icons.arrow_downward_rounded
                      : Icons.arrow_upward_rounded,
                  size: 15,
                ),
            ],
          ),
        ),
      );
      return column.meaning.isEmpty
          ? button
          : Tooltip(
              message: LocaleService.instance.text(column.meaning),
              child: button,
            );
    }

    return LayoutBuilder(builder: (context, constraints) {
      final needed = columns.fold<double>(0, (sum, c) => sum + c.width);
      final free =
          constraints.maxWidth > needed ? constraints.maxWidth - needed : 0.0;
      final table = SizedBox(
        width: needed + free,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(border: line),
              child: cells(
                [for (var i = 0; i < columns.length; i++) header(i)],
                free,
              ),
            ),
            for (final row in rows)
              InkWell(
                onTap: onTap == null ? null : () => onTap!(row),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(border: line),
                  child: Opacity(
                    opacity: (faded?.call(row) ?? false) ? 0.45 : 1,
                    child: cells(
                      [for (final column in columns) column.cell(row)],
                      free,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
      if (needed <= constraints.maxWidth) return table;
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: table,
      );
    });
  }
}
