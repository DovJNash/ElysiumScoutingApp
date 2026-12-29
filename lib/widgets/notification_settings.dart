import 'package:flutter/material.dart' hide Text;

import '../services/app_settings_service.dart';
import '../services/notification_device.dart';
import '../services/notification_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Profile: which notifications to get (V3.1.2). Nothing on the website,
/// which has none.
class NotificationSettings extends StatefulWidget {
  const NotificationSettings({super.key, this.service});

  /// Tests: another service than the one of the app.
  final NotificationService? service;

  @override
  State<NotificationSettings> createState() => _NotificationSettingsState();
}

class _NotificationSettingsState extends State<NotificationSettings> {
  NotificationService get _service =>
      widget.service ?? NotificationService.instance;

  /// Whether the phone lets the app show them.
  bool _allowed = true;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back from the settings of the phone.
    _lifecycle = AppLifecycleListener(onResume: _look);
    _look();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    if (!_service.available.value) return;
    final allowed = await _service.allowed();
    if (mounted) setState(() => _allowed = allowed);
  }

  Future<void> _turnOn() async {
    await _service.turnOn();
    await _look();
  }

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsService.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([settings, _service.available]),
      builder: (context, _) {
        if (!_service.available.value) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 18),
            const SectionTitle('Notifications'),
            if (!_allowed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Notifications are off for this app on this phone.',
                ),
                trailing: TextButton(
                  onPressed: _turnOn,
                  child: const Text('Turn on'),
                ),
              ),
            for (final kind in NoticeKind.values) ...[
              if (kind != NoticeKind.values.first || !_allowed)
                const Divider(height: 1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(kind.label),
                value: _allowed && settings.notifies(kind),
                onChanged:
                    _allowed ? (on) => settings.setNotifies(kind, on) : null,
              ),
            ],
          ],
        );
      },
    );
  }
}
