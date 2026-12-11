import 'dart:async';

import 'auth_service.dart';
import 'current_event.dart';
import 'pit_alert_service.dart';
import 'pit_map_service.dart';

/// Preview builds only: `flutter build web --dart-define=PIT_ALERT_DEMO=true`
/// shows a sample "Send to Pit Scouting" alert on a sample pit map of the
/// current event, so the alert can be seen without sending one. Nothing is
/// sent to the server. Normal builds never run this.
const bool pitAlertDemo = bool.fromEnvironment('PIT_ALERT_DEMO');

void startPitAlertDemo() {
  if (!pitAlertDemo) return;
  Timer(const Duration(seconds: 6), () async {
    final user = AuthService.instance.currentUser;
    final event = CurrentEvent.instance.competition;
    if (user == null || event == null || !PitAlertService.receives(user)) {
      return;
    }
    // The real pit layout of 2026isde1 from Nexus, with this event's
    // teams placed in its pits (as Nexus's pit addresses would).
    final teams = [for (final t in event.teams) t.number]..sort();
    final raw = await PitMapService.instance.debugRawMap('2026isde1');
    final pitIds = raw is Map && raw['pits'] is Map
        ? [for (final k in (raw['pits'] as Map).keys) '$k']
        : <String>[];
    pitIds.sort((a, b) {
      final letter = a[0].compareTo(b[0]);
      return letter != 0
          ? letter
          : (int.tryParse(a.substring(1)) ?? 0)
              .compareTo(int.tryParse(b.substring(1)) ?? 0);
    });
    final map = PitMap.fromJson(raw, addresses: {
      for (var i = 0; i < teams.length && i < pitIds.length; i++)
        '${teams[i]}': pitIds[i],
    });
    if (map != null) PitMapService.instance.debugUseMap(event.id, map);
    final reported = teams.contains(4590) ? 4590 : teams.first;
    PitAlertService.instance.debugShow(PitAlert(
      id: 'demo-1',
      competition: event.id,
      matchLevel: 'pm',
      setNumber: 1,
      matchNumber: 2,
      reportedTeam: reported,
      reporterName: user.name,
      reporterTeamNumber: user.teamNumber,
      reporterTeamName: user.teamName,
      createdAt: DateTime.now(),
    ));
  });
}
