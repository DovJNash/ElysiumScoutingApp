import 'dart:async';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../config/supabase_config.dart';
import 'update_service.dart';

UpdatePlatform currentPlatform() => Platform.isAndroid
    ? UpdatePlatform.android
    : Platform.isWindows
        ? UpdatePlatform.windows
        : UpdatePlatform.other;

/// AppUpdates.java: Android itself downloads the APK.
const _android = MethodChannel('elysium/updates');

/// What is on this device of [version], whose file has [size] bytes.
Future<UpdateDownload> download(String version, int size) async {
  if (Platform.isAndroid) {
    final answer = await _android.invokeMapMethod<String, Object?>(
      'status',
      {'version': version, 'size': size},
    );
    final progress = (answer?['progress'] as num?)?.toDouble();
    return UpdateDownload(
      DownloadState.values.asNameMap()[answer?['state']] ?? DownloadState.none,
      progress == null || progress < 0 ? null : progress,
    );
  }
  if (Platform.isWindows) return WindowsDownload.of(version, size);
  return const UpdateDownload(DownloadState.none);
}

/// Starts the download, or goes on with one that stopped. Returns at once.
Future<void> startDownload(String url, String version, int size) async {
  if (Platform.isAndroid) {
    await _android.invokeMethod<void>('start', {
      'url': url,
      'version': version,
      'size': size,
      'title': 'Elysium 1937 Scouting App $version',
    });
  } else if (Platform.isWindows) {
    unawaited(WindowsDownload.run(url, version, size));
  }
}

/// Installs a finished download. Returns an error message, or null.
Future<String?> install(String version) async {
  try {
    if (Platform.isAndroid) {
      final answer =
          await _android.invokeMethod<String>('install', {'version': version});
      return answer == 'permission'
          ? 'Allow this app to install updates (Android settings), then try again.'
          : null;
    }
    if (Platform.isWindows) return await _installWindows(version);
  } catch (_) {
    return 'The update could not be installed.';
  }
  return 'Updating is not supported here.';
}

/// Removes the downloaded files of every version but [keep].
Future<void> clean(String? keep) async {
  if (Platform.isAndroid) {
    await _android.invokeMethod<void>('clean', {'version': keep});
  } else if (Platform.isWindows) {
    await WindowsDownload.clean(keep);
  }
}

/// The Android app from before V3.1.0 is still on this phone. It has an icon
/// of its own and stays at its version for ever.
Future<bool> hasOldApp() async =>
    Platform.isAndroid && await _android.invokeMethod<bool>('oldApp') == true;

/// The download of the Windows zip (V3.1.2). It is kept in the temp folder: a
/// download that stopped goes on from there, and a finished one is not
/// downloaded again.
class WindowsDownload {
  WindowsDownload._();

  // The test app stands next to the real one: each has its own downloads.
  static final _prefix =
      SupabaseConfig.isTestApp ? 'elysium_test_update_' : 'elysium_update_';
  static String? _running;
  static double? _progress;
  static bool _failed = false;

  /// Tests use a folder of their own.
  static Directory base = Directory.systemTemp;

  static Directory folder(String version) =>
      Directory('${base.path}${Platform.pathSeparator}$_prefix$version');
  static File zip(String version) =>
      File('${folder(version).path}${Platform.pathSeparator}app.zip');
  static File _part(String version) => File('${zip(version).path}.part');

  static UpdateDownload of(String version, int size) {
    if (_running == version) {
      return UpdateDownload(DownloadState.running, _progress);
    }
    final file = zip(version);
    if (file.existsSync() && (size <= 0 || file.lengthSync() == size)) {
      return const UpdateDownload(DownloadState.ready);
    }
    return UpdateDownload(_failed ? DownloadState.failed : DownloadState.none);
  }

