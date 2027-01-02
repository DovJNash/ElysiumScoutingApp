import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/services/update_installer_io.dart';
import 'package:frc_scouting_app/services/update_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// V3.1.2: a download goes on where it stopped, and a file that is already
/// here is not downloaded again.
void main() {
  final whole = List<int>.generate(5000, (i) => i % 251);
  const url = 'https://example.com/app.zip';
  late Directory base;

  setUp(() {
    base = Directory.systemTemp.createTempSync('v312_updates');
    WindowsDownload.base = base;
  });
  tearDown(() => base.deleteSync(recursive: true));

  /// A server that breaks off after [until] bytes.
  http.Client server(List<String?> ranges, {int? until}) =>
      MockClient.streaming((request, _) async {
        final range = request.headers['Range'];
        ranges.add(range);
        final from = range == null
            ? 0
            : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)![1]!);
        Stream<List<int>> body() async* {
          yield whole.sublist(from, until);
          if (until != null) throw const SocketException('Connection lost');
        }

        return http.StreamedResponse(body(), range == null ? 200 : 206);
      });

  test('a download that stopped goes on from there', () async {
    final ranges = <String?>[];
    await WindowsDownload.run(url, '9.9.9', 5000,
        client: server(ranges, until: 2000));
    expect(WindowsDownload.of('9.9.9', 5000).state, DownloadState.failed);
    await WindowsDownload.run(url, '9.9.9', 5000, client: server(ranges));
    expect(ranges, [null, 'bytes=2000-']);
    expect(WindowsDownload.of('9.9.9', 5000).state, DownloadState.ready);
    expect(WindowsDownload.zip('9.9.9').readAsBytesSync(), whole);
  });

  test('a version that is already here is not downloaded again', () async {
    final ranges = <String?>[];
    await WindowsDownload.run(url, '9.9.9', 5000, client: server(ranges));
    await WindowsDownload.run(url, '9.9.9', 5000, client: server(ranges));
    expect(ranges, hasLength(1));
    // Not the size of the release: this is not that file.
    expect(WindowsDownload.of('9.9.9', 6000).state, DownloadState.none);
  });

  test('only the files of the newest version stay', () async {
    for (final version in ['9.9.8', '9.9.9']) {
      await WindowsDownload.run(url, version, 5000, client: server([]));
    }
    await WindowsDownload.clean('9.9.9');
    expect(WindowsDownload.of('9.9.8', 5000).state, DownloadState.none);
    expect(WindowsDownload.of('9.9.9', 5000).state, DownloadState.ready);
    await WindowsDownload.clean(null);
    expect(WindowsDownload.of('9.9.9', 5000).state, DownloadState.none);
  });

  group('putting a new Windows version in place (V3.3)', () {
    late Directory source, target;
    File file(Directory folder, String name) =>
        File('${folder.path}${Platform.pathSeparator}'
            '${name.replaceAll('/', Platform.pathSeparator)}');
    void put(Directory folder, Map<String, String> files) {
      files.forEach((name, text) => file(folder, name)
        ..createSync(recursive: true)
        ..writeAsStringSync(text));
    }

    Iterable<String> leftovers() => target
        .listSync()
        .map((e) => e.path.split(Platform.pathSeparator).last)
        .where((name) => name.startsWith(WindowsSwap.prefix));

    setUp(() {
      source = Directory('${base.path}${Platform.pathSeparator}new')
        ..createSync();
      target = Directory('${base.path}${Platform.pathSeparator}תיקייה שלי')
        ..createSync();
      put(source,
          {'app.exe': 'new', 'data/app.so': 'new', 'data/more.txt': 'new'});
      put(target, {'app.exe': 'old', 'data/app.so': 'old', 'mine.txt': 'mine'});
    });

    test('replaces the files, and leaves those of the user', () {
      WindowsSwap.run(source, target);
      expect(file(target, 'app.exe').readAsStringSync(), 'new');
      expect(file(target, 'data/app.so').readAsStringSync(), 'new');
      expect(file(target, 'data/more.txt').readAsStringSync(), 'new');
      expect(file(target, 'mine.txt').readAsStringSync(), 'mine');
    });

    test('the old files go at the next start', () {
      WindowsSwap.run(source, target);
      expect(leftovers(), hasLength(1));
      WindowsSwap.clean(target);
      expect(leftovers(), isEmpty);
      expect(file(target, 'app.exe').readAsStringSync(), 'new');
    });

    test('undo brings the version before back', () {
      WindowsSwap.run(source, target).undo();
      expect(file(target, 'app.exe').readAsStringSync(), 'old');
      expect(file(target, 'data/app.so').readAsStringSync(), 'old');
      expect(file(target, 'data/more.txt').existsSync(), isFalse);
      expect(leftovers(), isEmpty);
    });

    test('a file that Windows keeps closed: everything stays as it was', () {
      final busy = file(target, 'data/app.so').openSync(mode: FileMode.append);
      try {
        expect(() => WindowsSwap.run(source, target),
            throwsA(isA<FileSystemException>()));
      } finally {
        busy.closeSync();
      }
      expect(file(target, 'app.exe').readAsStringSync(), 'old');
      expect(file(target, 'data/app.so').readAsStringSync(), 'old');
      expect(file(target, 'data/more.txt').existsSync(), isFalse);
      expect(leftovers(), isEmpty);
    }, skip: !Platform.isWindows);

    test('no window of another program: no script, no console tools', () {
      final code =
          File('lib/services/update_installer_io.dart').readAsStringSync();
      for (final tool in [
        'cmd',
        'tasklist',
        'robocopy',
        'powershell',
        '.bat'
      ]) {
        expect(code.contains("'$tool"), isFalse, reason: tool);
      }
    });
  });

  test('a release is remembered with its sizes', () {
    final release = UpdateService.parseRelease({
      'tag_name': 'v9.9.9',
      'assets': [
        {'name': 'a.apk', 'browser_download_url': 'u', 'size': 7},
        {'name': 'a-windows-x64.zip', 'browser_download_url': 'w', 'size': 8},
      ],
    })!;
    final again = AppRelease.fromJson(
      Map<String, dynamic>.from(
          json.decode(json.encode(release.toJson())) as Map),
    );
    expect(again.version, '9.9.9');
    expect(again.assetFor(UpdatePlatform.android), 'u');
    expect(again.sizeFor(UpdatePlatform.android), 7);
    expect(again.sizeFor(UpdatePlatform.windows), 8);
    expect(again.sizeFor(UpdatePlatform.web), 0);
  });
}
