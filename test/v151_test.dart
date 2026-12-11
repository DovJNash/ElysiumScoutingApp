import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/models/team_model.dart';
import 'package:frc_scouting_app/services/tba_service.dart';

void main() {
  group('Competition from a TBA event', () {
    test('team names are saved, placeholders are not', () {
      final names = CompetitionRepository.teamNamesOf(const [
        TeamInfo(number: 254, name: 'The Cheesy Poofs', logoUrl: ''),
        TeamInfo(number: 1937, name: ' Elysium ', logoUrl: ''),
        TeamInfo(number: 9999, name: 'Team 9999', logoUrl: ''),
        TeamInfo(number: 118, name: '', logoUrl: ''),
      ]);
      expect(names, {'254': 'The Cheesy Poofs', '1937': 'Elysium'});
    });

    test('events of any country are read', () {
      final event = TbaEvent.fromJson({
        'key': '2026cmptx',
        'name': 'FIRST Championship',
        'city': 'Houston',
        'country': 'USA',
        'start_date': '2026-04-29',
      });
      expect(event.key, '2026cmptx');
      expect(event.country, 'USA');
      expect(TbaEvent.fromJson(event.toJson()).startDate, '2026-04-29');
    });
  });
}
