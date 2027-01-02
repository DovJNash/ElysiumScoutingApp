import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../services/account_names.dart';
import '../services/auth_service.dart';
import '../services/english_only.dart';
import '../services/locale_service.dart';
import '../services/network_service.dart';
import '../theme/elysium_theme.dart';
import 'app_back.dart';
import 'localized_text.dart';
import 'password_codes_page.dart' show accountLine;

/// Around the home of a signed-in account (V3.2): asks for an English name
/// when it has a Hebrew one, once per start, and says so when an admin
/// changed the name.
class EnglishNamePrompt extends StatefulWidget {
  final Widget child;
  const EnglishNamePrompt({super.key, required this.child});

  /// The accounts that were asked in this run.
  static final Set<String> _asked = {};

  @visibleForTesting
  static void debugReset() => _asked.clear();

  @override
  State<EnglishNamePrompt> createState() => _EnglishNamePromptState();
}

class _EnglishNamePromptState extends State<EnglishNamePrompt> {
  bool _checked = false;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    AuthService.instance.newName.addListener(_next);
    FormFocus.instance.addListener(_next);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await AuthService.instance.refreshName();
      _checked = true;
      await _next();
    });
  }

  @override
  void dispose() {
    AuthService.instance.newName.removeListener(_next);
    FormFocus.instance.removeListener(_next);
    super.dispose();
  }

  /// Never in the middle of a form.
  Future<void> _next() async {
    if (!mounted || !_checked || _open || FormFocus.instance.active) return;
    final auth = AuthService.instance;
    final changed = auth.newName.value;
    final user = auth.currentUser;
    if (user == null) return;
    _open = true;
    if (changed != null) {
      await _tell(changed);
      auth.newName.value = null;
    } else if (!isEnglish(user.name) && EnglishNamePrompt._asked.add(user.id)) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const EnglishNamePage(),
      ));
    }
    _open = false;
  }

  Future<void> _tell(String name) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Your name was changed'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('From now on, log in with this name:'),
              const SizedBox(height: 8),
              material.Text(
                name,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Somebody with a Hebrew name writes an English one. It can be closed.
class EnglishNamePage extends StatefulWidget {
  const EnglishNamePage({super.key});

  @override
  State<EnglishNamePage> createState() => _EnglishNamePageState();
}

class _EnglishNamePageState extends State<EnglishNamePage> {
  final _name = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await AuthService.instance.renameMe(_name.text);
      navigator.pop();
      messenger.showSnackBar(
        const SnackBar(content: Text('Your new name is saved.')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: const TopBar(title: Text('Your name in English')),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'The app writes names in English letters now. Your password '
                  'stays the same. Next time, log in with the new name.',
                  style:
                      TextStyle(color: Elysium.mutedOf(context), height: 1.4),
                ),
                const SizedBox(height: 20),
                TextField(
                  inputFormatters: const [EnglishOnly()],
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(
                    labelText:
                        LocaleService.instance.text('Name in English letters'),
                  ),
                  onSubmitted: (_) => _save(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
                const SizedBox(height: 22),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Saving...' : 'Save'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Admin tools: the accounts that still have a Hebrew name, and the switch
/// for English names only, which works when there are none.
class AccountNamesPage extends StatefulWidget {
  const AccountNamesPage({super.key});

  @override
  State<AccountNamesPage> createState() => _AccountNamesPageState();
}

class _AccountNamesPageState extends State<AccountNamesPage> {
  List<AccountInfo>? _hebrew;
  bool _english = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final all = await AccountNames.instance.all();
      final english = await AuthService.instance.englishNamesOnly();
      if (!mounted) return;
      setState(() {
        _hebrew = [
          for (final a in all)
            if (!isEnglish(a.name)) a,
        ];
        _english = english;
      });
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    }
  }

  Future<void> _rename(AccountInfo account) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _RenameDialog(account: account),
    );
    if (changed == true && mounted) await _load();
  }

  Future<void> _switch(bool on) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final now = await AccountNames.instance.setEnglishOnly(on);
      if (mounted) setState(() => _english = now);
    } catch (e) {
      if (mounted) setState(() => _error = NetworkService.messageOf(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context), height: 1.4);
    final hebrew = _hebrew;
    return Scaffold(
      appBar: const TopBar(title: Text('Names in English')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: 12),
          ],
          if (hebrew == null && _error == null)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (hebrew != null) ...[
            Text(
              hebrew.isEmpty
                  ? 'All names are in English letters.'
                  : 'These accounts still have a name that is not in English '
                      'letters. Tap one to change it, and tell the person the '
                      'new name.',
              style: muted,
            ),
            const SizedBox(height: 8),
            for (final a in hebrew)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: material.Text(a.name),
                subtitle:
                    material.Text(accountLine(a) ?? a.program.toUpperCase()),
                onTap: () => _rename(a),
              ),
            const Divider(height: 32),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('English names only'),
              subtitle: Text(
                hebrew.isEmpty
                    ? 'New accounts need an English name, and nobody can log '
                        'in with a Hebrew one.'
                    : 'Change all the names above first.',
              ),
              value: _english,
              onChanged:
                  _busy || (hebrew.isNotEmpty && !_english) ? null : _switch,
            ),
          ],
        ],
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  final AccountInfo account;
  const _RenameDialog({required this.account});

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  final _name = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AccountNames.instance.rename(widget.account, _name.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = NetworkService.messageOf(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    return AlertDialog(
      title: material.Text('\u2068${widget.account.name}\u2069'),
      content: TextField(
        inputFormatters: const [EnglishOnly()],
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          labelText: t('Name in English letters'),
          errorText: _error == null ? null : t(_error!),
          errorMaxLines: 3,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving...' : 'Save'),
        ),
      ],
    );
  }
}
