import 'package:flutter/material.dart';

import '../models/team_model.dart';
import '../services/locale_service.dart';
import '../services/tba_service.dart';

/// App bar button: downloads the events, teams and matches from The Blue
/// Alliance again (for example to see whether your matches were published)
/// and makes every open screen load them again.
class TbaRefreshButton extends StatefulWidget {
  const TbaRefreshButton({super.key});

  @override
  State<TbaRefreshButton> createState() => _TbaRefreshButtonState();
}

class _TbaRefreshButtonState extends State<TbaRefreshButton> {
  bool _busy = false;

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await refreshTbaData(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: LocaleService.instance,
        builder: (context, _) => IconButton(
          tooltip: LocaleService.instance.text('Refresh competition data'),
          onPressed: _busy ? null : _refresh,
          icon: _busy
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Theme.of(context).appBarTheme.foregroundColor,
                  ),
                )
              : const Icon(Icons.refresh_rounded),
        ),
      );
}

/// Downloads the events, teams and matches again (for example to see whether
/// the schedule was published), makes every open screen load them again and
/// tells the user how it went.
Future<void> refreshTbaData(BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  CompetitionRepository.invalidate();
  var reachable = false;
  for (final year in CompetitionRepository.seasons) {
    try {
      await TbaService.instance.israeliEvents(year: year);
      reachable = true;
    } catch (_) {}
  }
  TbaService.instance.refreshTick.value++;
  messenger?.showSnackBar(
    SnackBar(
      content: Text(
        LocaleService.instance.text(
          reachable
              ? 'Competition data refreshed.'
              : 'No connection. Showing the data saved on this device.',
        ),
      ),
    ),
  );
}
