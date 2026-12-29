import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:workmanager/workmanager.dart';

import 'locale_service.dart';
import 'notification_device.dart';

NotificationDevice? createNotificationDevice() =>
    Platform.isAndroid || Platform.isWindows ? _Device() : null;

const _task = 'elysium-check';
const _portName = 'elysium-notifications';

class _Device implements NotificationDevice {
  final _plugin = FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  bool get checksWhileClosed => Platform.isAndroid;

  @override
  Future<void> initialize({void Function(String? payload)? onTap}) =>
      _plugin.initialize(
        settings: InitializationSettings(
          android: const AndroidInitializationSettings('ic_notification'),
          windows: WindowsInitializationSettings(
            appName: 'Elysium 1937 Scouting App',
            appUserModelId: 'Elysium1937.ScoutingApp',
            guid: '6f0e3c1a-5b7d-4e52-9a4f-1937c0de5c07',
            // Needed to take back a notification that is already shown.
            groupName: 'elysium',
            iconPath: '${File(Platform.resolvedExecutable).parent.path}'
                r'\data\flutter_assets\assets\images\elysium_icon.png',
          ),
        ),
        onDidReceiveNotificationResponse:
            onTap == null ? null : (response) => onTap(response.payload),
      );

  @override
  Future<String?> openedBy() async {
    final details = await _plugin.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp == true
        ? details!.notificationResponse?.payload
        : null;
  }

  NotificationDetails _details(NoticeKind kind) {
    final match = kind == NoticeKind.matches;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        kind.channel,
        LocaleService.instance.text(kind.label),
        importance: match ? Importance.high : Importance.defaultImportance,
        priority: match ? Priority.high : Priority.defaultPriority,
        category: match ? AndroidNotificationCategory.reminder : null,
        // "In 10 minutes" is wrong once the match was played.
        timeoutAfter: match ? 20 * 60 * 1000 : null,
      ),
      windows: const WindowsNotificationDetails(),
    );
  }

  @override
  Future<void> show(
    int id,
    NoticeKind kind, {
    required String title,
    String? body,
    String? payload,
  }) =>
      _plugin.show(
        id: id,
        title: title,
        body: body,
        payload: payload,
        notificationDetails: _details(kind),
      );

  @override
  Future<void> schedule(
    int id,
    NoticeKind kind, {
    required DateTime at,
    required String title,
    String? body,
    String? payload,
  }) async {
    // Android 12 lets the user take the exact alarms away; then the reminder
    // may come a few minutes late.
    final exact = await _android?.canScheduleExactNotifications() ?? true;
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      payload: payload,
      // One fixed moment, so UTC is enough and no time zones are loaded.
      scheduledDate: tz.TZDateTime.from(at, tz.UTC),
      notificationDetails: _details(kind),
      androidScheduleMode: exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<Set<int>> scheduled() async => {
        for (final n in await _plugin.pendingNotificationRequests()) n.id,
      };

  @override
  Future<bool> allowed() async =>
      await _android?.areNotificationsEnabled() ?? true;

  @override
  Future<bool> askPermission() async =>
      await _android?.requestNotificationsPermission() ?? true;

  @override
  Future<void> openSettings() async {
    if (Platform.isAndroid) await _plugin.openAppNotificationSettings();
  }

  @override
  Future<void> startChecking(Function worker) async {
    if (!Platform.isAndroid) return;
    await Workmanager().initialize(worker);
    await Workmanager().registerPeriodicTask(
      _task,
      _task,
      frequency: const Duration(minutes: 15),
      initialDelay: const Duration(minutes: 15),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }

  @override
  Future<void> stopChecking() async {
    if (!Platform.isAndroid) return;
    await Workmanager().cancelByUniqueName(_task);
  }

  @override
  void answerWorker(Future<void> Function() check) {
    if (!Platform.isAndroid) return;
    final port = ReceivePort();
    port.listen((message) async {
      if (message is! SendPort) return;
      message.send('here');
      try {
        await check();
      } catch (_) {
        // Tried again in 15 minutes.
      }
      message.send('done');
    });
    IsolateNameServer.removePortNameMapping(_portName);
    IsolateNameServer.registerPortWithName(port.sendPort, _portName);
  }
}

/// Asks the open app to do the check. False when no app is open.
Future<bool> _askOpenApp() async {
  final app = IsolateNameServer.lookupPortByName(_portName);
  if (app == null) return false;
  final port = ReceivePort();
  final answers = StreamIterator<Object?>(port);
  try {
    app.send(port.sendPort);
    if (!await answers.moveNext().timeout(const Duration(seconds: 5))) {
      return false;
    }
  } on TimeoutException {
    // The app was closed and only its name is still there.
    IsolateNameServer.removePortNameMapping(_portName);
    port.close();
    return false;
  }
  try {
    await answers.moveNext().timeout(const Duration(minutes: 2));
  } on TimeoutException {
    // It is working on it.
  }
  port.close();
  return true;
}

void runNotificationWorker(Future<void> Function() check) {
  Workmanager().executeTask((task, input) async {
    DartPluginRegistrant.ensureInitialized();
    try {
      if (!await _askOpenApp()) {
        await check().timeout(const Duration(minutes: 2));
      }
    } catch (_) {
      // Tried again in 15 minutes.
    }
    return true;
  });
}
