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
    WindowsSwap.clean(File(Platform.resolvedExecutable).parent);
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

/// Puts the files of a new version in the app's folder while the app runs
/// (V3.3). Windows does not let a program in use be overwritten, but it can be
/// moved: the old files go to a folder next to them, which the new version
/// removes when it starts.
///
/// Before V3.3 a script did this after the app closed. Its steps opened black
/// windows, and waited there until somebody closed them.
class WindowsSwap {
  final Directory _old;
  final List<(File, File)> _moved;
  final List<File> _added;
  WindowsSwap._(this._old, this._moved, this._added);

  static const prefix = 'old_version_';

  /// Throws when a file cannot be replaced; then everything is as before.
  static WindowsSwap run(Directory source, Directory target) {
    final swap = WindowsSwap._(target.createTempSync(prefix), [], []);
    try {
      for (final file
          in source.listSync(recursive: true).whereType<File>().toList()) {
        final name = file.path.substring(source.path.length + 1);
        final place = File('${target.path}${Platform.pathSeparator}$name');
        if (place.existsSync()) {
          final aside = File('${swap._old.path}${Platform.pathSeparator}$name');
          aside.parent.createSync(recursive: true);
          place.renameSync(aside.path);
          swap._moved.add((place, aside));
        }
        place.parent.createSync(recursive: true);
        swap._added.add(place);
        file.copySync(place.path);
      }
      return swap;
    } catch (_) {
      swap.undo();
      rethrow;
    }
  }

  /// Back to the version before.
  void undo() {
    for (final file in _added) {
      try {
        if (file.existsSync()) file.deleteSync();
      } catch (_) {}
    }
    for (final (place, aside) in _moved) {
      try {
        aside.renameSync(place.path);
      } catch (_) {}
    }
    // Only when nothing is left in it: a file that did not go back stays.
    if (_old.listSync(recursive: true).whereType<File>().isEmpty) {
      try {
        _old.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Removes what earlier updates left in the app's folder.
  static void clean(Directory target) {
    for (final entry in target.listSync().whereType<Directory>()) {
      if (!entry.path.split(RegExp(r'[\\/]')).last.startsWith(prefix)) continue;
      try {
        entry.deleteSync(recursive: true);
      } catch (_) {} // The version before is still closing: next time.
    }
  }
}

/// Unpacks the downloaded zip next to it, puts its files in the app's folder
/// and starts the new version.
Future<String?> _installWindows(String version) async {
  final target = File(Platform.resolvedExecutable).parent.path;
  // Ask first if Windows lets the app change its folder.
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
  final newExe = exe.path.split(RegExp(r'[\\/]')).last;

  final WindowsSwap swap;
  try {
    swap = WindowsSwap.run(exe.parent, Directory(target));
  } catch (_) {
    return 'The update could not be installed.';
  }
  try {
    await Process.start(
      '$target${Platform.pathSeparator}$newExe',
      const [],
      workingDirectory: target,
      mode: ProcessStartMode.detached,
    );
  } catch (_) {
    swap.undo();
    return 'The update could not be installed.';
  }
  exit(0);
}
