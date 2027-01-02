import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/locale_service.dart';
import '../services/picture_saver.dart';
import '../services/saved_picture.dart';
import 'localized_text.dart';

/// "Save as image": draws [picture] and saves it under its name.
class SavePictureButton extends StatefulWidget {
  /// The picture, without the ".png" in its name (null: nothing to save, the
  /// person closed the question before it).
  final FutureOr<({String name, SavedPicture picture})?> Function() picture;
  const SavePictureButton({super.key, required this.picture});

  @override
  State<SavePictureButton> createState() => _SavePictureButtonState();
}

class _SavePictureButtonState extends State<SavePictureButton> {
  bool _busy = false;

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    String? message;
    try {
      final wanted = await widget.picture();
      if (wanted == null || !mounted) return;
      setState(() => _busy = true);
      final pictures = await wanted.picture.draw();
      message = await PictureSaver.save(wanted.name, pictures);
    } catch (_) {
      message = LocaleService.instance.text('Could not save the file.');
    }
    if (mounted) setState(() => _busy = false);
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: material.Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: _busy ? null : _save,
        icon: _busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.image_outlined, size: 20),
        label: const Text('Save as image'),
      );
}
