import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/user_model.dart';
import 'account_names.dart';
import 'auth_service.dart';

/// A forgotten password (V3.1). A Leader creates a Password Recovery Code for a
/// member of the team, an admin creates one for anybody (V3.2). It works once,
/// for one hour, and lets the person pick a new password on the sign-in screen.
class PasswordCodeService {
  PasswordCodeService._();
  static final instance = PasswordCodeService._();

  static const _timeout = Duration(seconds: 20);

  SupabaseClient get _client => Supabase.instance.client;

  Future<Object?> _asMe(String function,
      [Map<String, dynamic> params = const {}]) async {
    final account = await AuthService.instance.teamCredentials();
    if (account == null) {
      throw StateError('Your sign-in has expired. Log out and log in again.');
    }
    return _client.rpc(function, params: {
      'p_user_id': account.userId,
      'p_password': account.password,
      ...params,
    }).timeout(_timeout);
  }

  /// A new code for a member of the signed-in Leader's team.
  Future<String> codeForMember(AccountInfo person) async {
    final ftc = AuthService.instance.currentUser?.isFtc ?? false;
    return (await _asMe(
      ftc ? 'ftc_leader_password_code' : 'leader_password_code',
      {'p_member_id': person.id},
    ))
        .toString();
  }

  /// A new code for any account, created by an admin.
  Future<String> codeForAnybody(AccountInfo person) async =>
      (await _asMe('admin_password_code', {
        'p_program': person.program == Program.ftc ? 'ftc' : 'frc',
        'p_member_id': person.id,
      }))
          .toString();

  /// Sets a new password with a code. Returns null when it worked, otherwise
  /// what to tell the person.
  Future<String?> useCode({
    required String name,
    required String code,
    required String newPassword,
  }) async {
    final result = await _client.rpc('password_code_use', params: {
      'p_name': name.trim(),
      'p_code': code.trim(),
      'p_new_password': newPassword,
    }).timeout(_timeout);
    return switch (result) {
      'ok' => null,
      'short' => 'The password must be at least 5 characters, with no spaces',
      _ => 'The name or the code is not right, or the code is too old. '
          'Ask for a new code.',
    };
  }
}
