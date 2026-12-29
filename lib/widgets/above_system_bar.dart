import 'package:flutter/material.dart';

/// Keeps every page, menu and dialog above the phone's own buttons (V3.1.4).
/// Since Android 15 an app is drawn behind them, so a button at the bottom of
/// a page could be under Home. The strip behind them has the color of the
/// app's own bottom bar.
class AboveSystemBar extends StatelessWidget {
  final Widget child;
  const AboveSystemBar({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(top: false, left: false, right: false, child: child),
      );
}
