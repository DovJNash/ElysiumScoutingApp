import 'update_service.dart';

UpdatePlatform currentPlatform() => UpdatePlatform.other;

Future<String?> install(
  String url,
  String version,
  void Function(double? progress) onProgress,
) async =>
    'Updating is not supported here.';
