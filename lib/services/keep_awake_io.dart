import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('elysium/screen');

/// Android: a flag on the app's window (see MainActivity). Windows: tells
/// the system that the display is in use.
Future<void> keepScreenOn(bool on) async {
  try {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('keepOn', on);
    } else if (Platform.isWindows) {
      const continuous = 0x80000000, system = 0x1, display = 0x2;
      DynamicLibrary.open('kernel32.dll')
          .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
        'SetThreadExecutionState',
      )(on ? continuous | system | display : continuous);
    }
  } catch (_) {
    // The screen may go dark; everything else still works.
  }
}