  static Future<void> run(
    String url,
    String version,
    int size, {
    http.Client? client,
  }) async {
    if (_running != null || of(version, size).state == DownloadState.ready) {
      return;
    }
    _running = version;
    _progress = null;
    _failed = false;
    final web = client ?? http.Client();
    IOSink? out;
    try {
      folder(version).createSync(recursive: true);
      final part = _part(version);
      var done = part.existsSync() ? part.lengthSync() : 0;
      if (size > 0 && done >= size) {
        part.deleteSync();
        done = 0;
      }
      final request = http.Request('GET', Uri.parse(url));
      if (done > 0) request.headers['Range'] = 'bytes=$done-';
      final response =
          await web.send(request).timeout(const Duration(seconds: 30));
      // 206: the rest of the file. 200: the server sends all of it again.
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw HttpException('${response.statusCode}');
      }
      if (response.statusCode == 200) done = 0;
      final all = size > 0 ? size : done + (response.contentLength ?? 0);
      out = part.openWrite(
        mode: done > 0 ? FileMode.writeOnlyAppend : FileMode.writeOnly,
      );
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 60))) {
        out.add(chunk);
        done += chunk.length;
        if (all > 0) _progress = done / all;
      }
      await out.close();
      out = null;
      if (all > 0 && part.lengthSync() != all) {
        throw const HttpException('The file is not complete');
      }
      final file = zip(version);
      if (file.existsSync()) file.deleteSync();
      part.renameSync(file.path);
    } catch (_) {
      _failed = true;
    } finally {
      try {
        await out?.close();
      } catch (_) {}
      if (client == null) web.close();
      _running = null;
    }
  }

  static Future<void> clean(String? keep) async {
    try {
      await for (final entry in base.list()) {
        final name = entry.path.split(RegExp(r'[\\/]')).last;
        if (entry is! Directory || !name.startsWith(_prefix)) continue;
        if (name == '$_prefix$keep' || name == '$_prefix$_running') continue;
        try {
          await entry.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }
}

/// Unpacks the downloaded zip next to it, and starts a small script that waits
/// for this app to close, copies the new files over the installed ones and
/// starts the app again.
Future<String?> _installWindows(String version) async {
  final target = File(Platform.resolvedExecutable).parent.path;
  // The script cannot tell the user that Windows refuses, so ask it now.
  try {
    File('$target${Platform.pathSeparator}update_test.tmp')
      ..writeAsStringSync('')
      ..deleteSync();
  } catch (_) {
    return 'Windows does not let the app change its folder. Move the app to '
        'another folder, for example Documents, and try again.';
  }
  final work = WindowsDownload.folder(version);
  final unpacked = Directory('${work.path}${Platform.pathSeparator}app');
  if (unpacked.existsSync()) unpacked.deleteSync(recursive: true);
  try {
    final archive = ZipDecoder()
        .decodeBytes(WindowsDownload.zip(version).readAsBytesSync());
    await extractArchiveToDisk(archive, unpacked.path);
  } catch (_) {
    // A broken file: download it again next time.
    WindowsDownload.zip(version).deleteSync();
    return 'The update could not be downloaded.';
  }
  final exe = unpacked
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.exe'))
      .firstOrNull;
  if (exe == null) return 'The update file is not a Windows app.';
  final source = exe.parent.path;
  final newExe = exe.path.split(RegExp(r'[\\/]')).last;

  final script = File('${work.path}${Platform.pathSeparator}update.cmd');
  script.writeAsStringSync([
    '@echo off',
    // This file is UTF-8: without this, folders with Hebrew names break.
    'chcp 65001 >nul',
    'rem Elysium Scouting App update to $version',
    ':wait',
    'tasklist /FI "PID eq $pid" 2>nul | find "$pid" >nul',
    'if not errorlevel 1 (',
    '  timeout /t 1 /nobreak >nul',
    '  goto wait',
    ')',
    'robocopy "$source" "$target" /E /R:15 /W:1 /NFL /NDL /NJH /NJS >nul',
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
}
