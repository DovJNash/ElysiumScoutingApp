import 'package:flutter/material.dart';

import '../theme/elysium_theme.dart';

/// The white square behind a team's logo, also in dark mode: many logos are
/// dark on a transparent background. It takes the size it is given; the logo
/// is [padding] smaller on every side.
class LogoPlate extends StatelessWidget {
  final Widget child;
  final double padding;

  const LogoPlate({super.key, required this.child, this.padding = 3});

  /// For `Image(frameBuilder: ...)`: the plate comes together with the
  /// picture, so what is shown when there is no picture stays without it.
  static Widget frame(BuildContext context, Widget child, int? frame, bool _) =>
      frame == null ? child : LogoPlate(child: child);

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(Elysium.radius),
        ),
        child: Padding(padding: EdgeInsets.all(padding), child: child),
      );
}
