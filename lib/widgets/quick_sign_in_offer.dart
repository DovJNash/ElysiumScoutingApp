import 'package:flutter/material.dart' hide Text;

import '../services/auth_service.dart';
import 'localized_text.dart';

/// Right after a new account is created: offers to link Google and/or turn
/// on fingerprint / face sign-in, so the next sign-in is faster. Shown once;
/// both can also be done later from the profile.
class QuickSignInOffer extends StatefulWidget {
  final Widget child;
  const QuickSignInOffer({super.key, required this.child});

  @override
  State<QuickSignInOffer> createState() => _QuickSignInOfferState();
}

class _QuickSignInOfferState extends State<QuickSignInOffer> {
  @override
  void initState() {
    super.initState();
    // The result of linking Google (the website reloads on the way back).
    AuthService.instance.googleMessage.addListener(_showGoogleMessage);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showGoogleMessage();
      _offer();
    });
  }

  @override
  void dispose() {
    AuthService.instance.googleMessage.removeListener(_showGoogleMessage);
    super.dispose();
  }

  void _showGoogleMessage() {
    final message = AuthService.instance.googleMessage.value;
    if (message == null || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _offer() async {
    final auth = AuthService.instance;
    if (!auth.consumeQuickSignInOffer()) return;
    final google = AuthService.googleSignInAvailable;
    final biometric = await auth.biometricSupported();
    if ((!google && !biometric) || !mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.bolt_rounded),
        title: const Text('Sign in faster next time?'),
        content: const Text(
          'Your account is ready. You can also sign in with Google or with '
          'your fingerprint or face. You can change this later in your '
          'profile.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Not now'),
          ),
          if (biometric)
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pop('biometric'),
              icon: const Icon(Icons.fingerprint_rounded),
              label: const Text('Fingerprint / face'),
            ),
          if (google)
            ElevatedButton.icon(
              onPressed: () => Navigator.of(context).pop('google'),
              icon: const Icon(Icons.account_circle_rounded),
              label: const Text('Link Google'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    try {
      if (choice == 'google') await auth.linkGoogle();
      if (choice == 'biometric') {
        final on = await auth.setBiometric(true);
        if (on && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Fingerprint / face sign-in is on')),
          );
        }
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
