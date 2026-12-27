import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/form_file.dart';
import '../models/match_title.dart';
import '../models/team_model.dart';
import '../services/locale_service.dart';
import '../services/pit_alert_service.dart';
import '../services/pit_map_service.dart';
import 'localized_text.dart';
import 'entry_detail_dialog.dart';
import 'pit_map_view.dart';
import 'pit_scouting_form.dart';
import 'question_form.dart';

/// Shows a "Send to Pit Scouting" alert (V1.5) on top of every screen of a
/// Strategy member or Leader: who saw what, the robot's pit circled in red
/// on the pit map, an X to close it and "Perform Pit Scouting".
class PitAlertOverlay extends StatefulWidget {
  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  const PitAlertOverlay({
    super.key,
    required this.child,
    required this.navigatorKey,
    required this.messengerKey,
  });

  @override
  State<PitAlertOverlay> createState() => _PitAlertOverlayState();
}

class _PitAlertOverlayState extends State<PitAlertOverlay> {
  String? _mapFor;
  PitMap? _map;
  bool _claiming = false;

  Future<void> _loadMap(String competition) async {
    if (_mapFor == competition) return;
    _mapFor = competition;
    final map = await PitMapService.instance.mapFor(competition);
    if (mounted && _mapFor == competition) setState(() => _map = map);
  }

  Future<void> _perform(PitAlert alert) async {
    setState(() => _claiming = true);
    final takenBy = await PitAlertService.instance.claim(alert);
    if (!mounted) return;
    setState(() => _claiming = false);
    final t = LocaleService.instance.text;
    if (takenBy != null) {
      widget.messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(
            takenBy.isEmpty
                ? t('Could not reach the server. Try again.')
                : LocaleService.instance.isHebrew
                    ? 'זה כבר בטיפול של $takenBy.'
                    : '$takenBy is already on it.',
          ),
        ),
      );
      return;
    }
    final navigator = widget.navigatorKey.currentState;
    if (navigator == null) return;
    // Leaving asks first, like the pit form in the Scout section. (V2.3: the
    // unfinished form waits in the pit list.)
    Future<void> leave(BuildContext context) async {
      final ok = keepsDrafts(FormKind.pit, alert.competition) ||
          await confirmDialog(
            context,
            title: 'Leave this form?',
            message: 'The answers you entered for this team will be lost.',
            confirmLabel: 'Leave',
          );
      if (ok && context.mounted) Navigator.of(context).pop();
    }

    navigator.push(
      MaterialPageRoute<void>(
        builder: (context) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) leave(context);
          },
          child: Scaffold(
            body: SafeArea(
              child: PitScoutingForm(
                competition: CompetitionInfo(
                  id: alert.competition,
                  name: alert.competition,
                  teams: const [],
                ),
                team: TeamInfo.unlisted(alert.reportedTeam),
                visitMatch: fullMatchTitle(
                  alert.matchLevel,
                  alert.setNumber,
                  alert.matchNumber,
                ),
                visitTag:
                    '${alert.matchLevel}${alert.setNumber}-${alert.matchNumber}',
                onBack: () => leave(context),
                onSubmitted: () => Navigator.of(context).pop(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, PitAlert alert) {
    final map = _mapFor == alert.competition ? _map : null;
    final hasPit = map?.pitOf(alert.reportedTeam) != null;
    final height = MediaQuery.sizeOf(context).height;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 480, maxHeight: height * 0.9),
        child: Card(
          margin: const EdgeInsets.all(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.build_circle_outlined,
                        color: Color(0xFFE53935)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Pit visit needed',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: LocaleService.instance.text('Close'),
                      onPressed: () => PitAlertService.instance.close(alert),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: m.Text(alert.message),
                ),
                if (map != null && hasPit) ...[
                  const SizedBox(height: 12),
                  Flexible(
                    child: SizedBox(
                      height: 280,
                      child: PitMapView(
                        map: map,
                        highlight: alert.reportedTeam,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _claiming ? null : () => _perform(alert),
                      icon: const Icon(Icons.assignment_rounded),
                      label: Text(
                        _claiming ? 'Please wait...' : 'Perform Pit Scouting',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PitAlertService.instance,
      builder: (context, child) {
        final alert = PitAlertService.instance.open;
        if (alert == null) return child!;
        _loadMap(alert.competition);
        return Stack(
          children: [
            child!,
            Positioned.fill(
              child: Material(
                color: Colors.black54,
                child: SafeArea(child: _card(context, alert)),
              ),
            ),
          ],
        );
      },
      child: widget.child,
    );
  }
}
