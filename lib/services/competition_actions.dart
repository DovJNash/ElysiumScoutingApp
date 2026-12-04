import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/team_model.dart';
import '../widgets/create_competition_page.dart';
import '../widgets/entry_detail_dialog.dart';
import '../widgets/localized_text.dart';
import 'auth_service.dart';
import 'current_event.dart';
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

  static Future<void> create(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.of(context).push<NewCompetition>(
      MaterialPageRoute(
        builder: (_) => CreateCompetitionPage(
          existingIds:
              CurrentEvent.instance.competitions.map((c) => c.id).toSet(),
        ),
      ),
    );
    if (result == null || !context.mounted) return;
    final competition = CompetitionInfo(
      id: result.id,
      name: result.name,
      teams: result.teams,
      createdBy: AuthService.instance.currentUser?.id ?? '',
    );

    String? notice;
    try {
      await CompetitionRepository.createCompetition(
        requesterId: AuthService.instance.currentUser!.id,
        requesterPassword: await _password(),
        competition: competition,
      );
    } on StateError catch (error) {
      _tell(messenger, error.message);
      return;
    } on PostgrestException catch (error) {
      // The database refused it (e.g. the ID is taken): do not create it.
      _tell(messenger, 'Could not create the competition: ${error.message}');
      return;
    } catch (error) {
      if (!_isOffline(error)) {
        _tell(messenger,
            'Could not create the competition: ${_errorText(error)}');
        return;
      }
      CompetitionRepository.addCompetition(competition);
      notice = 'No connection: the competition exists only on this device '
          'until it is created again while online.';
    }
    if (notice == null) {
      // Quals: every team gets its random qualification matches right away.
      try {
        final quals = await ScheduleService.instance.generateQuals(competition);
        notice = 'Competition created with ${quals.length} '
            'qualification matches';
      } catch (error) {
        notice = 'Competition created, but the quals could not be generated '
            '(${_errorText(error)}). Generate them from the Schedule tab.';
      }
    }
    CurrentEvent.instance.upsert(competition);
    await CurrentEvent.instance.select(competition);
    _tell(messenger, notice);
  }

  /// Edit the name / teams of a competition this Leader created. A changed
  /// team list gets new quals right away.
  static Future<void> edit(BuildContext context, CompetitionInfo comp) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.of(context).push<NewCompetition>(
      MaterialPageRoute(builder: (_) => CreateCompetitionPage(initial: comp)),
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
              'Schedule tab.';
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
