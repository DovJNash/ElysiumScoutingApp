import '../services/locale_service.dart';
import 'package:flutter/material.dart';

import '../services/app_navigation.dart';

/// App bar button that returns to the home screen of the signed-in role.
class HomeButton extends StatelessWidget {
  const HomeButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: LocaleService.instance.text('Home'),
        onPressed: () => AppNavigation.goHome(context),
        icon: const Icon(Icons.home_rounded),
      );
}
