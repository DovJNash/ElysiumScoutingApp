import 'package:flutter/material.dart' hide Text;

import '../models/match_title.dart';
import '../services/english_only.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/locale_service.dart';
import '../services/pit_scouting_service.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'home_button.dart';
import 'app_version_card.dart';
import 'filled_by.dart';
import 'localized_text.dart';
import 'my_submissions_sheet.dart';
import 'notification_settings.dart';
import 'form_viewer.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _name = TextEditingController();
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  bool _saving = false;
  bool _biometricSupported = false;
  bool _biometricOn = false;

  @override
  void initState() {
    super.initState();
    _name.text = AuthService.instance.currentUser?.name ?? '';
    _loadBiometric();
  }

  Future<void> _loadBiometric() async {
    final auth = AuthService.instance;
    final supported = await auth.biometricSupported();
    final account = await auth.biometricAccount();
    if (!mounted) return;
    setState(() {
      _biometricSupported = supported;
      _biometricOn = account != null &&
          account == auth.currentUser?.name.trim().toLowerCase();
    });
  }

  Future<void> _toggleBiometric(bool enabled) async {
    try {
      final ok = await AuthService.instance.setBiometric(enabled);
      if (!mounted) return;
      if (ok) setState(() => _biometricOn = enabled);
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  /// Google accounts have no password to type: their saved sign-in is used.
  Future<String> _currentSecret() async => AuthService.instance.isGoogleAccount
      ? await AuthService.instance.currentPassword() ?? ''
      : _currentPassword.text;

  @override
  void dispose() {
    _name.dispose();
    _currentPassword.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await AuthService.instance.updateProfile(
        currentPassword: await _currentSecret(),
        name: _name.text,
        newPassword: _newPassword.text,
      );
      _currentPassword.clear();
      _newPassword.clear();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Profile updated')));
      }
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteAccount() async {
    if (_saving) return;
    final confirmed = await confirmDialog(
      context,
      title: 'Delete account',
      message:
          'This permanently deletes your account. The forms you submitted stay with your team, without your name. This cannot be undone.',
      confirmLabel: 'Delete account',
    );
    if (!confirmed || !mounted) return;
    final password = await _currentSecret();
    if (password.isEmpty) {
      _showError(StateError('Enter your current password before deleting.'));
      return;
    }
    setState(() => _saving = true);
    try {
      final waiting = await AuthService.instance.sendWaitingForms();
      if (!mounted) return;
      if (waiting > 0) {
        final anyway = await confirmDialog(
          context,
          title: 'Forms not sent yet',
          message: '$waiting of your forms could not be sent and will be lost. '
              'Delete the account anyway?',
          confirmLabel: 'Delete account',
        );
        if (!anyway) return;
      }
      await AuthService.instance.deleteAccount(password: password);
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (error) {
      if (mounted) _showError(error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showError(Object error) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TopBar(
        title: const Text('Profile'),
        actions: const [HomeButton()],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          DataRepository.instance,
          PitScoutingService.instance,
          AuthService.instance,
        ]),
        builder: (context, _) {
          final current = AuthService.instance.currentUser;
          if (current == null) return const SizedBox.shrink();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ElysiumCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: Theme.of(context).colorScheme.onSurface,
                      child: Text(
                        current.name.isEmpty
                            ? '?'
                            : current.name.characters.first.toUpperCase(),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.surface,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      current.name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${LocaleService.instance.text(current.role)} • '
                      '${current.isFtc ? 'FTC ' : ''}${current.teamNumber} — '
                      '${current.teamName}',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const SectionTitle('Account details'),
              const SizedBox(height: 8),
              TextField(
                inputFormatters: const [EnglishOnly()],
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                    labelText: LocaleService.instance.text('Name')),
              ),
              if (!AuthService.instance.isGoogleAccount) ...[
                const SizedBox(height: 10),
                TextField(
                  controller: _currentPassword,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: LocaleService.instance.text('Current password'),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: _newPassword,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: LocaleService.instance
                      .text('New password (leave blank to keep current)'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: _saving ? null : _saveProfile,
                  child: Text(_saving ? 'Saving...' : 'Save changes'),
                ),
              ),
              const SizedBox(height: 18),
              const SectionTitle('Sign-in'),
              if (_biometricSupported)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: const Icon(Icons.fingerprint_rounded),
                  title: const Text('Sign in with fingerprint or face'),
                  subtitle: const Text(
                    'Uses the fingerprint or face already saved on this device.',
                  ),
                  value: _biometricOn,
                  onChanged: _toggleBiometric,
                ),
              if (AuthService.googleSignInAvailable &&
                  !AuthService.instance.isGoogleAccount) ...[
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      await AuthService.instance.linkGoogle();
                    } catch (error) {
                      if (context.mounted) _showError(error);
                    }
                  },
                  icon: const Icon(Icons.account_circle_rounded),
                  label: const Text('Link my Google account'),
                ),
              ],
              ValueListenableBuilder<String?>(
                valueListenable: AuthService.instance.googleMessage,
                builder: (context, message, _) => message == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          message,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.primary),
                        ),
                      ),
              ),
              if (!_biometricSupported && !AuthService.googleSignInAvailable)
                Text(
                  'Nothing to set up on this device.',
                  style: TextStyle(color: Elysium.mutedOf(context)),
                ),
              const NotificationSettings(),
              const SizedBox(height: 18),
              const SectionTitle('App version'),
              const SizedBox(height: 6),
              const AppVersionCard(),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: () async {
                  await AuthService.instance.logout();
                  if (context.mounted) {
                    Navigator.of(context).popUntil((route) => route.isFirst);
                  }
                },
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Log out'),
              ),
              // FTC has no forms yet (V2.0).
              if (!current.isFtc) ...[
                const SizedBox(height: 22),
                const SectionTitle('Your submitted forms'),
                const SizedBox(height: 8),
                ..._scoutingForms(current.id),
                ..._superForms(current.id),
                ..._pitForms(current.id),
                if (_submittedCount(current.id) == 0)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Text('No forms submitted yet.'),
                  ),
              ],
              const SizedBox(height: 24),
              TextButton.icon(
                onPressed: _saving ? null : _deleteAccount,
                icon: const Icon(Icons.delete_forever, color: Elysium.danger),
                label: const Text(
                  'Delete account',
                  style: TextStyle(color: Elysium.danger),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  int _submittedCount(String userId) =>
      DataRepository.instance.scouting
          .where((entry) => entry.scouterId == userId)
          .length +
      DataRepository.instance.superScouting
          .where((entry) => entry.scouterId == userId)
          .length +
      PitScoutingService.instance.entries
          .where((entry) => entry.scouterId == userId)
          .length;

  List<Widget> _scoutingForms(String userId) => DataRepository.instance.scouting
      .where((entry) => entry.scouterId == userId)
      .map(
        (entry) => _formTile(
          '${fullMatchTitle(entry.matchLevel, entry.matchSet, entry.matchNum)}'
          ' • Team ${entry.teamNum}',
          entry.scouterName,
          entry.competition,
          entry.createdAt,
          () => openSubmittedForm(context, match: entry),
        ),
      )
      .toList();

  List<Widget> _superForms(String userId) =>
      DataRepository.instance.superScouting
          .where((entry) => entry.scouterId == userId)
          .map(
            (entry) => _formTile(
              'Super Scouting • Team ${entry.teamNum}',
              entry.scouterName,
              entry.competition,
              entry.createdAt,
              () => openSubmittedForm(context, superEntry: entry),
            ),
          )
          .toList();

  List<Widget> _pitForms(String userId) => PitScoutingService.instance.entries
      .where((entry) => entry.scouterId == userId)
      .map(
        (entry) => _formTile(
          'Pit Scouting • Team ${entry.teamNum}',
          entry.scouterName,
          entry.competition,
          entry.createdAt,
          () => openSubmittedForm(context, pit: entry),
        ),
      )
      .toList();

  Widget _formTile(String title, String name, String event, String createdAt,
      VoidCallback onTap) {
    return ElysiumCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledByLine(name),
            Text([
              MySubmissionsList.eventName(event),
              MySubmissionsList.when(createdAt),
            ].where((s) => s.isNotEmpty).inLine()),
          ],
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}
