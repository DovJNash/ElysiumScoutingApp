class UserRole {
  static const String scouter = 'Scouter';
  static const String strategy = 'Strategy';
  static const String leader = 'Leader';

  static String normalize(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'strategy') return strategy;
    if (lower == 'leader' || lower == 'lead') return leader;
    return scouter;
  }
}

/// FRC or FTC (V2.0). An account belongs to one of them; FTC accounts live
/// in their own server tables and never reach FRC data.
class Program {
  static const String frc = 'frc';
  static const String ftc = 'ftc';

  static String normalize(Object? raw) =>
      '$raw'.trim().toLowerCase() == ftc ? ftc : frc;
}

class UserModel {
  final String id;
  final String name;
  final String role;
  final int teamNumber;
  final String teamName;

  /// [Program.frc] or [Program.ftc].
  final String program;

  const UserModel({
    required this.id,
    required this.name,
    required this.role,
    this.teamNumber = 0,
    this.teamName = '',
    this.program = Program.frc,
  });

  bool get isFtc => program == Program.ftc;

  /// Strategy members and Leaders see the numbers of the teams, and
  /// write the pick list and the match plans (V2.3).
  bool get plansMatches => role == 'Strategy' || role == 'Leader';

  /// Row returned by the login / sign-up RPCs. [program]: when the row does
  /// not say (app_login, ftc_signup...).
  factory UserModel.fromRpc(
    Map<String, dynamic> m, {
    String program = Program.frc,
  }) =>
      UserModel(
        id: m['user_id'].toString(),
        name: m['user_name'].toString(),
        role: UserRole.normalize(m['user_role'].toString()),
        teamNumber: (m['team_number'] as num?)?.toInt() ?? 0,
        teamName: m['team_name']?.toString() ?? '',
        program: Program.normalize(m['program'] ?? program),
      );

  factory UserModel.fromMap(Map<String, dynamic> m) => UserModel(
        id: m['id']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        role: UserRole.normalize(m['role']?.toString() ?? UserRole.scouter),
        teamNumber: (m['teamNumber'] as num?)?.toInt() ?? 0,
        teamName: m['teamName']?.toString() ?? '',
        program: Program.normalize(m['program']),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'role': role,
        'teamNumber': teamNumber,
        'teamName': teamName,
        'program': program,
      };
}
