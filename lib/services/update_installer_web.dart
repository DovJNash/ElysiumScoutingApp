import 'dart:js_interop';

import 'update_service.dart';

UpdatePlatform currentPlatform() => UpdatePlatform.web;

@JS('window.location.reload')
external void _reload();

@JS('navigator.serviceWorker')
external JSObject? get _serviceWorker;

@JS('navigator.serviceWorker.getRegistrations')
external JSPromise<JSArray<JSObject>> _registrations();

extension type _Registration(JSObject _) implements JSObject {
  external JSPromise<JSBoolean> unregister();
}

/// The website: drop any old cached copy and load the new version.
Future<String?> install(
  String url,
  String version,
  void Function(double? progress) onProgress,
) async {
  try {
    if (_serviceWorker != null) {
      for (final registration in (await _registrations().toDart).toDart) {
        await _Registration(registration).unregister().toDart;
      }
    }
  } catch (_) {}
  _reload();
  return null;
}
