import 'package:flutter/widgets.dart';

/// For screens that ask the server for news (V2.3): only while they are on
/// the screen, not while another section or page covers them or the app is in
/// the background.
mixin WhileShown<T extends StatefulWidget> on State<T> {
  AppLifecycleListener? _app;
  bool _inFront = false;
  bool _shown = false;
  bool _seenBefore = false;

  void onShown();
  void onHidden();

  /// Back on the screen: nothing was asked in the meantime, so what it shows
  /// may be old.
  void onShownAgain() {}

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app ??= AppLifecycleListener(onStateChange: (_) => _check());
    _inFront = TickerMode.of(context);
    _check();
  }

  void _check() {
    final app = WidgetsBinding.instance.lifecycleState;
    // A window next to another one (inactive) can still be seen.
    final now = _inFront &&
        (app == null ||
            app == AppLifecycleState.resumed ||
            app == AppLifecycleState.inactive);
    if (now == _shown) return;
    _shown = now;
    if (!now) return onHidden();
    onShown();
    if (_seenBefore) onShownAgain();
    _seenBefore = true;
  }

  @override
  void dispose() {
    _app?.dispose();
    if (_shown) onHidden();
    super.dispose();
  }
}
