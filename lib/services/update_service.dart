import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/supabase_config.dart';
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

  /// The size of each file in bytes, to know whether a download is whole.
  final Map<String, int> sizes;

  const AppRelease({
    required this.version,
    required this.pageUrl,
    required this.assets,
    this.sizes = const {},
  });

  /// The file for this platform ('' when the release has none).
  String assetFor(UpdatePlatform platform) => assets[_nameFor(platform)] ?? '';

  /// Its size (0: not known).
  int sizeFor(UpdatePlatform platform) => sizes[_nameFor(platform)] ?? 0;

  String? _nameFor(UpdatePlatform platform) {
    final suffix = switch (platform) {
      UpdatePlatform.android => '.apk',
      UpdatePlatform.windows => '-windows-x64.zip',
      _ => '',
    };
    if (suffix.isEmpty) return null;
    return assets.keys.where((name) => name.endsWith(suffix)).firstOrNull;
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'page': pageUrl,
        'assets': assets,
        'sizes': sizes,
      };

  factory AppRelease.fromJson(Map<String, dynamic> json) => AppRelease(
        version: '${json['version']}',
        pageUrl: '${json['page']}',
        assets: Map<String, String>.from(json['assets'] as Map),
        sizes: Map<String, int>.from(json['sizes'] as Map),
      );
}

/// A version that is being downloaded, or was.
enum DownloadState { none, running, ready, failed }

class UpdateDownload {
  final DownloadState state;

  /// 0..1 (null: not known).
  final double? progress;

  const UpdateDownload(this.state, [this.progress]);
}

enum UpdatePlatform { android, windows, web, other }

enum UpdateState {
  unknown,
  checking,
  upToDate,
  available,
  failed,
  downloading,

  /// Downloaded, and only has to be installed.
  ready,
  installing,
}

