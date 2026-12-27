import 'package:flutter/widgets.dart';

import 'keep_awake_io.dart' if (dart.library.js_interop) 'keep_awake_web.dart'
    as platform;

/// Keeps the screen on while it is shown (V2.3): a scout watches the robot,
/// not the phone, so the phone would go dark in the middle of the match.
class KeepAwake extends StatefulWidget {
  final Widget child;
  const KeepAwake({super.key, required this.child});

  @override
  State<KeepAwake> createState() => _KeepAwakeState();
}

class _KeepAwakeState extends State<KeepAwake> with WidgetsBindingObserver {
  static int _open = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (++_open == 1) platform.keepScreenOn(true);
  }

  /// The browser lets go of the screen when the page is hidden.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) platform.keepScreenOn(true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (--_open == 0) platform.keepScreenOn(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
