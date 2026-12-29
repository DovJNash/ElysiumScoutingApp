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

  /// V3.1.2: how long a request that only reads may take while nothing else
  /// arrives either. Connected to a Wi-Fi without internet, requests get no
  /// error, they just hang; the saved data is used after this time.
  static const Duration readTimeout = Duration(seconds: 6);

  /// The same for a server function: it waits for another website (The Blue
  /// Alliance, FTCScout, Nexus), so it may be slow while the server is fine.
  static const Duration functionTimeout = Duration(seconds: 12);

  /// True while the device reports no network at all (Wi-Fi and mobile
  /// data both off). Set by SyncService from the connectivity listener.
  static bool _noNetwork = false;
  static DateTime? _failedAt;

  /// The last answer of the server.
  static DateTime? _answeredAt;

  /// After [retryAfter] one request tries the network; until it is back the
  /// others still use the saved data.
  static bool _trying = false;

  /// Completes when the gate closes, so reads that are waiting stop too.
  static Completer<void> _closed = Completer<void>();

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
        (_trying || DateTime.now().difference(failedAt) < retryAfter);
  }

  /// The device's network came or went (connectivity listener).
  static void setNetworkAvailable(bool available) {
    _noNetwork = !available;
    if (available) {
      _failedAt = null; // try again right away
    } else {
      _close();
    }
    _update();
  }

  static void reportFailure() {
    _failedAt = DateTime.now();
    _close();
    _update();
  }

  static void reportSuccess() {
    _failedAt = null;
    _answeredAt = DateTime.now();
    _update();
  }

  static void _close() {
    final closed = _closed;
    _closed = Completer<void>();
    if (!closed.isCompleted) closed.complete();
  }

  static bool _isFunction(Uri url) => url.path.contains('/functions/');

  /// Whether the server answered anything since [time].
  static bool _answeredSince(DateTime time) =>
      !(_answeredAt?.isBefore(time) ?? true);

  /// Requests that only read. They can be given up at any time; a form that
  /// is being sent cannot.
  static bool isRead(Uri url, {String method = 'POST'}) {
    final path = url.path;
    if (method == 'GET' || _isFunction(url)) return true;
    final name = path.contains('/rpc/') ? path.split('/').last : '';
    return RegExp(
          r'(_since|_get|_status|_leaders|_requests|_members|_logos|_needed'
          r'|_event_assignments|_member_match_assignments|my_match_assignments'
          r'|_pit_scouting|_pit_alerts|_team_forms)$',
        ).hasMatch(name) &&
        !name.contains('submit_');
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
    _answeredAt = null;
    _trying = false;
    _closed = Completer<void>();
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
    // The one that finds out whether the internet is back.
    final trial = NetworkGate._failedAt != null && !NetworkGate._trying;
    if (trial) NetworkGate._trying = true;
    final started = DateTime.now();
    try {
      final response = NetworkGate._forced ||
              !NetworkGate.isRead(request.url, method: request.method)
          ? await _inner.send(request).timeout(NetworkGate.requestTimeout)
          : await _read(request);
      NetworkGate.reportSuccess();
      return response;
    } on TimeoutException {
      // One slow request does not mean that the internet is gone.
      if (!NetworkGate._isFunction(request.url) &&
          !NetworkGate._answeredSince(started)) {
        NetworkGate.reportFailure();
      }
      throw http.ClientException(
        'The server did not answer in time (ClientException)',
        request.url,
      );
    } catch (e) {
      if (e is! OfflineException && NetworkGate.isNetworkError(e)) {
        NetworkGate.reportFailure();
      }
      rethrow;
    } finally {
      if (trial) NetworkGate._trying = false;
    }
  }

  /// Gives up when the gate closes, and after [NetworkGate.readTimeout] when
  /// nothing at all came from the server since. While other answers arrive,
  /// only this one is slow and gets its whole time.
  Future<http.StreamedResponse> _read(http.BaseRequest request) {
    final started = DateTime.now();
    final done = Completer<http.StreamedResponse>();
    void fail(Object error) {
      if (!done.isCompleted) done.completeError(error);
    }

    final timers = [
      Timer(
          NetworkGate._isFunction(request.url)
              ? NetworkGate.functionTimeout
              : NetworkGate.readTimeout, () {
        if (!NetworkGate._answeredSince(started)) {
          fail(TimeoutException('No answer from the server'));
        }
      }),
      Timer(NetworkGate.requestTimeout,
          () => fail(TimeoutException('No answer from the server'))),
    ];
    NetworkGate._closed.future.then((_) => fail(OfflineException(request.url)));
    _inner.send(request).then((response) {
      if (!done.isCompleted) {
        done.complete(response);
      } else {
        // Too late for this screen, but the server is there again.
        NetworkGate.reportSuccess();
        response.stream.drain<void>().ignore();
      }
    }, onError: fail);
    return done.future.whenComplete(() {
      for (final timer in timers) {
        timer.cancel();
      }
    });
  }

  @override
  void close() => _inner.close();
}