/// Checks GitHub for a newer version and installs it: on Android it downloads
/// the APK and opens the installer, on Windows it replaces the app files and
/// restarts, on the website it reloads the page.
///
/// V3.1.2: a download goes on while the user does something else, and a
/// version that is already on the device is not downloaded again.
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

  /// A version whose installation was started, though this is still an older
  /// one: it was cancelled, or Windows could not replace the files.
  String? notInstalled;

  /// Android: the app from before V3.1.0 is still on this phone too.
  bool oldAppInstalled = false;

  static const _latestKey = 'update_latest';
  static const _installingKey = 'update_installing';

  UpdatePlatform get platform => installer.currentPlatform();

  bool get canInstall =>
      platform == UpdatePlatform.web ||
      (latest != null && latest!.assetFor(platform).isNotEmpty);

  /// "1.3.1" < "1.4.0"; text after a space or dash ("1.2.4 beta") is ignored,
  /// apart from the number of a test ("3.2.0-test.1" < "3.2.0-test.2").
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
    int test(String v) => int.tryParse(_testOf(v) ?? '') ?? 0;
    return (test(a) - test(b)).sign;
  }

  static String? _testOf(String version) =>
      RegExp(r'-test\.(\d+)$').firstMatch(version.trim())?.group(1);

  /// The newest test version of a list of releases. Only for the test app: the
  /// real app asks for the latest release, and GitHub never counts a
  /// pre-release as that.
  static AppRelease? newestTest(List<dynamic> releases) {
    AppRelease? newest;
    for (final json in releases.whereType<Map>()) {
      if (json['prerelease'] != true || json['draft'] == true) continue;
      final release = parseRelease(Map<String, dynamic>.from(json));
      if (release == null || _testOf(release.version) == null) continue;
      if (newest == null || compare(release.version, newest.version) > 0) {
        newest = release;
      }
    }
    return newest;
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
      sizes: {
        for (final a in (json['assets'] as List? ?? const []))
          if (a is Map && a['size'] is int)
            (a['name'] ?? '').toString(): a['size'] as int,
      },
    );
  }

  /// Asks GitHub for the newest release. [quiet]: do not show "checking".
  Future<void> check({bool quiet = false}) async {
    if (state == UpdateState.checking ||
        state == UpdateState.downloading ||
        state == UpdateState.installing) {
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
        Uri.parse('https://api.github.com/repos/$repository/releases'
            '${SupabaseConfig.isTestApp ? '?per_page=50' : '/latest'}'),
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw Exception('GitHub answered ${response.statusCode}');
      }
      final answer = json.decode(response.body);
      final release = SupabaseConfig.isTestApp
          ? newestTest(answer as List)
          : parseRelease(Map<String, dynamic>.from(answer as Map));
      if (release == null) throw Exception('No release found');
      latest = release;
      checkedAt = DateTime.now();
      state = compare(release.version, currentVersion) > 0
          ? UpdateState.available
          : UpdateState.upToDate;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_latestKey, json.encode(release.toJson()));
    } catch (e) {
      error = '$e';
      // Without internet a version found before can still be installed.
      final known = await _knownRelease();
      if (known != null) {
        latest = known;
        state = UpdateState.available;
      } else if (!quiet || state == UpdateState.checking) {
        state = UpdateState.failed;
      }
    }
    await _lookAtDevice();
    notifyListeners();
  }

  /// The newest release of an earlier check, when it is newer than this app.
  Future<AppRelease?> _knownRelease() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final text = prefs.getString(_latestKey);
      if (text == null) return null;
      final known = AppRelease.fromJson(
        Map<String, dynamic>.from(json.decode(text) as Map),
      );
      return compare(known.version, currentVersion) > 0 ? known : null;
    } catch (_) {
      return null;
    }
  }

  /// What an earlier download or installation left on this device.
  Future<void> _lookAtDevice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final started = prefs.getString(_installingKey);
      if (started != null && compare(started, currentVersion) <= 0) {
        await prefs.remove(_installingKey); // it worked
        notInstalled = null;
      } else {
        notInstalled = started;
      }
      oldAppInstalled = await installer.hasOldApp();
      final release = latest;
      if (release == null || state == UpdateState.failed) return;
      if (state != UpdateState.available) {
        await installer.clean(null); // the files of the installed version
        return;
      }
      await installer.clean(release.version);
      final found = await installer.download(
        release.version,
        release.sizeFor(platform),
      );
      if (found.state == DownloadState.ready) state = UpdateState.ready;
      if (found.state == DownloadState.running) {
        progress = found.progress;
        state = UpdateState.downloading;
        unawaited(_follow(release));
      }
    } catch (_) {
      // Only helps; without it the version is downloaded again.
    }
  }

  /// Downloads [latest], unless it is already on this device. The state then
  /// becomes [UpdateState.ready] (the website just loads the new version).
  /// Returns an error message, or null.
  Future<String?> download() async {
    final release = latest;
    if (release == null ||
        state == UpdateState.downloading ||
        state == UpdateState.installing) {
      return null;
    }
    if (platform == UpdatePlatform.web) return install();
    state = UpdateState.downloading;
    progress = null;
    error = null;
    notifyListeners();
    try {
      await installer.startDownload(
        release.assetFor(platform),
        release.version,
        release.sizeFor(platform),
      );
    } catch (_) {
      return _downloadFailed();
    }
    return _follow(release);
  }

  /// Shows how far the download is, until it ends.
  Future<String?> _follow(AppRelease release) async {
    while (true) {
      final UpdateDownload found;
      try {
        found = await installer.download(
          release.version,
          release.sizeFor(platform),
        );
      } catch (_) {
        return _downloadFailed();
      }
      if (found.state == DownloadState.ready) {
        progress = null;
        state = UpdateState.ready;
        notifyListeners();
        return null;
      }
      if (found.state != DownloadState.running) return _downloadFailed();
      if (found.progress != progress) {
        progress = found.progress;
        notifyListeners();
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  String _downloadFailed() {
    progress = null;
    state = UpdateState.available;
    notifyListeners();
    return error = 'The update could not be downloaded.';
  }

  /// Installs the downloaded version. Returns an error message, or null.
  Future<String?> install() async {
    final release = latest;
    if (release == null || state == UpdateState.installing) return null;
    state = UpdateState.installing;
    error = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_installingKey, release.version);
    } catch (_) {}
    // Windows restarts and the website reloads; Android hands over to the
    // installer and comes back here.
    error = await installer.install(release.version);
    state = platform == UpdatePlatform.web
        ? UpdateState.available
        : UpdateState.ready;
    if (error == 'The update could not be downloaded.') {
      state = UpdateState.available; // a broken file, removed
    }
    notifyListeners();
    return error;
  }
}
