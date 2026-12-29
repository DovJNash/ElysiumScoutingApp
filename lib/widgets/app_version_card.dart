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

  Future<void> _update() async {
    final u = UpdateService.instance;
    final error = u.state == UpdateState.ready
        ? await u.install()
        : await u.download();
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
          UpdateState.downloading => (
              Icons.downloading_rounded,
              Elysium.primary,
              u.progress == null
                  ? t('Downloading')
                  : '${t('Downloading')} ${(u.progress! * 100).round()}%',
            ),
          UpdateState.ready => (
              Icons.download_done_rounded,
              Elysium.warning,
              t('Version {version} is downloaded')
                  .replaceFirst('{version}', '\u2066$latest\u2069'),
            ),
          UpdateState.installing => (
              Icons.downloading_rounded,
              Elysium.primary,
              t('Updating...'),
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
                            u.state == UpdateState.downloading ||
                            u.state == UpdateState.installing
                        ? null
                        : () => u.check(),
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              if (u.state == UpdateState.downloading)
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: LinearProgressIndicator(value: u.progress),
                ),
              if (u.notInstalled != null && u.state != UpdateState.installing)
                _note(
                  t('Version {version} was not installed, so this is still the older one.')
                      .replaceFirst(
                          '{version}', '\u2066${u.notInstalled}\u2069'),
                ),
              if (u.oldAppInstalled)
                _note(
                  t('The old app from before version 3.1 is still on this phone, with its own icon. Open it, check that all its forms were sent, and then remove it.'),
                ),
              if ((u.state == UpdateState.available ||
                      u.state == UpdateState.ready) &&
                  u.canInstall)
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 8),
                  child: FilledButton.icon(
                    onPressed: _update,
                    icon: const Icon(Icons.system_update_alt_rounded),
                    label: Text(
                      u.state == UpdateState.ready
                          ? 'Install now'
                          : 'Update now',
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _note(String text) => Padding(
        padding: const EdgeInsetsDirectional.only(top: 8, end: 8),
        child: material.Text(text),
      );
}
