import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/pit_scouting_entry.dart';
import '../models/scouting_entry.dart';
import '../models/super_scouting_entry.dart';
import 'auth_service.dart';
import 'team_rpc.dart';
import 'data_repository.dart';
import 'pit_scouting_service.dart';

/// Leader: saves a corrected form of a member of the same team. The server
/// (`leader_edit_form`) checks the role and the team, and keeps the form's
/// scouter.
class FormEditService {
  static Future<void> saveMatch(ScoutingEntry entry) async {
    await _save('match', entry.toSupabaseMap());
    await DataRepository.instance.pullRemote();
  }

  static Future<void> saveSuper(SuperScoutingEntry entry) async {
    await _save('super', entry.toSupabaseMap());
    await DataRepository.instance.pullRemote();
  }

  static Future<void> savePit(PitScoutingEntry entry) async {
    await _save('pit', entry.toSupabaseMap());
    await PitScoutingService.instance.pull();
  }

  static Future<void> _save(String kind, Map<String, dynamic> row) async {
    final account = await AuthService.instance.teamCredentials();
    if (account == null) throw StateError('Log in again.');
    await Supabase.instance.client.rpc(
      teamFunction('leader_edit_form'),
      params: {
        'p_user_id': account.userId,
        'p_password': account.password,
        'p_kind': kind,
        'p_row': row,
      },
    ).timeout(const Duration(seconds: 20));
  }

  /// A short message for a failed save.
  static String describe(Object error) {
    final text = '$error';
    if (text.contains('own team')) {
      return 'You can only edit forms of your own team.';
    }
    if (text.contains('Only a Leader')) return 'Only a Leader can edit forms.';
    if (text.contains('not found')) {
      return 'The form was not found. It may have been deleted.';
    }
    return 'Could not save. Check the connection and try again.';
  }
}
