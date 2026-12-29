import 'update_service.dart';

UpdatePlatform currentPlatform() => UpdatePlatform.other;

Future<UpdateDownload> download(String version, int size) async =>
    const UpdateDownload(DownloadState.none);

Future<void> startDownload(String url, String version, int size) async {}

Future<String?> install(String version) async =>
    'Updating is not supported here.';

Future<void> clean(String? keep) async {}

Future<bool> hasOldApp() async => false;
