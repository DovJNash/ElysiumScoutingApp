import 'package:flutter/material.dart' hide Text;
import '../services/sync_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Small status pill for the blue app bar:
/// Live / Syncing / Offline / Sync problem. Tap = sync now (and, when there is
/// a problem, shows the reason).
class SyncStatusBadge extends StatelessWidget {
  const SyncStatusBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SyncService.instance,
      builder: (context, _) {
        final sync = SyncService.instance;
        final pending = sync.pendingCount;
        final problem =
            sync.isOnline && !sync.isSyncing && sync.lastError != null;

        Color color;
        IconData icon;
        String label;
        var healthy = false;

        if (!sync.isOnline) {
          color = Elysium.warning;
          icon = Icons.cloud_off_rounded;
          label = pending > 0 ? 'Offline ($pending)' : 'Offline';
        } else if (problem) {
          color = Elysium.danger;
          icon = Icons.error_outline_rounded;
          label = pending > 0 ? 'Problem ($pending)' : 'Problem';
        } else if (sync.isSyncing || pending > 0) {
          color = Elysium.info;
          icon = Icons.sync_rounded;
          label = 'Syncing ($pending)';
        } else {
          color = Elysium.success;
          icon = Icons.cloud_done_rounded;
          label = 'Live';
          healthy = true;
        }

        // All good: show nothing. The badge only appears when forms are
        // waiting or something is wrong.
        if (healthy) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: InkWell(
            onTap: () {
              if (problem) {
                _showProblem(context, sync);
              } else if (sync.isOnline) {
                sync.syncAll();
              }
            },
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (healthy)
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    )
                  else
                    Icon(icon, size: 16, color: Colors.white),
                  const SizedBox(width: 6),
                  Text(label,
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              healthy ? FontWeight.w400 : FontWeight.w600,
                          color: Colors.white)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showProblem(BuildContext context, SyncService sync) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: Theme.of(ctx).dividerColor),
        ),
        title: const Text('Sync problem',
            style: TextStyle(fontWeight: FontWeight.w700)),
        content: Text(
          '${sync.lastError}\n\nYour forms are safe on this device and will '
          'upload automatically once this is fixed.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              sync.syncAll();
            },
            child: const Text('Retry now'),
          ),
        ],
      ),
    );
  }
}
