import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/competition_actions.dart';
import '../services/current_event.dart';
import '../services/locale_service.dart';
import '../services/team_rpc.dart';
import '../theme/elysium_theme.dart';
import 'auto_direction_text_field.dart' show textDirectionOf;
import 'localized_text.dart';
import 'shrink_text.dart';

/// The name of the app in the top bar. FTC: the Elysium and BTJ logos.
class AppName extends StatelessWidget {
  const AppName({super.key});

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: isFtcAccount
            ? const FtcLogo(size: 26, onDark: true)
            : const m.Text(
                'Elysium 1937',
                style: TextStyle(
                    fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w700),
              ),
      );
}

/// The name of the app and under it the event everything is about, in the
/// blue bar (V2.3: one header instead of two). Tap to change the event.
class EventTitle extends StatelessWidget {
  /// The height of the blue bar with it.
  static const height = 66.0;

  const EventTitle({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: CurrentEvent.instance,
        builder: (context, _) {
          final events = CurrentEvent.instance;
          return InkWell(
            onTap: () => showEventPicker(context),
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppName(),
                  ShrinkText(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            events.competition?.name ?? 'Choose your event',
                            // An English name is cut at its end in Hebrew too.
                            textDirection:
                                textDirectionOf(events.competition?.name ?? ''),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              height: 21 / 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (events.loading)
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6),
                            child: SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            ),
                          )
                        else
                          const Icon(Icons.arrow_drop_down_rounded,
                              size: 21, color: Colors.white),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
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
                action: FilledButton(
                  onPressed: () => showEventPicker(context),
                  child: const Text('Choose event'),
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
    final ftc = user?.isFtc ?? false;
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: CurrentEvent.instance,
      builder: (context, _) {
        final events = CurrentEvent.instance;
        final current = events.competition;
        // The copies a Leader made are for practice (V3.2).
        final (copies, official) = (
          <CompetitionInfo>[],
          <CompetitionInfo>[],
        );
        for (final competition in events.competitions) {
          (CompetitionRepository.isCustom(competition.id) ? copies : official)
              .add(competition);
        }
        return ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Choose your event',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                ),
                // FTC events come from FTCScout only.
                if (isLeader && !ftc)
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      CompetitionActions.create(outerContext);
                    },
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Create competition'),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (CompetitionRepository.seasons.length > 1) ...[
              SegmentedButton<int>(
                segments: [
                  for (final year in CompetitionRepository.seasons)
                    ButtonSegment(
                      value: year,
                      // FTC seasons span two years: 2027 is "2026/27".
                      label: Text(ftc ? '${year - 1}/${year % 100}' : '$year'),
                    ),
                ],
                selected: {events.year},
                showSelectedIcon: false,
                onSelectionChanged: (selection) =>
                    CurrentEvent.instance.setYear(selection.first),
              ),
              const SizedBox(height: 12),
            ],
            if (events.loading && !events.listed)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (events.competitions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No competitions in this season yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Elysium.mutedOf(context)),
                ),
              )
            else
              for (final (title, part) in [
                ('Competitions', official),
                ('Practice', copies),
              ]) ...[
                if (part.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 8),
                    child: Text(
                      title,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ),
                for (final competition in part)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ElysiumCard(
                      borderColor: competition.id == current?.id
                          ? theme.colorScheme.primary
                          : null,
                      child: ListTile(
                        contentPadding:
                            const EdgeInsetsDirectional.only(start: 16, end: 6),
                        leading: competition.id == current?.id
                            ? Icon(
                                Icons.check_rounded,
                                color: theme.colorScheme.primary,
                              )
                            : const SizedBox(width: 24),
                        minLeadingWidth: 24,
                        title: Text(
                          competition.name,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        subtitle: Text(
                          competition.teams.isEmpty
                              ? LocaleService.instance
                                  .text('Teams not published yet')
                              : '${competition.teams.length} '
                                  '${LocaleService.instance.text('teams')}',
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
              Icon(icon, size: 32, color: Elysium.mutedOf(context)),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 4),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Elysium.mutedOf(context),
                    height: 1.4,
                  ),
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
