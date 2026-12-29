import 'package:flutter/material.dart' hide Text;

import '../models/scouting_form_config.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Pre-Match starting position: the scouter taps the zone directly on the
/// labelled field image (see [ScoutingFormConfig.startZones]).
class StartPositionPicker extends StatelessWidget {
  final String title;
  final String value;
  final ValueChanged<String> onChanged;

  const StartPositionPicker({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
  });

  /// The zone under [point] (image pixels). A tap that just misses a zone
  /// still picks the closest one within [tolerance] pixels, because the zones
  /// are narrow on a phone screen.
  static StartZone? zoneAt(
    Offset point, {
    List<StartZone> zones = ScoutingFormConfig.startZones,
    double tolerance = 24,
  }) {
    StartZone? best;
    var bestDistance = double.infinity;
    for (final zone in zones) {
      final dx = point.dx < zone.left
          ? zone.left - point.dx
          : point.dx > zone.right
              ? point.dx - zone.right
              : 0.0;
      final dy = point.dy < zone.top
          ? zone.top - point.dy
          : point.dy > zone.bottom
              ? point.dy - zone.bottom
              : 0.0;
      final distance = dx * dx + dy * dy;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = zone;
      }
    }
    return best != null && bestDistance <= tolerance * tolerance ? best : null;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const imageWidth = ScoutingFormConfig.startFieldImageWidth;
    const imageHeight = ScoutingFormConfig.startFieldImageHeight;
    return ElysiumCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AspectRatio(
                aspectRatio: imageWidth / imageHeight,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final scaleX = constraints.maxWidth / imageWidth;
                    final scaleY = constraints.maxHeight / imageHeight;
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) {
                          final zone = zoneAt(
                            Offset(
                              details.localPosition.dx / scaleX,
                              details.localPosition.dy / scaleY,
                            ),
                          );
                          if (zone != null) onChanged(zone.name);
                        },
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Image.asset(
                                ScoutingFormConfig.startFieldImage,
                                fit: BoxFit.fill,
                                errorBuilder: (context, error, stackTrace) =>
                                    Center(
                                  child: Text(
                                    'Field image could not be loaded.',
                                    style: TextStyle(
                                      color: dark
                                          ? Elysium.darkMutedNow
                                          : Elysium.mutedOf(context),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            for (final zone in ScoutingFormConfig.startZones)
                              if (zone.name == value)
                                Positioned(
                                  left: zone.left * scaleX,
                                  top: zone.top * scaleY,
                                  width: (zone.right - zone.left) * scaleX,
                                  height: (zone.bottom - zone.top) * scaleY,
                                  child: IgnorePointer(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFD166)
                                            .withAlpha(110),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: const Color(0xFFFFD166),
                                          width: 3,
                                        ),
                                      ),
                                      child: const Center(
                                        child: Icon(
                                          Icons.check_circle_rounded,
                                          color: Colors.white,
                                          size: 22,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tap the area where the robot started the match.',
            style: TextStyle(
              color: dark ? Elysium.darkMutedNow : Elysium.mutedOf(context),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value.isEmpty
                ? LocaleService.instance.text('No selection')
                : LocaleService.instance.text(value),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Elysium.blueTextOf(context),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
