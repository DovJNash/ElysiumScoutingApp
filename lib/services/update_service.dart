import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../theme/elysium_theme.dart';
import 'update_installer_stub.dart'
    if (dart.library.io) 'update_installer_io.dart'
    if (dart.library.js_interop) 'update_installer_web.dart' as installer;

/// The newest release on GitHub.
class AppRelease {
  /// "1.3.1".
  final String version;
  final String pageUrl;

  /// Download links by file name.
  final Map<String, String> assets;

  const AppRelease({
    required this.version,
    required this.pageUrl,
    required this.assets,
  });

  /// The file for this platform ('' when the release has none).
  String assetFor(UpdatePlatform platform) {
    final suffix = switch (platform) {
      UpdatePlatform.android => '.apk',
      UpdatePlatform.windows => '-windows-x64.zip',
      _ => '',
    };
    if (suffix.isEmpty) return '';
    for (final entry in assets.entries) {
      if (entry.key.endsWith(suffix)) return entry.value;
    }
    return '';
  }
}

enum UpdatePlatform { android, windows, web, other }

enum UpdateState { unknown, checking, upToDate, available, failed, installing }

/// Checks GitHub for a newer version and installs it: on Android it downloads
/// the APK and opens the installer, on Windows it replaces the app files and
/// restarts, on the website it reloads the page.
class UpdateService extends ChangeNotifier {
  UpdateService._();
  static final instance = UpdateService._();

  static const repository = 'DovJNash/ElysiumScoutingApp';
  static String get currentVersion => Elysium.version;

  UpdateState state = UpdateState.unknown;
  AppRelease? latest;
  DateTime? checkedAt;

  /// 0..1 while an update downloads (null: unknown or not downloading).
  double? progress;
  String? error;

  UpdatePlatform get platform => installer.currentPlatform();

  bool get canInstall =>
      platform == UpdatePlatform.web ||
      (latest != null && latest!.assetFor(platform).isNotEmpty);

  /// "1.3.1" < "1.4.0"; text after a space or dash ("1.2.4 beta") is ignored.
  static int compare(String a, String b) {
    List<int> parts(String v) => v
        .trim()
        .replaceFirst(RegExp('^[vV]'), '')
        .split(RegExp(r'[\s\-+]'))
        .first
        .split('.')
        .map((p) => int.tryParse(p) ?? 0)
        .toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d.sign;
    }
    return 0;
  }

  static AppRelease? parseRelease(Map<String, dynamic> json) {
    final tag = (json['tag_name'] ?? '').toString();
    if (tag.isEmpty) return null;
    return AppRelease(
      version: tag.replaceFirst(RegExp('^[vV]'), ''),
      pageUrl: (json['html_url'] ?? '').toString(),
      assets: {
        for (final a in (json['assets'] as List? ?? const []))
          if (a is Map)
            (a['name'] ?? '').toString():
                (a['browser_download_url'] ?? '').toString(),
      },
    );
  }

  /// Asks GitHub for the newest release. [quiet]: do not show "checking".
  Future<void> check({bool quiet = false}) async {
    if (state == UpdateState.checking || state == UpdateState.installing) {
      return;
    }
    if (!quiet) {
      state = UpdateState.checking;
      error = null;
      notifyListeners();
    }
    try {
      if (platform == UpdatePlatform.web) {
        // The website updates when it is deployed: compare with the version
        // the server has now.
        final response = await http
            .get(Uri.base.resolve(
                'version.json?t=${DateTime.now().millisecondsSinceEpoch}'))
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) {
          throw Exception('The website answered ${response.statusCode}');
        }
        final deployed =
            (json.decode(response.body) as Map)['version']?.toString() ?? '';
        latest = AppRelease(version: deployed, pageUrl: '', assets: const {});
        checkedAt = DateTime.now();
        state = compare(deployed, currentVersion) > 0
            ? UpdateState.available
            : UpdateState.upToDate;
        notifyListeners();
        return;
      }
      final response = await http.get(
        Uri.parse('https://api.github.com/repos/$repository/releases/latest'),
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('GitHub answered ${response.statusCode}');
      }
      final release = parseRelease(
        Map<String, dynamic>.from(json.decode(response.body) as Map),
      );
      if (release == null) throw Exception('No release found');
      latest = release;
      checkedAt = DateTime.now();
      state = compare(release.version, currentVersion) > 0
          ? UpdateState.available
          : UpdateState.upToDate;
    } catch (e) {
      error = '$e';
      if (!quiet || state == UpdateState.checking) state = UpdateState.failed;
    }
    notifyListeners();
  }

  /// Downloads and installs [latest]. Returns an error message, or null.
  Future<String?> install() async {
    final release = latest;
    if (release == null || state == UpdateState.installing) return null;
    state = UpdateState.installing;
    progress = null;
    error = null;
    notifyListeners();
    final url = release.assetFor(platform);
    final result = await installer.install(
      url,
      release.version,
      (value) {
        progress = value;
        notifyListeners();
      },
    );
    // Windows restarts and the website reloads; Android hands over to the
    // installer and comes back here.
    state = result == null ? UpdateState.available : UpdateState.failed;
    error = result;
    progress = null;
    notifyListeners();
    return result;
  }
}
