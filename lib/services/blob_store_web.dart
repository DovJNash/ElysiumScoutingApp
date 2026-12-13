import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'blob_store.dart';

BlobStore createBlobStore() => IndexedDbBlobStore();

/// The browser's IndexedDB: room for hundreds of MB instead of the 5 MB of
/// localStorage. The browser is also asked to keep it when space runs low.
class IndexedDbBlobStore implements BlobStore {
  static const _dbName = 'elysium_blobs';
  static const _storeName = 'blobs';

  Future<web.IDBDatabase>? _db;

  Future<web.IDBDatabase> _open() => _db ??= () {
        final done = Completer<web.IDBDatabase>();
        final request = web.window.indexedDB.open(_dbName, 1);
        request.onupgradeneeded = ((web.Event _) {
          (request.result as web.IDBDatabase).createObjectStore(_storeName);
        }).toJS;
        request.onsuccess = ((web.Event _) {
          done.complete(request.result as web.IDBDatabase);
        }).toJS;
        request.onerror = ((web.Event _) {
          done.completeError(StateError('IndexedDB could not be opened'));
        }).toJS;
        try {
          web.window.navigator.storage.persist();
        } catch (_) {}
        return done.future;
      }()
          .catchError((Object e) {
        _db = null; // try again next time
        throw e;
      });

  Future<JSAny?> _request(web.IDBRequest request) {
    final done = Completer<JSAny?>();
    request.onsuccess = ((web.Event _) => done.complete(request.result)).toJS;
    request.onerror = ((web.Event _) =>
        done.completeError(StateError('IndexedDB request failed'))).toJS;
    return done.future;
  }

  Future<void> _finished(web.IDBTransaction tx) {
    final done = Completer<void>();
    tx.oncomplete = ((web.Event _) => done.complete()).toJS;
    tx.onerror = ((web.Event _) {
      if (!done.isCompleted) {
        done.completeError(StateError('IndexedDB could not save'));
      }
    }).toJS;
    tx.onabort = ((web.Event _) {
      if (!done.isCompleted) {
        done.completeError(StateError('IndexedDB could not save'));
      }
    }).toJS;
    return done.future;
  }

  @override
  Future<String?> read(String key) async {
    try {
      final db = await _open();
      final tx = db.transaction(_storeName.toJS, 'readonly');
      final value = await _request(tx.objectStore(_storeName).get(key.toJS));
      return value.isA<JSString>() ? (value as JSString).toDart : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    final db = await _open();
    final tx = db.transaction(_storeName.toJS, 'readwrite');
    tx.objectStore(_storeName).put(value.toJS, key.toJS);
    await _finished(tx);
  }

  @override
  Future<void> delete(String key) async {
    try {
      final db = await _open();
      final tx = db.transaction(_storeName.toJS, 'readwrite');
      tx.objectStore(_storeName).delete(key.toJS);
      await _finished(tx);
    } catch (_) {}
  }
}
