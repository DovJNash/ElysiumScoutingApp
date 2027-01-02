import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/user_model.dart';
import 'auth_service.dart';

/// An account in a list of a Leader or an admin.
class AccountInfo {
  final String id;
  final String name;

  /// FRC or FTC.
  final String program;
  final int? teamNumber;
  final String? role;

  const AccountInfo({
    required this.id,
    required this.name,
    required this.program,
    this.teamNumber,
    this.role,
  });
}

/// What an admin does with names (V3.2): sees every account, changes a
/// Hebrew name, and turns "English names only" on when none is left.
class AccountNames {
  AccountNames._();
  static final instance = AccountNames._();

  Future<Object?> _asAdmin(String function,
      [Map<String, dynamic> params = const {}]) async {
    final account = await AuthService.instance.credentials();
    if (account == null) {
      throw StateError('Your sign-in has expired. Log out and log in again.');
    }
    return Supabase.instance.client.rpc(function, params: {
      'p_user_id': account.userId,
      'p_password': account.password,
      ...params,
    }).timeout(const Duration(seconds: 20));
  }

  /// Every account of FRC and FTC.
  Future<List<AccountInfo>> all() async {
    final rows = await _asAdmin('admin_accounts') as List;
    return [
      for (final r in rows.cast<Map>())
        AccountInfo(
          id: r['user_id'].toString(),
          name: r['user_name'].toString(),
          program: Program.normalize(r['program']),
          teamNumber: (r['team_number'] as num?)?.toInt(),
          role: UserRole.normalize('${r['user_role']}'),
        ),
    ];
  }

  /// Gives [account] another name. The own account goes the way of the
  /// profile, so the sign-in of this device moves with it.
  Future<void> rename(AccountInfo account, String name) async {
    final problem = AuthService.nameProblem(name);
    if (problem != null) throw StateError(problem);
    if (account.id == AuthService.instance.currentUser?.id) {
      return AuthService.instance.renameMe(name);
    }
    await _asAdmin('admin_rename', {
      'p_program': account.program,
      'p_member_id': account.id,
      'p_name': name.trim(),
    });
  }

  Future<bool> setEnglishOnly(bool on) async =>
      await _asAdmin('admin_english_names', {'p_on': on}) == true;
}
