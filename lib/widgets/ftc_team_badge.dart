import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/ftc_logo_service.dart';
import '../theme/elysium_theme.dart';

/// An FTC team's logo (uploaded by its Leader, V2.0), or its number in an
/// orange box when it has none.
class FtcTeamBadge extends StatelessWidget {
  final int teamNumber;
  final double size;

  const FtcTeamBadge({super.key, required this.teamNumber, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FtcLogoService.instance,
      builder: (context, _) {
        final logo = FtcLogoService.instance.logoOf(teamNumber);
        return ClipRRect(
          borderRadius: BorderRadius.circular(Elysium.radius),
          child: SizedBox(
            width: size,
            height: size,
            child: logo != null
                ? Image.memory(
                    logo,
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) => _number(),
                  )
                : _number(),
          ),
        );
      },
    );
  }

  Widget _number() => ColoredBox(
        color: Elysium.ftcOrange,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(size * 0.08),
            child: FittedBox(
              child: material.Text(
                '$teamNumber',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
      );
}
