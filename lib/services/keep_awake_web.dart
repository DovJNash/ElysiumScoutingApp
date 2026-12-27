import 'dart:js_interop';

import 'package:web/web.dart' as web;

web.WakeLockSentinel? _lock;

/// The Screen Wake Lock of the browser (Chrome, Edge, Safari 16.4+). Older
/// browsers do not have it: the screen then follows the phone's settings.
Future<void> keepScreenOn(bool on) async {
  try {
    if (on) {
      if (_lock != null && !_lock!.released) return;
      _lock = await web.window.navigator.wakeLock.request('screen').toDart;
    } else {
      final lock = _lock;
      _lock = null;
      if (lock != null) await lock.release().toDart;
    }
  } catch (_) {}
}
