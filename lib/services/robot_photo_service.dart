import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'network_service.dart';
import 'blob_store.dart';

/// The pictures of the robots of an event (V3). They are taken in Pit
/// Scouting, one for each robot, and every team at the event sees them in the
/// Scouting and Super Scouting forms.
///
/// Everything is kept on the device, so the pictures are there without
/// internet, and a new one is sent when the connection is back.
class RobotPhotoService extends ChangeNotifier {
  RobotPhotoService._();
  static final instance = RobotPhotoService._();

  @visibleForTesting
  RobotPhotoService.forTest();

  /// For tests: answers instead of the server.
  @visibleForTesting
  Future<dynamic> Function(String function, Map<String, dynamic> params)?
      debugRpc;

  static const _waitingKey = 'robot_photos_waiting';
  static const _freshFor = Duration(minutes: 3);

  String? _event;
  bool _private = false;
  final Map<int, Uint8List> _photos = {};

  /// Up to when the pictures of [_event] are known.
  String? _since;
  DateTime? _askedAt;
  Future<void>? _opening;

  /// "event|team" of the pictures that were not sent.
  Set<String>? _waiting;
  Future<void>? _sending;

  Uint8List? of(String event, int team) =>
      event == _event ? _photos[team] : null;

  bool isWaiting(String event, int team) =>
      _waiting?.contains('$event|$team') ?? false;

  /// A team that does not share has only its own pictures (V3.2), so its
  /// list does not go on from the one it had before.
  static String _index(String event) => NetworkService.instance.isPrivate
      ? 'robot_photos_own_$event'
      : 'robot_photos_$event';
  static String _blob(String event, int team) => 'robot_photo_${event}_$team';

  Future<Set<String>> _readWaiting() async => _waiting ??= {
        ...switch (await _read(_waitingKey)) {
          final List list => list.map((e) => '$e'),
          _ => const <String>[],
        }
      };

  Future<dynamic> _read(String key) async {
    try {
      final raw = await BlobStore.instance.read(key);
      return raw == null || raw.isEmpty ? null : json.decode(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveIndex() async {
    final event = _event;
    if (event == null) return;
    await BlobStore.instance.write(
      _index(event),
      json.encode({'since': _since, 'teams': _photos.keys.toList()}),
    );
  }

  /// Shows the pictures of [event]: the saved ones at once, then the new ones
  /// of the server.
  Future<void> open(String event) async {
    final private = NetworkService.instance.isPrivate;
    if (_event != event || _private != private) {
      _event = event;
      _private = private;
      _photos.clear();
      _since = null;
      _askedAt = null;
      _opening = null;
      await (_opening = _load(event));
    } else {
      await _opening;
    }
    if (_event != event) return;
    final asked = _askedAt;
    if (asked != null && DateTime.now().difference(asked) < _freshFor) return;
    _askedAt = DateTime.now();
    await _pull(event);
  }

  Future<void> _load(String event) async {
    await _readWaiting();
    final index = await _read(_index(event));
    if (index is! Map) return;
    final loaded = <int, Uint8List>{};
    for (final team in (index['teams'] as List? ?? const [])) {
      try {
        final raw = await BlobStore.instance.read(_blob(event, team as int));
        if (raw != null) loaded[team] = base64Decode(raw);
      } catch (_) {}
    }
    if (_event != event) return;
    _since = index['since'] as String?;
    for (final MapEntry(:key, :value) in loaded.entries) {
      _photos.putIfAbsent(key, () => value);
    }
    notifyListeners();
  }

  Future<dynamic> _rpc(String function, Map<String, dynamic> params) async {
    final account = await AuthService.instance.credentials();
    if (account == null) return null;
    final all = {
      'p_user_id': account.userId,
      'p_password': account.password,
      ...params,
    };
    if (debugRpc case final test?) return test(function, all);
    return Supabase.instance.client
        .rpc(function, params: all)
        .timeout(const Duration(seconds: 40));
  }

  Future<void> _pull(String event) async {
    try {
      final rows = await _rpc('robot_photos_since', {
        'p_competition': event,
        'p_since': _since,
      });
      if (rows is! List || _event != event || rows.isEmpty) return;
      for (final row in rows) {
        final team = (row['team_number'] as num).toInt();
        final at = row['updated_at'].toString();
        final image = row['image'].toString();
        // The one taken on this device is newer until it was sent.
        if (!isWaiting(event, team)) {
          _photos[team] = base64Decode(image);
          await BlobStore.instance.write(_blob(event, team), image);
        }
        _since = at;
      }
      if (_event != event) return;
      await _saveIndex();
      notifyListeners();
    } catch (_) {
      // No connection: what is saved stays, and the next look asks again.
      _askedAt = null;
    }
  }

  /// Saves the picture of a robot and sends it as soon as possible. False:
  /// [picture] is not an image.
  Future<bool> put(String event, int team, Uint8List picture) async {
    final small = await compute(smallRobotPhoto, picture);
    if (small == null) return false;
    if (_event != event) await open(event);
    final waiting = await _readWaiting();
    _photos[team] = small;
    waiting.add('$event|$team');
    await BlobStore.instance.write(_blob(event, team), base64Encode(small));
    await _saveIndex();
    await _saveWaiting();
    notifyListeners();
    unawaited(sendWaiting());
    return true;
  }

  Future<void> _saveWaiting() => BlobStore.instance
      .write(_waitingKey, json.encode((_waiting ?? const {}).toList()));

  /// Sends the pictures that were taken without internet.
  Future<void> sendWaiting() =>
      _sending ??= _send().whenComplete(() => _sending = null);

  Future<void> _send() async {
    for (final key in (await _readWaiting()).toList()) {
      final cut = key.lastIndexOf('|');
      final event = key.substring(0, cut);
      final team = int.tryParse(key.substring(cut + 1)) ?? 0;
      final image = await BlobStore.instance.read(_blob(event, team));
      if (image != null) {
        try {
          final answer = await _rpc('robot_photo_put', {
            'p_competition': event,
            'p_team': team,
            'p_image': image,
            'p_mime': 'image/jpeg',
          });
          if (answer == null) return; // signed out
        } on PostgrestException catch (e) {
          // Only a picture the server will never take is given up.
          if (e.code != '22023' && e.code != '54000') return;
        } catch (_) {
          return;
        }
        // Taken again while it was sent: the new one still has to go.
        if (await BlobStore.instance.read(_blob(event, team)) != image) {
          continue;
        }
      }
      _waiting!.remove(key);
      await _saveWaiting();
      notifyListeners();
    }
  }
}

/// A picture of a robot, small enough for every phone at the event to keep
/// all of them (about 80 KB). Null: not an image.
Uint8List? smallRobotPhoto(Uint8List bytes) {
  img.Image? picture;
  try {
    picture = img.decodeImage(bytes);
  } catch (_) {}
  if (picture == null) return null;
  // The rotation of the phone goes into the picture; where and when it was
  // taken does not leave the phone.
  picture = img.bakeOrientation(picture)..exif = img.ExifData();
  const longest = 900;
  if (picture.width > longest || picture.height > longest) {
    picture = picture.width >= picture.height
        ? img.copyResize(picture,
            width: longest, interpolation: img.Interpolation.average)
        : img.copyResize(picture,
            height: longest, interpolation: img.Interpolation.average);
  }
  var quality = 72;
  var small = img.encodeJpg(picture, quality: quality);
  // The server takes up to 500 000 characters of base64.
  while (small.length > 300000 && quality > 20) {
    quality -= 15;
    small = img.encodeJpg(picture, quality: quality);
  }
  return Uint8List.fromList(small);
}
