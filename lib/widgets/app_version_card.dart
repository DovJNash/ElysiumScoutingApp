import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/locale_service.dart';
import '../services/update_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Profile: the installed version, whether it is the newest, a refresh
/// button, and Update when a newer version exists.
class AppVersionCard extends StatefulWidget {
  const AppVersionCard({super.key});

  @override
  State<AppVersionCard> createState() => _AppVersionCardState();
}

class _AppVersionCardState extends State<AppVersionCard> {
  @override
  void initState() {
    super.initState();
    if (UpdateService.instance.state == UpdateState.unknown) {
      UpdateService.instance.check();
    }
  }

  Future<void> _install() async {
    final error = await UpdateService.instance.install();
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    return ListenableBuilder(
      listenable: UpdateService.instance,
      builder: (context, _) {
        final u = UpdateService.instance;
        final latest = u.latest?.version ?? '';
        final (IconData icon, Color color, String status) = switch (u.state) {
          UpdateState.upToDate => (
              Icons.check_circle_rounded,
              Elysium.success,
              t('Up to date'),
            ),
          UpdateState.available => (
              Icons.system_update_rounded,
              Elysium.warning,
              '${t('A new version is available')}: \u2066$latest\u2069',
            ),
          UpdateState.installing => (
              Icons.downloading_rounded,
              Elysium.primary,
              u.progress == null
                  ? t('Updating...')
                  : '${t('Downloading')} ${(u.progress! * 100).round()}%',
            ),
          UpdateState.failed => (
              Icons.cloud_off_rounded,
              Elysium.mutedOf(context),
              t('Could not check for updates.'),
            ),
          _ => (
              Icons.sync_rounded,
              Elysium.mutedOf(context),
              t('Checking for updates...'),
            ),
        };
        return ElysiumCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, color: color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        material.Text(
                          '${t('Version')} \u2066${UpdateService.currentVersion}\u2069',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        material.Text(status, style: TextStyle(color: color)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: t('Check again'),
                    onPressed: u.state == UpdateState.checking ||
                            u.state == UpdateState.installing
                        ? null
                        : () => u.check(),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              if (u.state == UpdateState.installing)
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: LinearProgressIndicator(value: u.progress),
                ),
              if (u.state == UpdateState.available && u.canInstall)
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: FilledButton.icon(
                    onPressed: _install,
                    icon: const Icon(Icons.system_update_alt_rounded),
                    label: const Text('Update now'),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
