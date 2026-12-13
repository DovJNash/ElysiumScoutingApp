import 'blob_store_io.dart' if (dart.library.js_interop) 'blob_store_web.dart'
    as platform;

/// Big text values kept on the device (V2.2.1), outside shared_preferences:
/// on the website in IndexedDB (localStorage holds only about 5 MB for the
/// whole site, and a save that does not fit fails without a word), elsewhere
/// in files in the app's own folder.
abstract class BlobStore {
  static BlobStore? _instance;

  static BlobStore get instance => _instance ??= platform.createBlobStore();

  /// Tests: use [store] instead of the device's.
  static set debugInstance(BlobStore? store) => _instance = store;

  /// The text saved under [key], or null.
  Future<String?> read(String key);

  /// Saves [value] under [key]. Throws when it cannot be saved.
  Future<void> write(String key, String value);

  Future<void> delete(String key);
}

/// Keeps everything in memory (tests).
class MemoryBlobStore implements BlobStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}
