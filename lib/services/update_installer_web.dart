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

/// The website has nothing to download: it loads the new version.
Future<UpdateDownload> download(String version, int size) async =>
    const UpdateDownload(DownloadState.none);

Future<void> startDownload(String url, String version, int size) async {}

Future<void> clean(String? keep) async {}

Future<bool> hasOldApp() async => false;

/// The website: drop any old cached copy and load the new version.
Future<String?> install(String version) async {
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
