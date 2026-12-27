import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/team_model.dart';
import '../widgets/create_competition_page.dart';
import '../widgets/practice_competition_page.dart';
import '../widgets/entry_detail_dialog.dart';
import '../widgets/localized_text.dart';
import 'auth_service.dart';
import 'current_event.dart';
import 'locale_service.dart';
import 'schedule_service.dart';

/// Creating, editing and deleting the competitions a Leader made in the app.
/// Each action updates [CurrentEvent] and tells the user how it went.
class CompetitionActions {
  CompetitionActions._();

  static bool _isOffline(Object error) {
    if (error is TimeoutException) return true;
    final message = error.toString();
    return message.contains('SocketException') ||
        message.contains('ClientException') ||
        message.contains('HandshakeException') ||
        message.contains('Failed host lookup') ||
        message.contains('XMLHttpRequest') ||
        message.contains('Network is unreachable');
  }

  static String _errorText(Object error) => error is PostgrestException
      ? error.message
      : error.toString().replaceFirst(RegExp(r'^(Exception|Bad state): '), '');

  static void _tell(ScaffoldMessengerState messenger, String message) =>
      messenger.showSnackBar(SnackBar(content: Text(message)));

  static Future<String> _password() async {
    final password = await AuthService.instance.currentPassword();
    if (password == null) {
      throw StateError('Your sign-in has expired. Log out and log in again.');
    }
    return password;
  }

  /// "Add practice competition" (V3): a copy of a real event.
  static Future<void> addPractice(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final copy = await Navigator.of(context).push<PracticeCompetition>(
      MaterialPageRoute(builder: (_) => const PracticeCompetitionPage()),
    );
    if (copy == null || !context.mounted) return;
    final user = AuthService.instance.currentUser;
    if (user == null) return;
    final competition = CompetitionInfo(
      id: copy.competition.id,
      name: copy.competition.name,
      teams: copy.competition.teams,
      createdBy: user.id,
    );
    try {
      await CompetitionRepository.createCompetition(
        requesterId: user.id,
        requesterPassword: await _password(),
        competition: competition,
      );
    } catch (error) {
      _tell(
        messenger,
        _isOffline(error)
            ? 'No connection. Try again when you are online.'
            : LocaleService.instance
                .text('Could not add the competition: {error}')
                .replaceAll('{error}', _errorText(error)),
      );
      return;
    }
    String notice;
    try {
      final quals = await ScheduleService.instance
          .savePracticeQuals(competition, copy.quals);
      notice = LocaleService.instance
          .text('Practice competition added with {n} matches')
          .replaceAll('{n}', '${quals.length}');
    } catch (error) {
      notice = LocaleService.instance
          .text('The competition was added, but its matches were not saved '
              '({error}). Generate them from the Event tab.')
          .replaceAll('{error}', _errorText(error));
    }
    CurrentEvent.instance.upsert(competition);
    await CurrentEvent.instance.select(competition);
    _tell(messenger, notice);
  }

  /// Edit the name / teams of a competition this Leader created. A changed
  /// team list gets new quals right away.
  static Future<void> edit(BuildContext context, CompetitionInfo comp) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.of(context).push<EditedCompetition>(
      MaterialPageRoute(builder: (_) => EditCompetitionPage(initial: comp)),
    );
    if (result == null || !context.mounted) return;
    final updated = CompetitionInfo(
      id: comp.id,
      name: result.name,
      teams: result.teams,
      createdBy: comp.createdBy,
    );
    final before = {for (final t in comp.teams) t.number};
    final after = {for (final t in updated.teams) t.number};
    final teamsChanged =
        before.length != after.length || !after.every(before.contains);
    String notice;
    try {
      await CompetitionRepository.updateCompetition(
        requesterId: AuthService.instance.currentUser!.id,
        requesterPassword: await _password(),
        competition: updated,
      );
      notice = 'Competition updated';
      if (teamsChanged) {
        try {
          final quals = await ScheduleService.instance.generateQuals(updated);
          notice = 'Competition updated. The teams changed, so '
              '${quals.length} new qualification matches were generated';
        } catch (error) {
          notice = 'Competition updated, but new quals could not be '
              'generated (${_errorText(error)}). Generate them from the '
              'Event tab.';
        }
      }
    } catch (error) {
      _tell(
          messenger, 'Could not update the competition: ${_errorText(error)}');
      return;
    }
    CurrentEvent.instance.upsert(updated);
    _tell(messenger, notice);
  }

  static Future<void> delete(BuildContext context, CompetitionInfo comp) async {
    final messenger = ScaffoldMessenger.of(context);
    final sure = await confirmDialog(
      context,
      title: 'Delete ${comp.name}?',
      message: 'This deletes the competition, its qualification matches and '
          'every match assignment for it. Submitted forms are kept on the '
          'server: creating a competition with the same ID shows them again.',
      confirmLabel: 'Delete',
    );
    if (!sure || !context.mounted) return;
    try {
      await CompetitionRepository.deleteCompetition(
        requesterId: AuthService.instance.currentUser!.id,
        requesterPassword: await _password(),
        id: comp.id,
      );
    } catch (error) {
      _tell(
          messenger, 'Could not delete the competition: ${_errorText(error)}');
      return;
    }
    CurrentEvent.instance.remove(comp.id);
    _tell(messenger, 'Competition deleted');
  }
}
