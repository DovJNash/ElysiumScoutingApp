import 'package:flutter/material.dart';

import '../services/app_settings_service.dart';
import '../services/locale_service.dart';
import 'tba_refresh_button.dart';

/// The small buttons in the top bar, before the account button (V3): load the
/// competition data again, light or dark, and the language.
class TopBarButtons extends StatelessWidget {
  const TopBarButtons({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          AppSettingsService.instance,
          LocaleService.instance,
        ]),
        builder: (context, _) {
          final settings = AppSettingsService.instance;
          final locale = LocaleService.instance;
          final dark = settings.isDarkMode;
          // Narrower on a phone: the event name needs the room.
          final width = MediaQuery.sizeOf(context).width < 480 ? 36.0 : 44.0;
          return IconButtonTheme(
            data: IconButtonThemeData(
              style: IconButton.styleFrom(
                foregroundColor: Colors.white,
                iconSize: 22,
                minimumSize: Size(width, 48),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: const RoundedRectangleBorder(),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const TbaRefreshButton(),
                IconButton(
                  tooltip: locale.text(dark ? 'Light mode' : 'Dark mode'),
                  onPressed: () => settings.setDarkMode(!dark),
                  icon: Icon(dark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined),
                ),
                IconButton(
                  tooltip: locale.text('Language'),
                  onPressed: () =>
                      locale.setLocale(Locale(locale.isHebrew ? 'en' : 'he')),
                  icon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.language_rounded, size: 20),
                      const SizedBox(width: 3),
                      Text(
                        locale.isHebrew ? 'HEB' : 'ENG',
                        maxLines: 1,
                        // It has to fit next to the event name.
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
}
