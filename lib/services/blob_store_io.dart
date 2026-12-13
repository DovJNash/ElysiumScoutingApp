import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'blob_store.dart';

BlobStore createBlobStore() => FileBlobStore();

/// One file per key in the app's support folder.
class FileBlobStore implements BlobStore {
  Future<Directory>? _dir;

  Future<Directory> _folder() => _dir ??= () async {
        final base = await getApplicationSupportDirectory();
        final dir = Directory('${base.path}${Platform.pathSeparator}blobs');
        await dir.create(recursive: true);
        return dir;
      }();

  Future<File> _file(String key) async {
    final dir = await _folder();
    final name = base64Url.encode(utf8.encode(key)).replaceAll('=', '');
    return File('${dir.path}${Platform.pathSeparator}$name.json');
  }

  @override
  Future<String?> read(String key) async {
    try {
      final file = await _file(key);
      return await file.exists() ? await file.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    final file = await _file(key);
    // Write next to it first, so a crash halfway never leaves half a file.
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(value, flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> delete(String key) async {
    try {
      final file = await _file(key);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
