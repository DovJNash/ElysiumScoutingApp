import 'package:flutter/material.dart' hide Text;

import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/competition_actions.dart';
import '../services/current_event.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// The bar under the top bar: the event everything is about. Tap to change.
class EventBar extends StatelessWidget {
  const EventBar({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: CurrentEvent.instance,
      builder: (context, _) {
        final events = CurrentEvent.instance;
        final competition = events.competition;
        return Material(
          color: theme.colorScheme.surface,
          child: InkWell(
            onTap: () => showEventPicker(context),
            child: Container(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: theme.dividerColor)),
              ),
              padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 10, 8),
              child: Row(
                children: [
                  Icon(
                    Icons.emoji_events_rounded,
                    color: theme.colorScheme.primary,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          competition?.name ?? 'Choose your event',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: competition == null
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          competition == null
                              ? LocaleService.instance.text(
                                  'Tap to choose the competition',
                                )
                              : '${LocaleService.instance.text('Season')} '
                                  '${events.year} · ${competition.teams.length} '
                                  '${LocaleService.instance.text('teams')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Elysium.muted,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (events.loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  const Icon(Icons.unfold_more_rounded, color: Elysium.muted),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Shown by a tab that needs an event while none is chosen.
class ChooseEventPrompt extends StatelessWidget {
  final String message;
  const ChooseEventPrompt({
    super.key,
    this.message = 'Choose the competition you are working on.',
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CurrentEvent.instance,
        builder: (context, _) => CurrentEvent.instance.loaded
            ? EmptyState(
                icon: Icons.emoji_events_outlined,
                title: 'Choose your event',
                message: message,
                action: FilledButton.icon(
                  onPressed: () => showEventPicker(context),
                  icon: const Icon(Icons.search_rounded),
                  label: const Text('Choose event'),
                ),
              )
            : const Center(child: CircularProgressIndicator()),
      );
}

/// Builds [builder] with the current event, or asks to choose one.
class WithCurrentEvent extends StatelessWidget {
  final Widget Function(BuildContext context, CompetitionInfo competition)
      builder;
  final String prompt;
  const WithCurrentEvent({
    super.key,
    required this.builder,
    this.prompt = 'Choose the competition you are working on.',
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CurrentEvent.instance,
        builder: (context, _) {
          final competition = CurrentEvent.instance.competition;
          if (competition == null) return ChooseEventPrompt(message: prompt);
          return builder(context, competition);
        },
      );
}

Future<void> showEventPicker(BuildContext context) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (_, controller) => _EventPicker(
          controller: controller,
          // Actions that open pages run on the screen, not on the sheet.
          outerContext: context,
        ),
      ),
    );

class _EventPicker extends StatelessWidget {
  final ScrollController controller;
  final BuildContext outerContext;
  const _EventPicker({required this.controller, required this.outerContext});

  @override
  Widget build(BuildContext context) {
    final user = AuthService.instance.currentUser;
    final isLeader = user?.role == UserRole.leader;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: CurrentEvent.instance,
      builder: (context, _) {
        final events = CurrentEvent.instance;
        final current = events.competition;
        return ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            const Text(
              'Choose your event',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            const Text(
              'Every tab uses this competition. You can change it any time.',
              style: TextStyle(color: Elysium.muted),
            ),
            const SizedBox(height: 14),
            SegmentedButton<int>(
              segments: [
                for (final year in CompetitionRepository.seasons)
                  ButtonSegment(value: year, label: Text('$year')),
              ],
              selected: {events.year},
              showSelectedIcon: false,
              onSelectionChanged: (selection) =>
                  CurrentEvent.instance.setYear(selection.first),
            ),
            const SizedBox(height: 12),
            if (events.loading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (events.competitions.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No competitions in this season yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Elysium.muted),
                ),
              )
            else
              for (final competition in events.competitions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ElysiumCard(
                    borderColor: competition.id == current?.id
                        ? theme.colorScheme.primary
                        : null,
                    child: ListTile(
                      contentPadding:
                          const EdgeInsetsDirectional.only(start: 16, end: 6),
                      leading: Icon(
                        competition.id == current?.id
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        color: competition.id == current?.id
                            ? theme.colorScheme.primary
                            : Elysium.muted,
                      ),
                      title: Text(
                        competition.name,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${competition.teams.length} '
                        '${LocaleService.instance.text('teams')}'
                        '${CompetitionRepository.isCustom(competition.id) ? ' · ${LocaleService.instance.text('Made in the app')}' : ''}',
                      ),
                      trailing: isLeader &&
                              user != null &&
                              competition.createdBy == user.id
                          ? PopupMenuButton<String>(
                              tooltip: LocaleService.instance
                                  .text('Edit or delete this competition'),
                              onSelected: (action) {
                                Navigator.of(context).pop();
                                if (action == 'edit') {
                                  CompetitionActions.edit(
                                    outerContext,
                                    competition,
                                  );
                                } else {
                                  CompetitionActions.delete(
                                    outerContext,
                                    competition,
                                  );
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: ListTile(
                                    leading: Icon(Icons.edit_rounded),
                                    title: Text('Edit competition'),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: ListTile(
                                    leading: Icon(
                                      Icons.delete_outline_rounded,
                                      color: Elysium.danger,
                                    ),
                                    title: Text('Delete competition'),
                                  ),
                                ),
                              ],
                            )
                          : null,
                      onTap: () {
                        CurrentEvent.instance.select(competition);
                        Navigator.of(context).pop();
                      },
                    ),
                  ),
                ),
            if (isLeader) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  CompetitionActions.create(outerContext);
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Create competition'),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// A friendly empty screen: icon, title, explanation and an optional button.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.fade(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 36, color: theme.colorScheme.primary),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 6),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Elysium.muted, height: 1.4),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: 20),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
