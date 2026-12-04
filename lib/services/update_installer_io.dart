import 'dart:async';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:http/http.dart' as http;
import 'package:ota_update/ota_update.dart';

import 'update_service.dart';

UpdatePlatform currentPlatform() => Platform.isAndroid
    ? UpdatePlatform.android
    : Platform.isWindows
        ? UpdatePlatform.windows
        : UpdatePlatform.other;

Future<String?> install(
  String url,
  String version,
  void Function(double? progress) onProgress,
) async {
  if (url.isEmpty) return 'This version has no download for this device.';
  if (Platform.isAndroid) return _installAndroid(url, version, onProgress);
  if (Platform.isWindows) return _installWindows(url, version, onProgress);
  return 'Updating is not supported here.';
}

/// Downloads the APK and opens the Android installer (the user taps
/// Update there).
Future<String?> _installAndroid(
  String url,
  String version,
  void Function(double? progress) onProgress,
) {
  final done = Completer<String?>();
  late final StreamSubscription<OtaEvent> sub;
  sub = OtaUpdate()
      .execute(url, destinationFilename: 'elysium-$version.apk')
      .listen(
    (event) {
      switch (event.status) {
        case OtaStatus.DOWNLOADING:
          final percent = double.tryParse(event.value ?? '');
          onProgress(percent == null ? null : percent / 100);
        case OtaStatus.INSTALLING:
        case OtaStatus.INSTALLATION_DONE:
          if (!done.isCompleted) done.complete(null);
          sub.cancel();
        case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
          if (!done.isCompleted) {
            done.complete(
              'Allow this app to install updates (Android settings), then try again.',
            );
          }
          sub.cancel();
        default:
          if (event.status.name.contains('ERROR') ||
              event.status == OtaStatus.CANCELED) {
            if (!done.isCompleted) {
              done.complete('The update could not be installed.');
            }
            sub.cancel();
          }
      }
    },
    onError: (Object _) {
      if (!done.isCompleted) done.complete('The update could not be downloaded.');
    },
  );
  return done.future;
}

/// Downloads the Windows zip, unpacks it next to the temp files, and starts a
/// small script that waits for this app to close, copies the new files over
/// the installed ones and starts the app again.
Future<String?> _installWindows(
  String url,
  String version,
  void Function(double? progress) onProgress,
) async {
  try {
    final work = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}elysium_update_$version',
    );
    if (work.existsSync()) work.deleteSync(recursive: true);
    work.createSync(recursive: true);

    // Download with progress.
    final client = http.Client();
    final response = await client.send(http.Request('GET', Uri.parse(url)));
    if (response.statusCode != 200) {
      client.close();
      return 'The update could not be downloaded.';
    }
    final total = response.contentLength ?? 0;
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      bytes.addAll(chunk);
      if (total > 0) onProgress(bytes.length / total);
    }
    client.close();

    // Unpack.
    final unpacked = Directory('${work.path}${Platform.pathSeparator}app');
    final archive = ZipDecoder().decodeBytes(bytes);
    await extractArchiveToDisk(archive, unpacked.path);
    final exe = unpacked
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.exe'))
        .firstOrNull;
    if (exe == null) return 'The update file is not a Windows app.';
    final source = exe.parent.path;
    final target = File(Platform.resolvedExecutable).parent.path;
    final newExe = exe.path.split(RegExp(r'[\\/]')).last;

    final script = File('${work.path}${Platform.pathSeparator}update.cmd');
    script.writeAsStringSync([
      '@echo off',
      'rem Elysium Scouting App update to $version',
      ':wait',
      'tasklist /FI "PID eq $pid" 2>nul | find "$pid" >nul',
      'if not errorlevel 1 (',
      '  timeout /t 1 /nobreak >nul',
      '  goto wait',
      ')',
      'robocopy "$source" "$target" /E /R:5 /W:1 /NFL /NDL /NJH /NJS >nul',
      'start "" "$target\\$newExe"',
      '',
    ].join('\r\n'));

    await Process.start(
      'cmd',
      ['/c', script.path],
      mode: ProcessStartMode.detached,
      runInShell: false,
    );
    exit(0);
  } catch (e) {
    return 'The update could not be installed.';
  }
}
