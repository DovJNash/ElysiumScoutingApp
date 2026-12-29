import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/locale_service.dart';
import '../services/picture_saver.dart';
import '../services/saved_picture.dart';
import 'localized_text.dart';

/// "Save as image": draws [table] and saves it as [name].png.
class SavePictureButton extends StatefulWidget {
  final String name;
  final SavedPicture Function() picture;
  const SavePictureButton({super.key, required this.name, required this.picture});

  @override
  State<SavePictureButton> createState() => _SavePictureButtonState();
}

class _SavePictureButtonState extends State<SavePictureButton> {
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    String? message;
    try {
      final pictures = await widget.picture().draw();
      message = await PictureSaver.save(widget.name, pictures);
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
