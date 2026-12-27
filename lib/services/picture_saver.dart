import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';

import 'locale_service.dart';

/// Saves PNG pictures where the person finds them (V3): a download on the
/// website, the Downloads folder on a computer, the gallery on a phone.
class PictureSaver {
  /// Tests: gets the pictures instead of the device.
  @visibleForTesting
  static Future<void> Function(String name, Uint8List bytes)? debugSave;

  /// Saves [pictures] as "[name].png" ("[name] 1.png", "[name] 2.png" when
  /// there are several). Returns what to tell the person, or null when they
  /// closed the window that asks where to save.
  static Future<String?> save(String name, List<Uint8List> pictures) async {
    final phone = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final saved = <String>[];
    for (final (i, bytes) in pictures.indexed) {
      final file = pictures.length == 1 ? name : '$name ${i + 1}';
      if (debugSave case final save?) {
        await save(file, bytes);
      } else if (phone) {
        if (!await _onPhone(file, bytes)) return null;
      } else {
        await FileSaver.instance.saveFile(
          name: file,
          bytes: bytes,
          fileExtension: 'png',
          mimeType: MimeType.png,
        );
      }
      saved.add('$file.png');
    }
    final t = LocaleService.instance.text;
    final where = kIsWeb
        ? t('Saved')
        : phone
            ? t('Saved to the pictures on this phone')
            : t('Saved in Downloads');
    return '$where: \u2066${saved.join(', ')}\u2069';
  }

  /// Into Pictures/Elysium. Android 9 and older do not allow that without a
  /// permission: there the phone asks where to save.
  static Future<bool> _onPhone(String name, Uint8List bytes) async {
    try {
      await FileSaver.instance.saveToGallery(
        name: name,
        bytes: bytes,
        fileExtension: 'png',
        mimeType: MimeType.png,
        album: 'Elysium',
      );
      return true;
    } catch (_) {
      final path = await FileSaver.instance.saveAs(
        name: name,
        bytes: bytes,
        fileExtension: 'png',
        mimeType: MimeType.png,
      );
      return path != null;
    }
  }
}
