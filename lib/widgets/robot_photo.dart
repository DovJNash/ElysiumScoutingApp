import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:image_picker/image_picker.dart';

import '../models/team_model.dart';
import '../services/locale_service.dart';
import '../services/robot_photo_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'question_form.dart';

/// Shows [builder] with the picture of a robot (null: none yet), and again
/// when there is a new one.
class _WithPhoto extends StatefulWidget {
  final String event;
  final int team;
  final Widget Function(BuildContext context, Uint8List? photo) builder;
  const _WithPhoto({
    required this.event,
    required this.team,
    required this.builder,
  });

  @override
  State<_WithPhoto> createState() => _WithPhotoState();
}

class _WithPhotoState extends State<_WithPhoto> {
  @override
  void initState() {
    super.initState();
    unawaited(RobotPhotoService.instance.open(widget.event));
  }

  @override
  void didUpdateWidget(covariant _WithPhoto old) {
    super.didUpdateWidget(old);
    if (old.event != widget.event || old.team != widget.team) {
      unawaited(RobotPhotoService.instance.open(widget.event));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: RobotPhotoService.instance,
        builder: (context, _) => widget.builder(
          context,
          RobotPhotoService.instance.of(widget.event, widget.team),
        ),
      );
}

/// The picture of the robot in the header of a Scouting or Super Scouting
/// form: a small one, a tap shows it large. Nothing when there is none.
class RobotPhotoThumb extends StatelessWidget {
  final String event;
  final TeamInfo team;
  final double size;
  const RobotPhotoThumb({
    super.key,
    required this.event,
    required this.team,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) => _WithPhoto(
        event: event,
        team: team.number,
        builder: (context, photo) => photo == null
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
                child: Semantics(
                  button: true,
                  label: LocaleService.instance.text('Picture of the robot'),
                  child: InkWell(
                    onTap: () => showRobotPhoto(context, photo, team),
                    borderRadius: BorderRadius.circular(6),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.memory(
                        photo,
                        width: size,
                        height: size,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                ),
              ),
      );
}

Future<void> showRobotPhoto(
  BuildContext context,
  Uint8List photo,
  TeamInfo team,
) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(teamTitle(team))),
          backgroundColor: Colors.black,
          body: InteractiveViewer(
            maxScale: 5,
            child: SizedBox.expand(
              child: Image.memory(photo, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );

/// The picture question of Pit Scouting: take or choose it. It is kept when
/// it is picked, not when the form is sent.
class RobotPhotoField extends StatefulWidget {
  final String event;
  final TeamInfo team;
  const RobotPhotoField({super.key, required this.event, required this.team});

  @override
  State<RobotPhotoField> createState() => _RobotPhotoFieldState();
}

class _RobotPhotoFieldState extends State<RobotPhotoField> {
  bool _busy = false;

  /// Computers have no camera button: they choose a file.
  static bool get _hasCamera =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _pick(ImageSource source) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) =>
        messenger.showSnackBar(SnackBar(content: Text(text)));
    try {
      // Large enough to read the robot; the service makes it smaller.
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
      );
      if (file == null || !mounted) return;
      setState(() => _busy = true);
      final kept = await RobotPhotoService.instance
          .put(widget.event, widget.team.number, await file.readAsBytes());
      if (!kept) say('That file is not an image.');
    } catch (_) {
      say(source == ImageSource.camera
          ? 'The camera could not be opened.'
          : 'The picture could not be opened.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _WithPhoto(
        event: widget.event,
        team: widget.team.number,
        builder: (context, photo) {
          final waiting = RobotPhotoService.instance
              .isWaiting(widget.event, widget.team.number);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Picture of the robot',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                'Scouts of every team see it in their forms. Take the robot '
                'only, without people.',
                style: TextStyle(color: Elysium.mutedOf(context)),
              ),
              const SizedBox(height: 10),
              if (photo != null) ...[
                InkWell(
                  onTap: () => showRobotPhoto(context, photo, widget.team),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Elysium.radius),
                    child: Image.memory(
                      photo,
                      height: 200,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
                if (waiting) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Saved on this device. It is sent when there is internet.',
                    style: TextStyle(color: Elysium.mutedOf(context)),
                  ),
                ],
                const SizedBox(height: 10),
              ],
              Wrap(spacing: 10, runSpacing: 8, children: [
                if (_hasCamera)
                  OutlinedButton(
                    onPressed: _busy ? null : () => _pick(ImageSource.camera),
                    child: Text(photo == null
                        ? 'Take a picture'
                        : 'Take a new picture'),
                  ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _pick(ImageSource.gallery),
                  child: Text(_busy
                      ? 'Saving...'
                      : photo == null || _hasCamera
                          ? 'Choose a picture'
                          : 'Another picture'),
                ),
              ]),
            ],
          );
        },
      );
}
