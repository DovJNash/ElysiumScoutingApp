import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/form_file.dart';
import '../models/scouting_form_config.dart';
import 'auth_service.dart';

export '../models/form_file.dart' show FormKind;

/// One question a team can remove from its forms.
class FormItem {
  /// 'match.auto.cycles', 'super.driving', 'pit.driveType'...
  final String key;
  final String label;

  /// Where it is in the form ("Autonomous", "Teleop shifts"...).
  final String section;

  const FormItem(this.key, this.label, this.section);

  /// Part of the core match form (V2.2.1): its answers go into the data of
  /// every team, so no team can remove it.
  bool get core => FormCatalog.core.contains(key);
}

/// The questions that can be removed. Questions the form needs to work
/// (the starting position, who won Autonomous) are not in the lists.
class FormCatalog {
  static const List<FormItem> match = [
    FormItem('match.auto.cycles', 'Number of cycles', 'Autonomous'),
    FormItem('match.auto.ballsShot', 'Number of balls shot by the robot',
        'Autonomous'),
    FormItem(
        'match.auto.collected',
        'Did the robot collect balls during the autonomous period?',
        'Autonomous'),
    FormItem('match.auto.climbed', 'Did the robot climb?', 'Autonomous'),
    FormItem('match.phase.scored',
        'Did the robot score while the Hub was active?', 'Teleop'),
    FormItem('match.phase.collectSources',
        'Where were the balls collected from?', 'Teleop'),
    FormItem('match.phase.defended',
        'Did the robot play defense while the Hub was active?', 'Teleop'),
    FormItem(
        'match.phase.facedDefense', 'Did the robot face defense?', 'Teleop'),
    FormItem('match.inactive.actions',
        'What did the robot do while the Hub was inactive?', 'Teleop'),
    FormItem('match.endgame.actions',
        'What did the robot do during the Endgame?', 'Endgame'),
    FormItem('match.endgame.climbed', 'Did the robot climb?', 'Endgame'),
    FormItem('match.driverSkill', 'How well was the robot driven?', 'Endgame'),
    FormItem('match.notes', 'Notes about the match', 'Endgame'),
  ];

  static const List<FormItem> superScouting = [
    FormItem('super.shooterType',
        'Does the robot have a turret or a static shooter?', 'Super Scouting'),
    FormItem('super.shooting', 'Does the robot shoot?', 'Super Scouting'),
    FormItem(
        'super.collectionTechnique', 'Collection technique', 'Super Scouting'),
    FormItem('super.climbing', 'Does the robot climb?', 'Super Scouting'),
    FormItem('super.containerEmptied', 'Times the robot emptied its container',
        'Super Scouting'),
    FormItem('super.defensiveRole',
        'Does the robot switch to a defensive role?', 'Super Scouting'),
    FormItem(
        'super.facesDefense', 'Does the robot face defense?', 'Super Scouting'),
    FormItem('super.defenseNotes', 'Defense notes', 'Super Scouting'),
    FormItem('super.driving', 'How is the robot driving?', 'Super Scouting'),
    FormItem('super.drivingNotes', 'Driving notes', 'Super Scouting'),
    FormItem('super.broke', 'Did the robot break?', 'Super Scouting'),
    FormItem(
        'super.fouls', 'Did the robot commit any fouls?', 'Super Scouting'),
    FormItem('super.generalNotes', 'General notes', 'Super Scouting'),
    FormItem('super.conclusions', 'Conclusions', 'Super Scouting'),
  ];

  /// Pit questions (follow-up questions go with the question they follow).
  static List<FormItem> get pit => [
        for (final field in PitScoutingV5Config.fields)
          if (field.showWhenKey == null)
            FormItem('pit.${field.key}', field.label, 'Pit Scouting'),
      ];

  /// The match questions every team keeps (V2.2.1). Their answers are the
  /// numbers of the shared data; a removed one would leave holes (zeros)
  /// there. Only the number of cycles and the notes can still be removed.
  static const Set<String> core = {
    'match.auto.ballsShot',
    'match.auto.collected',
    'match.auto.climbed',
    'match.phase.scored',
    'match.phase.collectSources',
    'match.phase.defended',
    'match.phase.facedDefense',
    'match.inactive.actions',
    'match.endgame.actions',
    'match.endgame.climbed',
    'match.driverSkill',
  };

  static List<FormItem> of(FormKind kind) => switch (kind) {
        FormKind.match => match,
        FormKind.superScouting => superScouting,
        FormKind.pit => pit,
      };
}

/// The questions this team removed from its forms. Set by a Leader in
/// Leader tools → Forms; every member of the team gets the
/// same forms. Kept on the device too, so the forms stay the same offline.
class FormSettingsService extends ChangeNotifier {
  FormSettingsService._();
  static final instance = FormSettingsService._();

  Set<String> _hidden = {};

  /// The account the settings were read for.
  String? _loadedFor;

  /// The removed questions. Core questions are never in it, even if an
  /// older version of the app saved them.
  Set<String> get hidden =>
      Set.unmodifiable(_hidden.difference(FormCatalog.core));

  /// Whether the question [key] is shown in the forms.
  bool shows(String key) =>
      FormCatalog.core.contains(key) || !_hidden.contains(key);

  /// Pit: whether [field] (or the question it follows) was removed.
  bool showsPit(PitScoutingFieldSchema field) =>
      shows('pit.${field.key}') &&
      (field.showWhenKey == null || shows('pit.${field.showWhenKey}'));

  String _cacheKey(String userId) => 'elysium_form_settings_$userId';

  /// Reads the team's settings (the saved copy first, then the server).
  Future<void> load() async {
    final user = AuthService.instance.currentUser;
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (_loadedFor != user.id) {
      _hidden = (prefs.getStringList(_cacheKey(user.id)) ?? const []).toSet();
      _loadedFor = user.id;
      notifyListeners();
    }
    try {
      final account = await AuthService.instance.credentials();
      if (account == null) return;
      final result = await Supabase.instance.client.rpc(
        'team_form_settings_get',
        params: {'p_user_id': account.userId, 'p_password': account.password},
      ).timeout(const Duration(seconds: 15));
      final list = result is String ? json.decode(result) : result;
      final next = {
        for (final v in (list as List? ?? const [])) v.toString(),
      };
      await prefs.setStringList(_cacheKey(user.id), next.toList());
      if (!setEquals(next, _hidden)) {
        _hidden = next;
        notifyListeners();
      }
    } catch (_) {
      // Offline or an older server: keep the saved copy.
    }
  }

  /// Leader: save [hidden] for the whole team. Throws when it fails.
  Future<void> save(Set<String> hidden) async {
    hidden = hidden.difference(FormCatalog.core);
    final account = await AuthService.instance.credentials();
    if (account == null) throw StateError('Log in again.');
    await Supabase.instance.client.rpc(
      'leader_save_form_settings',
      params: {
        'p_user_id': account.userId,
        'p_password': account.password,
        'p_hidden': hidden.toList()..sort(),
      },
    ).timeout(const Duration(seconds: 20));
    _hidden = {...hidden};
    final user = AuthService.instance.currentUser;
    if (user != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_cacheKey(user.id), _hidden.toList());
    }
    notifyListeners();
  }

  void clear() {
    _hidden = {};
    _loadedFor = null;
    notifyListeners();
  }

  @visibleForTesting
  void debugSet(Set<String> hidden) {
    _hidden = {...hidden};
    notifyListeners();
  }
}
