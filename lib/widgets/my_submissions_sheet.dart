import 'package:flutter/material.dart' hide Text;
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/sync_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'localized_text.dart';

/// Bottom sheet listing ONLY the current user's own forms, with delete.
/// superMode = false -> match scouting forms, true -> Super Scouting reports,
/// all = both (Strategy and Leader accounts fill in both). Newest first.
void showMySubmissionsSheet(
  BuildContext context, {
  required bool superMode,
  bool all = false,
}) {
  final user = AuthService.instance.currentUser!;
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (_, controller) => ListenableBuilder(
        listenable: DataRepository.instance,
        builder: (context, _) {
          final repo = DataRepository.instance;
          final scouting = all || !superMode
              ? (repo.scouting.where((e) => e.scouterId == user.id).toList()
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
              : <ScoutingEntry>[];
          final supers = all || superMode
              ? (repo.superScouting
                  .where((e) => e.scouterId == user.id)
                  .toList()
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
              : <SuperScoutingEntry>[];
          final count = scouting.length + supers.length;

          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Theme.of(context).dividerColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SectionTitle(
                  superMode && !all
                      ? 'My Super Scouting Reports'
                      : 'My Submitted Forms',
                  subtitle: 'You can only delete forms submitted by your own account.',
                ),
                Divider(height: 24, color: Theme.of(context).dividerColor),
                Expanded(
                  child: count == 0
                      ? const Center(
                          child: Text('Nothing submitted yet.',
                              style: TextStyle(color: Elysium.muted)))
                      : ListView(
                          controller: controller,
                          children: [
                            ...scouting.map((e) => _tile(
                                  context,
                                  title:
                                      '${e.competition} • Match ${e.matchNum} • Team ${e.teamNum}',
                                  subtitle: e.isV4
                                      ? 'Auto ${e.autoShoot} | '
                                          'Teleop ${e.teleopShoot} | '
                                          '${e.climbed ? 'Climb ${e.climbLevel}' : 'No climb'}'
                                      : 'Auto ${e.fuelValue(e.autoShoot)} | '
                                          'Teleop ${e.fuelValue(e.teleopShoot)} | '
                                          'Driver ${e.driverSkill}/10',
                                  synced: e.isSynced,
                                  onOpen: () => showEntryDetails(context,
                                      title: 'Match ${e.matchNum} • Team ${e.teamNum}',
                                      rows: e.detailRows()),
                                  onDelete: () => SyncService.instance
                                      .deleteScoutingRecord(entry: e, requester: user),
                                )),
                            ...supers.map((e) => _tile(
                                  context,
                                  title: '${e.competition} • Team ${e.teamNum}',
                                  subtitle:
                                      'BPS: ${e.bps.isEmpty ? '-' : e.bps} | Miss: ${e.missPercent.isEmpty ? '-' : e.missPercent}',
                                  synced: e.isSynced,
                                  onOpen: () => showEntryDetails(context,
                                      title: 'Super Scouting • Team ${e.teamNum}',
                                      rows: e.detailRows()),
                                  onDelete: () => SyncService.instance
                                      .deleteSuperScoutingRecord(
                                          entry: e, requester: user),
                                )),
                          ],
                        ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

Widget _tile(
  BuildContext context, {
  required String title,
  required String subtitle,
  required bool synced,
  required VoidCallback onOpen,
  required Future<void> Function() onDelete,
}) {
  return ElysiumCard(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      onTap: onOpen,
      title: Text(title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
      subtitle: Row(
        children: [
          Flexible(child: Text(subtitle, overflow: TextOverflow.ellipsis)),
          if (!synced) ...[
            const SizedBox(width: 6),
            const Icon(Icons.cloud_off_rounded, size: 14, color: Elysium.warning),
          ],
        ],
      ),
      trailing: IconButton(
        icon: const Icon(Icons.delete_outline_rounded, color: Elysium.danger),
        onPressed: () async {
          final ok = await confirmDialog(context,
              title: 'Delete this form?',
              message: 'This also removes it from the server.');
          if (ok) await onDelete();
        },
      ),
    ),
  );
}
