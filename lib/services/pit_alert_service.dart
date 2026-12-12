import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/match_title.dart';
import '../models/user_model.dart';
import 'auth_service.dart';
import 'locale_service.dart';

/// A request from a scout to visit a robot's pit after something unusual
/// happened to it in a match (V1.5, "Send to Pit Scouting").
class PitAlert {
  final String id;
  final String competition;
  final String matchLevel;
  final int setNumber;
  final int matchNumber;
  final int reportedTeam;
  final String reporterName;
  final int reporterTeamNumber;
  final String reporterTeamName;
  final DateTime createdAt;

  /// Who took the alert (null: nobody yet).
  final String? claimedBy;
  final String? claimedByName;

  const PitAlert({
    required this.id,
    required this.competition,
    required this.matchLevel,
    required this.setNumber,
    required this.matchNumber,
    required this.reportedTeam,
    required this.reporterName,
    required this.reporterTeamNumber,
    required this.reporterTeamName,
    required this.createdAt,
    this.claimedBy,
    this.claimedByName,
  });

  factory PitAlert.fromRow(Map<String, dynamic> m) {
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    final claimed = '${m['claimed_by'] ?? ''}';
    return PitAlert(
      id: '${m['id']}',
      competition: '${m['competition_id'] ?? ''}',
      matchLevel: '${m['match_level'] ?? 'qm'}',
      setNumber: n('set_number'),
      matchNumber: n('match_number'),
      reportedTeam: n('reported_team'),
      reporterName: '${m['reporter_name'] ?? ''}',
      reporterTeamNumber: n('team_number'),
      reporterTeamName: '${m['team_name'] ?? ''}',
      createdAt:
          DateTime.tryParse('${m['created_at']}')?.toLocal() ?? DateTime.now(),
      claimedBy: claimed.isEmpty ? null : claimed,
      claimedByName: claimed.isEmpty ? null : '${m['claimed_by_name'] ?? ''}',
    );
  }

  String get matchTitle => LocaleService.instance
      .text(fullMatchTitle(matchLevel, setNumber, matchNumber));

  String get _team => reporterTeamName.trim().isEmpty
      ? '$reporterTeamNumber'
      : '${reporterTeamName.trim()} $reporterTeamNumber';

  /// The alert's text, in the app's language.
  String get message => LocaleService.instance.isHebrew
      ? 'לפי $reporterName מקבוצת \u2066$_team\u2069, משהו חריג קרה '
          'לקבוצה \u2066$reportedTeam\u2069 ב$matchTitle. '
          'כדאי לבקר בפיט שלהם.'
      : '$reporterName from team $_team noticed something unusual during '
          '$matchTitle involving team $reportedTeam. Please visit their pit.';
}

/// Sends pit alerts and, on Strategy and Leader accounts, checks for new
/// ones every 20 seconds. [open] is the alert to show now (the oldest one
/// nobody took and this device did not close).
class PitAlertService extends ChangeNotifier {
  PitAlertService._();
  static final instance = PitAlertService._();

  static const _every = Duration(seconds: 20);

  Timer? _timer;
  String? _account;
  bool _checking = false;
  List<PitAlert> _alerts = const [];
  final Set<String> _closed = {};

  static bool receives(UserModel? user) =>
      user != null &&
      !user.isFtc &&
      (user.role == UserRole.strategy || user.role == UserRole.leader);

  PitAlert? get open {
    for (final alert in _alerts) {
      if (alert.claimedBy == null && !_closed.contains(alert.id)) {
        return alert;
      }
    }
    return null;
  }

  /// Starts or stops checking, following who is signed in. Alerts sent
  /// without internet are sent now and then every 30 seconds until they go.
  void follow(UserModel? user) {
    if (user != null) {
      _flushTimer ??= Timer.periodic(
        const Duration(seconds: 30),
        (_) => unawaited(flushPending()),
      );
      unawaited(flushPending());
    } else {
      _flushTimer?.cancel();
      _flushTimer = null;
    }
    final account = receives(user) ? user!.id : null;
    if (account == _account) return;
    _account = account;
    _timer?.cancel();
    _timer = null;
    _alerts = const [];
    _closed.clear();
    if (account != null) {
      _timer = Timer.periodic(_every, (_) => check());
      unawaited(check());
    }
    notifyListeners();
  }

  Future<void> check() async {
    if (_checking || _account == null) return;
    _checking = true;
    try {
      final account = await AuthService.instance.credentials();
      if (account == null) return;
      final rows = await Supabase.instance.client.rpc(
        'team_pit_alerts',
        params: {'p_user_id': account.userId, 'p_password': account.password},
      ).timeout(const Duration(seconds: 15));
      if (rows is! List) return;
      _alerts = [
        for (final row in rows)
          if (row is Map) PitAlert.fromRow(Map<String, dynamic>.from(row)),
      ];
      notifyListeners();
    } catch (e) {
      if (kDebugMode) debugPrint('Pit alerts: $e');
    } finally {
      _checking = false;
    }
  }

