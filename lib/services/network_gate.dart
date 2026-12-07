import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Knows whether the server can be reached right now (V1.4.7).
///
/// Every request to the server goes through [OfflineAwareClient]. While the
/// device is offline (no network, or the last request failed a moment ago)
/// requests fail AT ONCE instead of each one waiting 20-25 seconds for a
/// timeout, so every screen falls back to the data saved on the device right
/// away. The first request after [retryAfter] tries the network again, and
/// so does every request as soon as the device reports a connection again.
class NetworkGate {
  NetworkGate._();

  /// How long after a failed request the next ones fail at once.
  static const Duration retryAfter = Duration(seconds: 30);

  /// The longest one request may take before it counts as "offline".
  static const Duration requestTimeout = Duration(seconds: 20);

  /// True while the device reports no network at all (Wi-Fi and mobile
  /// data both off). Set by SyncService from the connectivity listener.
  static bool _noNetwork = false;
  static DateTime? _failedAt;

  /// Changes whenever the gate opens or closes (for offline badges).
  static final ValueNotifier<bool> offline = ValueNotifier<bool>(false);

  static void _update() {
    final now = isOffline;
    if (offline.value != now) offline.value = now;
  }

  /// Whether requests fail at once right now.
  static bool get isOffline {
    if (_noNetwork) return true;
    final failedAt = _failedAt;
    return failedAt != null &&
        DateTime.now().difference(failedAt) < retryAfter;
  }

  /// The device's network came or went (connectivity listener).
  static void setNetworkAvailable(bool available) {
    _noNetwork = !available;
    if (available) _failedAt = null; // try again right away
    _update();
  }

  static void reportFailure() {
    _failedAt = DateTime.now();
    _update();
  }

  static void reportSuccess() {
    _failedAt = null;
    _update();
  }

  /// Runs [action] with the network tried even if a request failed a moment
  /// ago (for something the user asked for, like logging in). A device with
  /// no network at all still fails at once.
  static Future<T> tryNow<T>(Future<T> Function() action) =>
      runZoned(action, zoneValues: {_forceKey: true});

  static final Object _forceKey = Object();
  static bool get _forced => Zone.current[_forceKey] == true;

  /// Tests only.
  @visibleForTesting
  static void reset() {
    _noNetwork = false;
    _failedAt = null;
    _update();
  }

  /// True for "no connection" errors (not for an answer from the server).
  static bool isNetworkError(Object e) {
    if (e is TimeoutException || e is OfflineException) return true;
    if (e is http.ClientException) return true;
    final text = e.toString();
    return text.contains('SocketException') ||
        text.contains('ClientException') ||
        text.contains('HandshakeException') ||
        text.contains('Failed host lookup') ||
        text.contains('XMLHttpRequest') ||
        text.contains('Connection refused') ||
        text.contains('Connection reset') ||
        text.contains('Connection closed') ||
        text.contains('Network is unreachable');
  }
}

/// Thrown instead of sending a request while [NetworkGate.isOffline].
/// It is an [http.ClientException], so code that already handles "no
/// connection" handles it the same way.
class OfflineException extends http.ClientException {
  OfflineException([Uri? uri])
      : super('Offline: no connection to the server (ClientException)', uri);
}

/// The HTTP client of the Supabase connection: fails at once while offline,
/// gives every request a time limit, and tells [NetworkGate] how requests
/// went.
class OfflineAwareClient extends http.BaseClient {
  OfflineAwareClient([http.Client? inner]) : _inner = inner ?? http.Client();

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (NetworkGate._noNetwork ||
        (NetworkGate.isOffline && !NetworkGate._forced)) {
      throw OfflineException(request.url);
    }
    try {
      final response =
          await _inner.send(request).timeout(NetworkGate.requestTimeout);
      NetworkGate.reportSuccess();
      return response;
    } on TimeoutException {
      NetworkGate.reportFailure();
      throw http.ClientException(
        'The server did not answer in time (ClientException)',
        request.url,
      );
    } catch (e) {
      if (NetworkGate.isNetworkError(e)) NetworkGate.reportFailure();
      rethrow;
    }
  }

  @override
  void close() => _inner.close();
}
