import 'package:flutter/material.dart' hide Text;

import '../services/auth_service.dart';
import '../services/locale_service.dart';
import '../services/network_service.dart';
import '../services/password_code_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';

/// Picks a new password with the code from a Leader (V3.1), and signs in.
class ForgotPasswordPage extends StatefulWidget {
  final String name;

  const ForgotPasswordPage({super.key, this.name = ''});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  late final _name = TextEditingController(text: widget.name);
  final _code = TextEditingController();
  final _password = TextEditingController();
  bool _showPassword = false;
  bool _saving = false;
  String? _error;

  String t(String text) => LocaleService.instance.text(text);

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_name.text.trim().isEmpty ||
        _code.text.trim().isEmpty ||
        _password.text.isEmpty) {
      setState(() => _error = 'Fill in your name, the code and a new password');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      final problem = await PasswordCodeService.instance.useCode(
        name: _name.text,
        code: _code.text,
        newPassword: _password.text,
      );
      if (problem != null) {
        if (mounted) setState(() => _error = problem);
        return;
      }
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    // The new password is set. If signing in fails now (no internet), the
    // person can do it on the screen below.
    try {
      await AuthService.instance
          .login(name: _name.text, password: _password.text);
    } catch (_) {}
    if (mounted) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TopBar(title: const Text('New password')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Ask your Leader for a Password Recovery Code. A Leader gets '
                'one from an admin. It works once, for one hour.',
                style: TextStyle(color: Elysium.mutedOf(context), height: 1.4),
              ),
              const SizedBox(height: 20),
              TextField(
                // Hebrew too: accounts can still have Hebrew names.
                controller: _name,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
                decoration: InputDecoration(labelText: t('Name')),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration:
                    InputDecoration(labelText: t('Password Recovery Code')),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _password,
                obscureText: !_showPassword,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(
                  labelText: t('New password'),
                  helperText: t('At least 5 characters, no spaces'),
                  suffixIcon: IconButton(
                    tooltip:
                        t(_showPassword ? 'Hide password' : 'Show password'),
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                    icon: Icon(
                      _showPassword
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                    ),
                  ),
                ),
                onSubmitted: (_) => _save(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving...' : 'Save and log in'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