  /// Preview builds only (PIT_ALERT_DEMO): shows [alert] as if it came from
  /// the server. Taking it opens the form without asking the server.
  void debugShow(PitAlert alert) {
    _alerts = [..._alerts, alert];
    notifyListeners();
  }

  /// Closes [alert] on this device only.
  void close(PitAlert alert) {
    _closed.add(alert.id);
    notifyListeners();
  }

  static const _pendingKey = 'pit_alerts_pending_v1';

  /// Alerts are useful for a few hours: older unsent ones are dropped.
  static const _keepPending = Duration(hours: 3);

  Timer? _flushTimer;
  bool _flushing = false;

  /// Sends an alert. Without internet it is kept on the device and sent as
  /// soon as there is a connection. [ok]: sent or kept; [message]: what to
  /// tell the scout.
  Future<({bool ok, String message})> send({
    required String competition,
    required String matchLevel,
    required int setNumber,
    required int matchNumber,
    required int reportedTeam,
  }) async {
    final alert = {
      'p_competition_id': competition,
      'p_match_level': matchLevel,
      'p_set_number': setNumber,
      'p_match_number': matchNumber,
      'p_reported_team': reportedTeam,
      'at': DateTime.now().toUtc().toIso8601String(),
    };
    switch (await _sendOne(alert)) {
      case true:
        return (ok: true, message: 'Sent to Pit Scouting');
      case false:
        return (
          ok: false,
          message: 'Could not send. Check the internet connection and try again.',
        );
      case null:
        await _savePending([...await _pending(), alert]);
        return (
          ok: true,
          message: 'No internet: it will be sent as soon as there is a connection.',
        );
    }
  }

  /// true: sent; false: the server refused it (never retried); null: no
  /// connection (try again later).
  Future<bool?> _sendOne(Map<String, dynamic> alert) async {
    final account = await AuthService.instance.credentials();
    if (account == null) return null;
    try {
      await Supabase.instance.client.rpc(
        'send_pit_alert',
        params: {
          'p_user_id': account.userId,
          'p_password': account.password,
          for (final e in alert.entries)
            if (e.key.startsWith('p_')) e.key: e.value,
        },
      ).timeout(const Duration(seconds: 15));
      return true;
    } on PostgrestException catch (e) {
      if (kDebugMode) debugPrint('Send pit alert refused: $e');
      return false;
    } catch (e) {
      if (kDebugMode) debugPrint('Send pit alert: $e');
      return null;
    }
  }

  /// Sends the alerts kept while there was no internet.
  Future<void> flushPending() async {
    if (_flushing) return;
    _flushing = true;
    try {
      final pending = await _pending();
      if (pending.isEmpty) return;
      final left = <Map<String, dynamic>>[];
      for (final alert in pending) {
        final at = DateTime.tryParse('${alert['at']}');
        if (at == null || DateTime.now().toUtc().difference(at) > _keepPending) {
          continue;
        }
        if (await _sendOne(alert) == null) left.add(alert);
      }
      await _savePending(left);
    } finally {
      _flushing = false;
    }
  }

  Future<List<Map<String, dynamic>>> _pending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_pendingKey);
      if (raw == null) return [];
      return [
        for (final item in json.decode(raw) as List)
          if (item is Map) Map<String, dynamic>.from(item),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _savePending(List<Map<String, dynamic>> alerts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (alerts.isEmpty) {
        await prefs.remove(_pendingKey);
      } else {
        await prefs.setString(_pendingKey, json.encode(alerts));
      }
    } catch (_) {}
  }

  /// Takes [alert]: everyone else's alert closes at their next check.
  /// Returns null when it is this account's now, or the name of who took it
  /// first ('' when it could not be reached).
  Future<String?> claim(PitAlert alert) async {
    if (alert.id.startsWith('demo-')) {
      close(alert);
      return null;
    }
    final account = await AuthService.instance.credentials();
    if (account == null) return '';
    try {
      final rows = await Supabase.instance.client.rpc(
        'claim_pit_alert',
        params: {
          'p_user_id': account.userId,
          'p_password': account.password,
          'p_alert_id': alert.id,
        },
      ).timeout(const Duration(seconds: 15));
      final row = rows is List && rows.isNotEmpty && rows.first is Map
          ? rows.first as Map
          : null;
      _closed.add(alert.id);
      unawaited(check());
      notifyListeners();
      if (row != null && row['claimed'] == true) return null;
      return '${row?['claimed_by_name'] ?? ''}';
    } catch (e) {
      if (kDebugMode) debugPrint('Claim pit alert: $e');
      return '';
    }
  }
}
