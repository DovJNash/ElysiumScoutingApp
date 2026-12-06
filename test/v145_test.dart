import 'package:flutter_test/flutter_test.dart';
import 'package:frc_scouting_app/services/data_repository.dart';

void main() {
  group('V1.4.5 downloads only what changed', () {
    test('newestChange finds the latest server time', () {
      final rows = [
        {'ID': 'a', 'updated_at': '2026-12-06T10:00:00.000001+00:00'},
        {'ID': 'b', 'updated_at': '2026-12-06T10:05:00.5+00:00'},
        {'ID': 'c', 'updated_at': null},
      ];
      expect(
        DataRepository.newestChange(rows, 'updated_at', null),
        DateTime.utc(2026, 12, 6, 10, 5, 0, 500),
      );
      final later = DateTime.utc(2026, 12, 6, 11);
      expect(DataRepository.newestChange(rows, 'updated_at', later), later);
      expect(DataRepository.newestChange([], 'updated_at', null), isNull);
    });

    test('a form sent again after its deletion stays', () {
      final deletions = [
        // Sent again: deleted, then saved with the same id.
        {
          'kind': 'scouting',
          'record_id': 'x',
          'deleted_at': '2026-12-06T10:00:00.100+00:00',
        },
        // Really deleted.
        {
          'kind': 'scouting',
          'record_id': 'y',
          'deleted_at': '2026-12-06T10:00:00.100+00:00',
        },
        // A Super Scouting form: not this kind.
        {
          'kind': 'super',
          'record_id': 'z',
          'deleted_at': '2026-12-06T10:00:00.100+00:00',
        },
      ];
      final changed = [
        {'ID': 'x', 'updated_at': '2026-12-06T10:00:00.200+00:00'},
      ];
      expect(
        DataRepository.deletedIds(deletions, changed, superForms: false),
        {'y'},
      );
      expect(
        DataRepository.deletedIds(deletions, const [], superForms: true),
        {'z'},
      );
    });

    test('a deletion after the last save removes the form', () {
      final deletions = [
        {
          'kind': 'scouting',
          'record_id': 'x',
          'deleted_at': '2026-12-06T10:00:01+00:00',
        },
      ];
      final changed = [
        {'ID': 'x', 'updated_at': '2026-12-06T10:00:00+00:00'},
      ];
      expect(
        DataRepository.deletedIds(deletions, changed, superForms: false),
        {'x'},
      );
    });
  });
}
