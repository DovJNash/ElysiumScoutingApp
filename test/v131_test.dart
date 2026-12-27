import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frc_scouting_app/models/scouting_form_config.dart';
import 'package:frc_scouting_app/services/form_settings_service.dart';
import 'package:frc_scouting_app/services/locale_service.dart';
import 'package:frc_scouting_app/services/update_service.dart';

void main() {
  group('update check', () {
    test('compares versions', () {
      expect(UpdateService.compare('1.3.1', '1.3.0'), 1);
      expect(UpdateService.compare('v1.3.0', '1.3.0'), 0);
      expect(UpdateService.compare('1.2.4 beta', '1.3.0'), -1);
      expect(UpdateService.compare('1.10.0', '1.9.9'), 1);
      expect(UpdateService.compare('2.0', '1.9.9'), 1);
    });

    test('reads a GitHub release and picks the file for each device', () {
      final release = UpdateService.parseRelease({
        'tag_name': 'v1.3.1',
        'html_url': 'https://github.com/x/y/releases/tag/v1.3.1',
        'assets': [
          {
            'name': 'elysium-scouting-v1.3.1.apk',
            'browser_download_url': 'https://example.com/a.apk',
          },
          {
            'name': 'elysium-scouting-v1.3.1-windows-x64.zip',
            'browser_download_url': 'https://example.com/w.zip',
          },
        ],
      })!;
      expect(release.version, '1.3.1');
      expect(release.assetFor(UpdatePlatform.android),
          'https://example.com/a.apk');
      expect(release.assetFor(UpdatePlatform.windows),
          'https://example.com/w.zip');
      expect(release.assetFor(UpdatePlatform.web), '');
      expect(UpdateService.parseRelease({}), isNull);
    });
  });

  group('form customization', () {
    tearDown(() => FormSettingsService.instance.debugSet({}));

    test('every removable question has its own key', () {
      for (final kind in FormKind.values) {
        final keys = FormCatalog.of(kind).map((i) => i.key).toList();
        expect(keys.toSet().length, keys.length, reason: '$kind');
      }
      expect(FormCatalog.pit, isNotEmpty);
    });

    test('a removed pit question also removes its follow-up questions', () {
      final followUp =
          PitScoutingV5Config.fields.firstWhere((f) => f.showWhenKey != null);
      final parent = PitScoutingV5Config.fields
          .firstWhere((f) => f.key == followUp.showWhenKey);
      final service = FormSettingsService.instance;
      expect(service.showsPit(followUp), isTrue);
      service.debugSet({'pit.${parent.key}'});
      expect(service.showsPit(parent), isFalse);
      expect(service.showsPit(followUp), isFalse);
      expect(service.shows('match.notes'), isTrue);
    });

    test('every removable question is translated', () async {
      SharedPreferences.setMockInitialValues({});
      await LocaleService.instance.setLocale(const Locale('he'));
      final t = LocaleService.instance.text;
      for (final kind in FormKind.values) {
        for (final item in FormCatalog.of(kind)) {
          expect(t(item.label), isNot(item.label), reason: item.label);
          expect(t(item.section), isNot(item.section), reason: item.section);
        }
      }
      await LocaleService.instance.setLocale(const Locale('en'));
    });
  });
}
