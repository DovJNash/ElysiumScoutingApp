import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:supabase_flutter/supabase_flutter.dart';

/// An FTC team from The Orange Alliance (V2.0).
class FtcTeam {
  final int number;

  /// TOA's short name ("BTJ").
  final String name;
  final String city;

  const FtcTeam({required this.number, required this.name, this.city = ''});

  factory FtcTeam.fromToa(Map<String, dynamic> json) {
    final number = (json['team_number'] as num?)?.toInt() ??
        int.tryParse('${json['team_key'] ?? ''}') ??
        0;
    final short = '${json['team_name_short'] ?? ''}'.trim();
    final long = '${json['team_name_long'] ?? ''}'.trim();
    return FtcTeam(
      number: number,
      name: short.isNotEmpty
          ? short
          : long.isNotEmpty
              ? long
              : 'Team $number',
      city: '${json['city'] ?? ''}'.trim(),
    );
  }

  factory FtcTeam.fromJson(Map<String, dynamic> json) => FtcTeam(
        number: (json['number'] as num?)?.toInt() ?? 0,
        name: '${json['name'] ?? ''}',
        city: '${json['city'] ?? ''}',
      );

  Map<String, dynamic> toJson() =>
      {'number': number, 'name': name, 'city': city};
}

/// FTC teams: this season's Israeli list (bundled), and The Orange Alliance
/// through the `toa-proxy` server function (which holds the TOA key) for a
/// team that is typed in.
class ToaService {
  ToaService._();
  static final instance = ToaService._();

  static const functionName = 'toa-proxy';

  /// TOA's region of the Israeli FTC teams and events.
  static const israelRegion = 'ISR';

  Future<Object?> _get(Map<String, dynamic> body) async {
    final response = await Supabase.instance.client.functions
        .invoke(functionName, body: body)
        .timeout(const Duration(seconds: 20));
    if (response.status < 200 || response.status >= 300) {
      throw Exception(
          'The Orange Alliance request failed (${response.status})');
    }
    return response.data;
  }

  /// The Israeli FTC teams of this season, as FIRST lists them
  /// (ftc-events.firstinspires.org, region IL). Bundled with the app, so
  /// the list also works offline. By number.
  static const teamsAsset = 'assets/ftc_israel_teams.json';
  List<FtcTeam>? _israeli;

  Future<List<FtcTeam>> israeliTeams() async {
    return _israeli ??= parseTeamList(await rootBundle.loadString(teamsAsset));
  }

  static List<FtcTeam> parseTeamList(String source) {
    final data = json.decode(source) as Map<String, dynamic>;
    return [
      for (final row in data['teams'] as List)
        FtcTeam.fromJson(Map<String, dynamic>.from(row as Map)),
    ].where((t) => t.number > 0).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
  }

  /// One FTC team by number (for a team typed in by hand), or null when TOA
  /// does not know it.
  Future<FtcTeam?> teamByNumber(int number) async {
    try {
      for (final team in await israeliTeams()) {
        if (team.number == number) return team;
      }
    } catch (_) {}
    try {
      final data = await _get({'kind': 'team', 'team': '$number'});
      final row = data is List && data.isNotEmpty ? data.first : data;
      if (row is Map) {
        final team = FtcTeam.fromToa(Map<String, dynamic>.from(row));
        if (team.number > 0) return team;
      }
    } catch (_) {}
    return null;
  }
}
