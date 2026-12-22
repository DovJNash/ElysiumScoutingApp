import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'ftc_data_service.dart';

/// FTC team logos (V2.0). A team's Leader uploads its logo; a team without
/// one shows its FIRST logo from FTCScout (V2.2.4).
/// They are kept on the device too, so they show offline.
class FtcLogoService extends ChangeNotifier {
  FtcLogoService._();
  static final instance = FtcLogoService._();

  static const _prefsKey = 'ftc_team_logos_v1';

  /// Side of the square logo that is saved, in pixels.
  static const logoSize = 160;

  Map<int, Uint8List> _logos = {};
  bool _loadedSaved = false;
  Future<void>? _refreshing;

  /// The logo the team's Leader uploaded.
  Uint8List? logoOf(int teamNumber) => _logos[teamNumber];

  Map<int, Uint8List> _scoutLogos = {};
  Map<int, String> _newScoutUrls = {};

  /// The team's FTCScout logo that is built into the app.
  Uint8List? scoutLogoOf(int teamNumber) => _scoutLogos[teamNumber];

  /// Where the team's FTCScout logo is, when it is not the one built into
  /// the app (a new or changed logo).
  String? newScoutUrlOf(int teamNumber) => _newScoutUrls[teamNumber];

  /// FTCScout logos: the ones built in at once, then any newer ones.
  Future<void> loadScoutLogos() async {
    try {
      if (_scoutLogos.isEmpty) {
        _scoutLogos = decodeAll(await FtcOfflineBundle.scoutLogos());
        if (_scoutLogos.isNotEmpty) notifyListeners();
      }
      setScoutUrls(
        now: await FtcDataService.instance.scoutLogoUrls(),
        bundled: await FtcDataService.bundledLogoUrls(),
      );
    } catch (_) {
      // The built-in logos and the numbers still show.
    }
  }

  @visibleForTesting
  void setScoutUrls({
    required Map<int, String> now,
    required Map<int, String> bundled,
  }) {
    _newScoutUrls = {
      for (final e in now.entries)
        if (bundled[e.key] != e.value || !_scoutLogos.containsKey(e.key))
          e.key: e.value,
    };
    notifyListeners();
  }

  @visibleForTesting
  void debugReset({Map<int, Uint8List> uploaded = const {}}) {
    _logos = {...uploaded};
    _scoutLogos = {};
    _newScoutUrls = {};
  }

  Future<void> _loadSaved() async {
    if (_loadedSaved) return;
    _loadedSaved = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      // Never online on this device yet: the logos bundled in the app (V2.1).
      final encoded = raw == null
          ? await FtcOfflineBundle.logos()
          : Map<String, dynamic>.from(json.decode(raw) as Map);
      if (encoded.isEmpty) return;
      _logos = decodeAll(encoded);
      notifyListeners();
    } catch (_) {}
  }

  /// Saved logos at once, then the server's (when online).
  Future<void> refresh() => _refreshing ??= _refresh().whenComplete(() {
        _refreshing = null;
      });

  Future<void> _refresh() =>
      Future.wait([_refreshUploaded(), loadScoutLogos()]);

  Future<void> _refreshUploaded() async {
    await _loadSaved();
    try {
      final rows = await Supabase.instance.client
          .rpc('ftc_team_logos')
          .timeout(const Duration(seconds: 15)) as List;
      final encoded = <String, dynamic>{
        for (final row in rows)
          if (row is Map) '${row['team_number']}': '${row['image']}',
      };
      _logos = decodeAll(encoded);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, json.encode(encoded));
      notifyListeners();
    } catch (_) {
      // Offline, or a server before V2.0: keep the saved logos.
    }
  }

  static Map<int, Uint8List> decodeAll(Map<String, dynamic> encoded) {
    final logos = <int, Uint8List>{};
    encoded.forEach((team, image) {
      final number = int.tryParse(team);
      if (number == null) return;
      try {
        logos[number] = base64Decode('$image');
      } catch (_) {}
    });
    return logos;
  }

  /// A picked image as a small square PNG: cropped to the middle and
  /// shrunk. Null when the file is not an image.
  static Uint8List? squarePng(Uint8List bytes) {
    final picture = img.decodeImage(bytes);
    if (picture == null) return null;
    final side =
        picture.width < picture.height ? picture.width : picture.height;
    final square = img.copyCrop(
      picture,
      x: (picture.width - side) ~/ 2,
      y: (picture.height - side) ~/ 2,
      width: side,
      height: side,
    );
    final small = side > logoSize
        ? img.copyResize(square,
            width: logoSize,
            height: logoSize,
            interpolation: img.Interpolation.average)
        : square;
    return Uint8List.fromList(img.encodePng(small));
  }

  /// Sets the signed-in Leader's team logo ([png] null = remove it).
  Future<void> setOwnLogo(Uint8List? png) async {
    final user = AuthService.instance.currentUser;
    final password = await AuthService.instance.currentPassword();
    if (user == null || !user.isFtc || password == null) {
      throw Exception('Log in first.');
    }
    await Supabase.instance.client.rpc('ftc_set_team_logo', params: {
      'p_user_id': user.id,
      'p_password': password,
      'p_image': png == null ? null : base64Encode(png),
    }).timeout(const Duration(seconds: 20));
    if (png == null) {
      _logos.remove(user.teamNumber);
    } else {
      _logos[user.teamNumber] = png;
    }
    notifyListeners();
    unawaited(_saveLocal());
  }

  Future<void> _saveLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        json.encode({
          for (final e in _logos.entries) '${e.key}': base64Encode(e.value),
        }),
      );
    } catch (_) {}
  }
}
