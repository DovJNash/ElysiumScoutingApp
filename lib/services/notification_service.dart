import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../models/team_model.dart';
import '../models/user_model.dart';
import 'app_navigation.dart';
import 'app_settings_service.dart';
import 'auth_service.dart';
import 'current_event.dart';
import 'data_repository.dart';
import 'locale_service.dart';
import 'match_assignment_service.dart';
import 'match_reminder_service.dart';
import 'network_gate.dart';
import 'nexus_service.dart';
import 'notification_device.dart';
import 'notification_plan.dart';
import 'schedule_service.dart';
import 'tba_service.dart';
import 'update_service.dart';
import '../widgets/app_back.dart' show FormFocus;

/// Android starts this about every 15 minutes while the app is closed, in an
/// isolate of its own.
@pragma('vm:entry-point')
void notificationWorker() =>
    runNotificationWorker(NotificationService.checkWhileClosed);

/// Notifications from the device itself (V3.1.2): a reminder before every
/// match of this account, new assignments, and new versions. There is no
/// server that sends them. The reminders are alarms on the device, so they
/// come without internet and with the app closed.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  /// Tests: a service with a pretend [device].
  @visibleForTesting
  NotificationService.withDevice(NotificationDevice device) : _device = device;

  static const assignmentsId = 1;
  static const updateId = 2;

  static const _stateKey = 'elysium_notify_state';
  static const _eventKey = 'elysium_notify_event';
  static const _askedKey = 'elysium_notify_asked';
  static const _startsKey = 'elysium_notify_starts';
  static const _versionKey = 'elysium_notify_version';
  static const _versionAtKey = 'elysium_notify_version_at';
  static String _toldKey(String userId) => 'elysium_notify_told_$userId';

  NotificationDevice? _device;
  GlobalKey<NavigatorState>? _navigator;

  /// Whether this device shows notifications (for the switches in the
  /// profile).
  final available = ValueNotifier<bool>(false);

  /// Somebody is looking at the app: it shows the news by itself.
  bool _watched = true;

  /// This is the worker, with the app closed. It never opens the database of
  /// the forms.
  bool _closed = false;
  bool _checksWhileClosed = false;
  bool? _checking;
  int _starts = 0;
  Timer? _soon;
  DateTime _checkedAt = DateTime.now();
  final Map<String, List<NexusMatch>> _live = {};

  /// The alarms are set again once per start: some phones drop them when they
  /// stop an app.
  bool _fresh = true;

  AppSettingsService get _settings => AppSettingsService.instance;
  UserModel? get _user => AuthService.instance.currentUser;
  String _t(String text) => LocaleService.instance.text(text);

  /// One thing at a time: they read and write the same notes.
  Future<void> _queue = Future.value();
  Future<void> _run(Future<void> Function() work) =>
      _queue = _queue.then((_) async {
        try {
          await work();
        } catch (e) {
          debugPrint('Notifications: $e');
        }
      });

  /// Starts with the app. [checkWhileClosed]: false for the test app, whose
  /// pretend server only exists while it is open.
  Future<void> start({
    required GlobalKey<NavigatorState> navigator,
    bool checkWhileClosed = true,
  }) async {
    final device = _device ??= NotificationDevice.create();
    if (device == null) return;
    _navigator = navigator;
    _checksWhileClosed = checkWhileClosed && device.checksWhileClosed;
    await device.initialize(onTap: _open);
    available.value = true;

    if (_user != null) {
      final prefs = await SharedPreferences.getInstance();
      _starts = (prefs.getInt(_startsKey) ?? 0) + 1;
      if (_starts < 10) await prefs.setInt(_startsKey, _starts);
    }

    AppLifecycleListener(onStateChange: _onLifecycle);
    AuthService.instance.addListener(_onAccount);
    _settings.addListener(_onAccount);
    MatchAssignmentService.instance.answered.addListener(() => _run(_news));
    UpdateService.instance.addListener(_onUpdate);
    for (final Listenable source in [
      DataRepository.instance,
      CurrentEvent.instance,
      LocaleService.instance,
      ScheduleService.instance.changed,
    ]) {
      source.addListener(_syncSoon);
    }
    Timer.periodic(const Duration(minutes: 2), (_) => _onTimer());
    if (_checksWhileClosed) device.answerWorker(check);
    _onAccount();
    // What the app learned before this started.
    _onUpdate();
    if (MatchAssignmentService.instance.answered.value > 0) _run(_news);

    final payload = await device.openedBy();
    if (payload != null) await _open(payload);
  }

  void _onLifecycle(AppLifecycleState state) {
    final watched = state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (watched == _watched) return;
    _watched = watched;
    if (watched) {
      _run(() async => _device?.cancel(assignmentsId));
      _syncSoon();
    } else {
      // A form may have been sent a second ago.
      _soon?.cancel();
      _run(_sync);
    }
  }

  void _onAccount() {
    final on = _user != null && NoticeKind.values.any(_settings.notifies);
    if (_checksWhileClosed && on != _checking) {
      _checking = on;
      _run(() async => on
          ? await _device!.startChecking(notificationWorker)
          : await _device!.stopChecking());
    }
    if (_user == null) {
      // Logged out: the alarms go now, the app may be closed in a second.
      _soon?.cancel();
      _run(_sync);
    } else {
      _syncSoon();
    }
  }

  void _onTimer() {
    if (_watched) {
      _syncSoon();
    } else if (!_checksWhileClosed &&
        DateTime.now().difference(_checkedAt) > const Duration(minutes: 15)) {
      check(); // Windows, with the app minimized
    }
  }

  void _syncSoon() {
    if (_soon?.isActive ?? false) return;
    _soon = Timer(const Duration(seconds: 2), () => _run(_sync));
  }

  String? _seenVersion;
  void _onUpdate() {
    final update = UpdateService.instance;
    if (update.state != UpdateState.available) return;
    if (update.latest?.version == _seenVersion) return;
    _seenVersion = update.latest?.version;
    _run(_updateNews);
  }

  // The check while nobody looks at the app.

  /// What [notificationWorker] does when the app is closed.
  static Future<void> checkWhileClosed() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    await LocaleService.instance.initialize();
    await AppSettingsService.instance.initialize();
    await AuthService.instance.restoreSession();
    final device = NotificationDevice.create();
    if (device == null || AuthService.instance.currentUser == null) return;
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
      httpClient: OfflineAwareClient(),
      // The Google session belongs to the app itself.
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
    );
    await device.initialize();
    final service = instance
      .._device = device
      .._closed = true
      .._fresh = false
      .._watched = false;
    await service.check();
  }

  /// Asks the server for the assignments and the schedule, and GitHub for a
  /// new version; as little as possible.
  Future<void> check() => _run(() async {
        if (_watched || _user == null) return;
        _checkedAt = DateTime.now();
        final active = (await _near()).isNotEmpty;
        if (active &&
            (_settings.notifies(NoticeKind.matches) ||
                _settings.notifies(NoticeKind.assignments))) {
          await _askServer();
        }
        await _checkVersion(active: active);
        await _sync();
      });

  Future<void> _askServer() async {
    final service = MatchAssignmentService.instance;
    final before = service.answered.value;
    try {
      await service.loadMine(refresh: true);
    } catch (_) {
      return;
    }
    if (service.answered.value == before) return; // no internet
    await _news();
    if (!_settings.notifies(NoticeKind.matches)) return;
    final near = await _near();
    final events = {
      for (final a in await _outstanding()) a.competitionId,
    }.where(near.contains).take(2);
    for (final event in events) {
      try {
        await ScheduleService.instance.matchesFor(event);
        await _askLive(event);
      } catch (_) {
        // The saved schedule is used.
      }
    }
  }

  Future<void> _askLive(String event) async {
    final live = await NexusService.instance.matchesFor(event);
    if (live != null) _live[event] = live;
  }

  /// The events that are on or start in the next two days, from what is saved
  /// on this device. Nothing here: no reason to ask the server.
  Future<Set<String>> _near() async {
    final now = DateTime.now();
    final near = <String>{};
    for (final year in CompetitionRepository.seasons) {
      for (final e
          in await TbaService.instance.cachedIsraeliEvents(year: year)) {
        if (eventIsNear(e.startDate, e.endDate, now)) near.add(e.key);
      }
    }
    final event = await _savedEvent();
    if (event != null) {
      final opened =
          DateTime.fromMillisecondsSinceEpoch(event['opened'] as int);
      // A competition a Leader made has no dates: while it is used.
      final used = event['start'] == '' &&
          now.difference(opened) < const Duration(days: 2);
      if (used || eventIsNear(event['start'] as String, '', now)) {
        near.add(event['id'] as String);
      }
    }
    final mine = await _outstanding();
    final schedules = await _schedules(mine);
    for (final a in mine) {
      if (startOf(a, schedules)?.isAfter(now) ?? false) {
        near.add(a.competitionId);
      }
    }
    return near;
  }

  Future<void> _checkVersion({required bool active}) async {
    if (!_settings.notifies(NoticeKind.updates)) return;
    final prefs = await SharedPreferences.getInstance();
    final last =
        DateTime.fromMillisecondsSinceEpoch(prefs.getInt(_versionAtKey) ?? 0);
    // GitHub answers one network 60 times an hour, and at an event many
    // phones share one.
    final wait = active ? const Duration(hours: 1) : const Duration(days: 1);
    if (DateTime.now().difference(last) < wait) return;
    await prefs.setInt(_versionAtKey, DateTime.now().millisecondsSinceEpoch);
    await UpdateService.instance.check(quiet: true);
    await _updateNews();
  }

  // The news.

  Future<void> _updateNews() async {
    final update = UpdateService.instance;
    final version = update.latest?.version;
    if (update.state != UpdateState.available || version == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_versionKey) == version) return;
    if (!_watched) {
      if (!_settings.notifies(NoticeKind.updates)) return;
      await _device?.show(
        updateId,
        NoticeKind.updates,
        title: _t('Version {version} is available')
            .replaceAll('{version}', '\u2068$version\u2069'),
      );
    }
    await prefs.setString(_versionKey, version);
  }

  /// The server answered: is there something this account was not told?
  Future<void> _news() async {
    final user = _user;
    if (user == null) return;
    final now = await MatchAssignmentService.instance.loadSaved();
    final prefs = await SharedPreferences.getInstance();
    final key = _toldKey(user.id);
    final saved = prefs.getString(key);
    final list = json.encode([for (final a in now) a.toMap()]);
    if (saved != list) {
      final told = _readAssignments(saved);
      final all = [...now, ...?told];
      final schedules = await _schedules(all);
      final done = await _done(user, all);
      final time = DateTime.now();
      final news = assignmentNews(
        told: told,
        now: now,
        over: (a) =>
            done.contains(assignmentKey(a)) ||
            isOver(a, schedules, time, _live),
      );
      await prefs.setString(key, list);
      if (!news.isEmpty &&
          !_watched &&
          _settings.notifies(NoticeKind.assignments)) {
        await _device?.show(
          assignmentsId,
          NoticeKind.assignments,
          title: assignmentNewsText(news, _t),
        );
      }
    }
    _syncSoon();
  }

  static List<MatchAssignment>? _readAssignments(String? raw) {
    if (raw == null) return null;
    try {
      return [
        for (final row in json.decode(raw) as List)
          MatchAssignment.fromMap(Map<String, dynamic>.from(row as Map)),
      ];
    } catch (_) {
      return null;
    }
  }

  // The reminders of the matches.

  /// Sets the alarms of the next matches, and takes back the ones that are
  /// not right any more.
  Future<void> _sync() async {
    final device = _device;
    if (device == null) return;
    final prefs = await SharedPreferences.getInstance();
    final user = _user;
    if (!_closed) await _saveEvent(prefs);

    var state = _State.read(prefs.getString(_stateKey));
    final alarms = {
      for (final id in await device.scheduled())
        if (id >= 1000) id,
    };
    if (state.user != (user?.id ?? '')) {
      // Another account, or logged out: nothing of the one before stays.
      for (final id in {...alarms, ...state.reminded.keys.map(noticeId)}) {
        await device.cancel(id);
      }
      await device.cancel(assignmentsId);
      alarms.clear();
      state = _State(user: user?.id ?? '');
    }

    final now = DateTime.now();
    final arriving = <String, _Planned>{};
    state.planned.removeWhere((key, plan) {
      if (plan.at.isAfter(now)) return false;
      if (!alarms.contains(noticeId(key))) {
        state.reminded[key] = plan.start; // it was shown
      } else if (now.difference(plan.at) < const Duration(minutes: 1)) {
        arriving[key] = plan; // any moment now: not taken back
      }
      // Else the phone dropped the alarm, or is very late: planned again.
      return true;
    });

    final mine = user == null ? <MatchAssignment>[] : await _outstanding();
    if (user != null) await _maybeAsk(prefs, hasMatches: mine.isNotEmpty);

    // The form was sent, or somebody else scouts it now.
    final still = mine.map(noticeKey).toSet();
    for (final key in state.reminded.keys.toList()) {
      if (still.contains(key)) continue;
      state.reminded.remove(key);
      await device.cancel(noticeId(key));
    }

    final notices = <MatchNotice>[];
    if (_settings.notifies(NoticeKind.matches)) {
      final schedules = await _schedules(mine);
      await _refreshLive(mine, schedules, now);
      notices.addAll(planReminders(
        assignments: mine,
        schedules: schedules,
        live: _live,
        reminded: state.reminded,
        // Not the time from above: the question may have been open for long.
        now: DateTime.now(),
      ));
      notices.removeWhere((n) => arriving.containsKey(n.key));
      arriving.removeWhere((key, _) => !still.contains(key));
    } else {
      arriving.clear();
    }

    final planned = <String, _Planned>{...arriving};
    final wanted = <int>{...arriving.keys.map(noticeId)};
    for (final notice in notices) {
      final id = noticeId(notice.key);
      final title = startsInText(notice.minutes, _t);
      final body = noticeBody(notice, _t, _teamName(prefs));
      final payload =
          json.encode({'user': user!.id, 'assignment': notice.first.toMap()});
      final at = notice.showAt;
      if (at == null) {
        // The alarm of the time before, if there was one, is not needed.
        if (alarms.remove(id)) await device.cancel(id);
        await device.show(id, NoticeKind.matches,
            title: title, body: body, payload: payload);
        state.reminded[notice.key] = notice.startsAt;
        continue;
      }
      wanted.add(id);
      final text = '$title|$body|$payload';
      final before = state.planned[notice.key];
      if (_fresh ||
          !alarms.contains(id) ||
          before?.text != text ||
          before?.at.millisecondsSinceEpoch != at.millisecondsSinceEpoch) {
        if (alarms.contains(id)) await device.cancel(id);
        await device.schedule(id, NoticeKind.matches,
            at: at, title: title, body: body, payload: payload);
      }
      planned[notice.key] =
          _Planned(at: at, start: notice.startsAt, text: text);
    }
    for (final id in alarms.difference(wanted)) {
      await device.cancel(id);
    }
    _fresh = false;
    state.planned = planned;
    final raw = state.write();
    if (raw != prefs.getString(_stateKey)) {
      await prefs.setString(_stateKey, raw);
    }
  }

  /// The live times of the open event, when one of these matches is soon.
  Future<void> _refreshLive(
    List<MatchAssignment> mine,
    Map<String, List<TbaMatch>> schedules,
    DateTime now,
  ) async {
    final event = CurrentEvent.instance.competition?.id;
    if (_closed || !_watched || event == null || NetworkGate.isOffline) return;
    final soon = mine.any((a) {
      if (a.competitionId != event) return false;
      final start = startOf(a, schedules, _live);
      return start != null &&
          start.difference(now).abs() < const Duration(hours: 3);
    });
    if (soon) await _askLive(event);
  }

  /// The assignments without a form.
  Future<List<MatchAssignment>> _outstanding() async {
    final user = _user;
    if (user == null) return [];
    final mine = await MatchAssignmentService.instance.loadSaved();
    final done = await _done(user, mine);
    return [
      for (final a in mine)
        if (!done.contains(assignmentKey(a))) a,
    ];
  }

  /// Which of [assignments] have their form. The app writes them down for the
  /// worker, which does not open the forms.
  Future<Set<String>> _done(
    UserModel user,
    List<MatchAssignment> assignments,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'elysium_notify_done_${user.id}';
    final saved = prefs.getStringList(key) ?? const [];
    if (_closed) return saved.toSet();
    final done = {
      for (final a in assignments)
        if (MatchReminderService.alreadyScouted(a, user.id)) assignmentKey(a),
    };
    if (done.length != saved.length || !done.containsAll(saved)) {
      await prefs.setStringList(key, done.toList());
    }
    return done;
  }

  Future<Map<String, List<TbaMatch>>> _schedules(
    List<MatchAssignment> assignments,
  ) async =>
      {
        for (final event in {for (final a in assignments) a.competitionId})
          event: await ScheduleService.instance.cachedMatchesFor(event),
      };

  // The open event, written down for the worker.

  Future<Map<String, dynamic>?> _savedEvent() async {
    final prefs = await SharedPreferences.getInstance();
    return _eventOf(prefs);
  }

  static Map<String, dynamic>? _eventOf(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_eventKey);
      return raw == null ? null : json.decode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveEvent(SharedPreferences prefs) async {
    final event = CurrentEvent.instance.competition;
    if (event == null || !_watched) return;
    final before = _eventOf(prefs);
    final now = DateTime.now().millisecondsSinceEpoch;
    final next = {
      'id': event.id,
      'start': event.startDate,
      'opened': now,
      'names': {
        for (final t in event.teams)
          if (t.ownName.isNotEmpty) '${t.number}': t.ownName,
      },
    };
    final opened = before?['opened'] as int? ?? 0;
    if (now - opened < const Duration(hours: 1).inMilliseconds &&
        json.encode({...?before, 'opened': now}) == json.encode(next)) {
      return;
    }
    await prefs.setString(_eventKey, json.encode(next));
  }

  String Function(String event, int team) _teamName(SharedPreferences prefs) {
    final saved = _eventOf(prefs);
    return (event, team) {
      if (CurrentEvent.instance.competition?.id == event) {
        return CurrentEvent.instance.teamName(team);
      }
      if (saved?['id'] != event) return '';
      return (saved!['names'] as Map)['$team'] as String? ?? '';
    };
  }

  // Permission (Android 13+).

  /// Asks once: when there are matches to remind of, else not at the first
  /// start, and never on top of a form.
  Future<void> _maybeAsk(
    SharedPreferences prefs, {
    required bool hasMatches,
  }) async {
    if (_closed || !_watched || FormFocus.instance.active) return;
    if (!hasMatches && _starts < 2) return;
    if (prefs.getBool(_askedKey) == true) return;
    if (!NoticeKind.values.any(_settings.notifies)) return;
    await prefs.setBool(_askedKey, true);
    if (await _device!.allowed()) return;
    // The alarms do not wait for an answer that never comes.
    await _device!
        .askPermission()
        .timeout(const Duration(minutes: 1), onTimeout: () => false);
  }

  /// Whether the device lets the app show notifications.
  Future<bool> allowed() async => await _device?.allowed() ?? false;

  /// The user wants them back. Android shows its question only once or twice,
  /// so after that it is the settings of the phone.
  Future<void> turnOn() async {
    final device = _device;
    if (device == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_askedKey) == true) return device.openSettings();
    await prefs.setBool(_askedKey, true);
    await device.askPermission();
  }

  // A notification was tapped.

  /// Opens the match of a reminder. The other notifications only open the
  /// app.
  Future<void> _open(String? payload) async {
    if (payload == null || payload.isEmpty) return;
    final MatchAssignment assignment;
    try {
      final data = json.decode(payload) as Map<String, dynamic>;
      if (data['user'] != _user?.id) return;
      assignment = MatchAssignment.fromMap(
          Map<String, dynamic>.from(data['assignment'] as Map));
    } catch (_) {
      return;
    }
    // An open form stays open, and a sent one is not started again.
    if (FormFocus.instance.active) return;
    if (MatchReminderService.alreadyScouted(assignment, _user!.id)) return;
    await WidgetsBinding.instance.endOfFrame; // the app may just be starting
    if (!await _openEvent(assignment.competitionId)) return;
    if (!await _closePages() || FormFocus.instance.active) return;
    AppNavigation.scout(assignment);
  }

  /// The events may still be loading when the app was closed.
  Future<bool> _openEvent(String id) async {
    final event = CurrentEvent.instance;
    for (var i = 0; i < 40; i++) {
      if (event.competition?.id == id || await event.openById(id)) return true;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return false;
  }

  /// Goes back to the home screen, unless a page wants to ask first.
  Future<bool> _closePages() async {
    for (var i = 0; i < 10; i++) {
      final navigator = _navigator?.currentState;
      if (navigator == null) return false;
      Route<dynamic>? top;
      navigator.popUntil((route) {
        top = route;
        return true;
      });
      if (top == null || top!.isFirst) return true;
      if (top!.popDisposition == RoutePopDisposition.doNotPop) return false;
      navigator.pop();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return false;
  }

  /// Tests: the notification with [payload] was tapped.
  @visibleForTesting
  Future<void> debugTap(String payload, GlobalKey<NavigatorState> navigator) {
    _navigator = navigator;
    return _open(payload);
  }

  /// Tests: does everything that is waiting.
  @visibleForTesting
  Future<void> debugRun({bool watched = true, bool news = false}) async {
    _watched = watched;
    if (news) await _run(_news);
    await _run(_sync);
    _soon?.cancel();
  }
}

/// An alarm that was set.
class _Planned {
  final DateTime at;
  final DateTime start;
  final String text;
  const _Planned({required this.at, required this.start, required this.text});
}

/// What was set and shown, kept on the device.
class _State {
  final String user;
  Map<String, _Planned> planned;

  /// The matches that got their reminder, with the start it was for.
  final Map<String, DateTime> reminded;

  _State({
    required this.user,
    Map<String, _Planned>? planned,
    Map<String, DateTime>? reminded,
  })  : planned = planned ?? {},
        reminded = reminded ?? {};

  factory _State.read(String? raw) {
    if (raw == null) return _State(user: '');
    DateTime time(Object? ms) => DateTime.fromMillisecondsSinceEpoch(ms as int);
    try {
      final data = json.decode(raw) as Map<String, dynamic>;
      return _State(
        user: data['user'] as String,
        planned: {
          for (final e in (data['planned'] as Map<String, dynamic>).entries)
            e.key: _Planned(
              at: time(e.value['at']),
              start: time(e.value['start']),
              text: e.value['text'] as String,
            ),
        },
        reminded: {
          for (final e in (data['reminded'] as Map<String, dynamic>).entries)
            e.key: time(e.value),
        },
      );
    } catch (_) {
      return _State(user: '');
    }
  }

  String write() => json.encode({
        'user': user,
        'planned': {
          for (final e in planned.entries)
            e.key: {
              'at': e.value.at.millisecondsSinceEpoch,
              'start': e.value.start.millisecondsSinceEpoch,
              'text': e.value.text,
            },
        },
        'reminded': {
          for (final e in reminded.entries)
            e.key: e.value.millisecondsSinceEpoch,
        },
      });
}
