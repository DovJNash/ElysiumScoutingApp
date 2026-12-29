import 'notification_device_none.dart'
    if (dart.library.io) 'notification_device_io.dart' as platform;

/// The three kinds of notifications. Android shows them as separate channels,
/// so they can also be turned off in the settings of the phone.
enum NoticeKind {
  matches('matches', 'Upcoming matches'),
  assignments('assignments', 'New assignments'),
  updates('updates', 'New versions');

  final String channel;
  final String label;
  const NoticeKind(this.channel, this.label);
}

/// What the notifications need from the device (V3.1.2): Android, or Windows.
abstract class NotificationDevice {
  /// Null where the app has no notifications (the website).
  static NotificationDevice? create() => platform.createNotificationDevice();

  /// Whether the device looks for news by itself while the app is closed.
  bool get checksWhileClosed;

  /// [onTap] gets the payload of a notification that was tapped.
  Future<void> initialize({void Function(String? payload)? onTap});

  /// The payload of the notification that opened the app, or null.
  Future<String?> openedBy();

  Future<void> show(
    int id,
    NoticeKind kind, {
    required String title,
    String? body,
    String? payload,
  });

  /// Shows it at [at], also when the app is closed or the phone restarted.
  Future<void> schedule(
    int id,
    NoticeKind kind, {
    required DateTime at,
    required String title,
    String? body,
    String? payload,
  });

  Future<void> cancel(int id);

  /// The ids of the scheduled ones that did not come yet.
  Future<Set<int>> scheduled();

  /// Whether the device lets this app show notifications.
  Future<bool> allowed();

  /// Asks for it (Android 13+). False when the answer is no.
  Future<bool> askPermission();

  /// The notification settings of this app on the device.
  Future<void> openSettings();

  /// Runs [worker] about every 15 minutes while there is internet, also when
  /// the app is closed.
  Future<void> startChecking(Function worker);
  Future<void> stopChecking();

  /// While the app is open (also in the background) the worker leaves the
  /// check to it: two copies of the app must not work on the same files.
  void answerWorker(Future<void> Function() check);
}

/// The worker of [NotificationDevice.startChecking], in an isolate of its own.
void runNotificationWorker(Future<void> Function() check) =>
    platform.runNotificationWorker(check);
