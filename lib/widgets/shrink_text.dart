import 'package:flutter/widgets.dart';

/// A text that does not fit gets up to [by] times smaller first; only then
/// is it cut or put on two lines (V2.3).
class ShrinkText extends StatelessWidget {
  final double by;
  final Widget child;
  const ShrinkText({super.key, this.by = 1.14, required this.child});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * by),
            child: child,
          ),
        ),
      );
}
