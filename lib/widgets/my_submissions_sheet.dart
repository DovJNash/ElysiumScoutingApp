import 'package:flutter/material.dart' hide Text;

import '../models/match_title.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import '../services/auth_service.dart';
import '../services/current_event.dart';
import '../services/data_repository.dart';
import '../services/locale_service.dart';
import '../services/sync_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'filled_by.dart';
import 'form_viewer.dart';

/// Bottom sheet with the signed-in account's own forms.
/// superMode = false -> match scouting forms, true -> Super Scouting reports,
/// all = both (Strategy and Leader accounts fill in both).
void showMySubmissionsSheet(
  BuildContext context, {
  required bool superMode,
  bool all = false,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (_, controller) => MySubmissionsList(
        superMode: superMode,
        all: all,
        controller: controller,
      ),
    ),
  );
}

/// The account's own forms, newest first, with open and delete.
class MySubmissionsList extends StatelessWidget {
  final bool superMode;
  final bool all;
  final ScrollController? controller;

  const MySubmissionsList({
    super.key,
    this.superMode = false,
    this.all = false,
    this.controller,
  });

  static String when(String iso) {
    final time = DateTime.tryParse(iso)?.toLocal();
    if (time == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(time.day)}/${two(time.month)} '
        '${two(time.hour)}:${two(time.minute)}';
  }

  static String eventName(String id) {
    for (final c in CurrentEvent.instance.competitions) {
      if (c.id == id) return c.name;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser!;
    return ListenableBuilder(
      listenable: DataRepository.instance,
      builder: (context, _) {
        final repo = DataRepository.instance;
        final items = <_Item>[
          if (all || !superMode)
            for (final e in repo.scouting)
              if (e.scouterId == user.id) _Item.scouting(e),
          if (all || superMode)
            for (final e in repo.superScouting)
              if (e.scouterId == user.id) _Item.superScouting(e),
        ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

        if (items.isEmpty) {
          return ListView(
            controller: controller,
            children: const [
              SizedBox(height: 40),
              EmptyState(
                icon: Icons.inbox_rounded,
                title: 'Nothing submitted yet',
                message: 'Forms you submit appear here. You can open them '
                    'or delete your own.',
              ),
            ],
          );
        }
        final waiting = items.where((i) => !i.synced).length;
        return ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(
              '${items.length} ${LocaleService.instance.text(items.length == 1 ? 'form' : 'forms')}',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              waiting == 0
                  ? LocaleService.instance.text('Everything is uploaded.')
                  : '$waiting ${LocaleService.instance.text('waiting to upload (they upload automatically).')}',
              style: TextStyle(
                color: waiting == 0 ? Elysium.success : Elysium.warning,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            for (final item in items) _tile(context, item, user),
          ],
        );
      },
    );
  }

  Widget _tile(BuildContext context, _Item item, user) {
    final theme = Theme.of(context);
    return ElysiumCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => openSubmittedForm(
          context,
          match: item.scouting,
          superEntry: item.superScouting,
        ),
        leading: Icon(
          item.isSuper
              ? Icons.assignment_ind_outlined
              : Icons.sports_score_rounded,
          color: item.isSuper ? Elysium.accent : theme.colorScheme.primary,
        ),
        title: Text(
          item.title,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledByLine(item.scouterName),
            Text(
              [
                eventName(item.competition),
                when(item.createdAt),
                if (!item.synced)
                  LocaleService.instance.text('Waiting to upload'),
              ].where((s) => s.isNotEmpty).join(' · '),
            ),
          ],
        ),
        trailing: IconButton(
          tooltip: LocaleService.instance.text('Delete this form'),
          icon: const Icon(Icons.delete_outline_rounded, color: Elysium.danger),
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              title: 'Delete this form?',
              message: 'This also removes it from the server.',
            );
            if (ok) await item.delete(user);
          },
        ),
      ),
    );
  }
}

class _Item {
  final ScoutingEntry? scouting;
  final SuperScoutingEntry? superScouting;

  _Item.scouting(ScoutingEntry e)
      : scouting = e,
        superScouting = null;
  _Item.superScouting(SuperScoutingEntry e)
      : scouting = null,
        superScouting = e;

  bool get isSuper => superScouting != null;
  String get createdAt => scouting?.createdAt ?? superScouting!.createdAt;
  String get scouterName => scouting?.scouterName ?? superScouting!.scouterName;
  bool get synced => scouting?.isSynced ?? superScouting!.isSynced;
  String get competition => scouting?.competition ?? superScouting!.competition;

  String get title {
    final s = scouting;
    if (s != null) {
      final match = fullMatchTitle(s.matchLevel, s.matchSet, s.matchNum);
      return '${LocaleService.instance.text(match)} · '
          '${LocaleService.instance.text('Team')} ${s.teamNum}';
    }
    return '${LocaleService.instance.text('Super Scouting')} · '
        '${LocaleService.instance.text('Team')} ${superScouting!.teamNum}';
  }

  Map<String, String> rows() =>
      scouting?.detailRows() ?? superScouting!.detailRows();

  Future<void> delete(user) => scouting != null
      ? SyncService.instance
          .deleteScoutingRecord(entry: scouting!, requester: user)
      : SyncService.instance
          .deleteSuperScoutingRecord(entry: superScouting!, requester: user);
}
