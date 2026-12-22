import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/ftc_logo_service.dart';
import '../theme/elysium_theme.dart';
import 'network_avatar.dart';

/// An FTC team's logo: the one its Leader uploaded (V2.0), else its FIRST
/// logo from FTCScout (V2.2.4), else its number in an orange box.
class FtcTeamBadge extends StatelessWidget {
  final int teamNumber;
  final double size;

  const FtcTeamBadge({super.key, required this.teamNumber, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FtcLogoService.instance,
      builder: (context, _) {
        final logos = FtcLogoService.instance;
        final uploaded = logos.logoOf(teamNumber);
        final newUrl = logos.newScoutUrlOf(teamNumber);
        return ClipRRect(
          borderRadius: BorderRadius.circular(Elysium.radius),
          child: SizedBox(
            width: size,
            height: size,
            child: uploaded != null
                ? _picture(uploaded)
                // Many of these are dark on a transparent background: the
                // white keeps them readable in dark mode.
                : ColoredBox(
                    color: Colors.white,
                    child: newUrl != null
                        ? NetworkAvatar(
                            urls: [newUrl],
                            fallback: _picture(logos.scoutLogoOf(teamNumber)),
                          )
                        : _picture(logos.scoutLogoOf(teamNumber)),
                  ),
          ),
        );
      },
    );
  }

  Widget _picture(Uint8List? logo) => logo == null
      ? _number()
      : Image.memory(
          logo,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _number(),
        );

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
