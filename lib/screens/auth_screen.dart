import 'package:flutter/material.dart' hide Text;
import '../models/user_model.dart';
import '../services/auth_service.dart';
import '../services/app_settings_service.dart';
import '../services/locale_service.dart';
import '../services/tba_service.dart';
import '../theme/elysium_theme.dart';
import '../models/team_model.dart';
import '../widgets/team_picker.dart';
import '../widgets/localized_text.dart';

enum _AuthView { splitChoice, loginForm, teamSelect, roleSelect, signUpForm }

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  _AuthView _view = _AuthView.splitChoice;
  String _role = UserRole.scouter;
  List<TbaTeam> _israeliTeams = [];
  TbaTeam? _selectedTeam;
  bool _loadingTeams = false;
  bool _manualTeamEntry = false;
  bool _resolvingManualTeam = false;
  String _teamQuery = '';

  final _name = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _manualTeamNumber = TextEditingController();
  final _manualTeamName = TextEditingController();
  bool _loading = false;
  bool _showPassword = false;
  String? _error;

  /// Display name of the account that can sign in with fingerprint / face.
  String? _biometricName;

  @override
  void initState() {
    super.initState();
    AuthService.instance.biometricAccountName().then((name) {
      if (mounted) setState(() => _biometricName = name);
    });
  }

  Future<void> _biometricLogin() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await AuthService.instance.loginWithBiometric();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _google() async {
    setState(() => _error = null);
    try {
      await AuthService.instance.loginWithGoogle();
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    _code.dispose();
    _manualTeamNumber.dispose();
    _manualTeamName.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_view == _AuthView.loginForm) {
        await AuthService.instance
            .login(name: _name.text, password: _password.text);
      } else {
        await AuthService.instance.signUp(
          name: _name.text,
          password: _password.text,
          role: _role,
          roleAccessCode: _code.text,
          teamNumber: _selectedTeam!.number,
          teamName: _selectedTeam!.name,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _go(_AuthView v) => setState(() {
        _error = null;
        _view = v;
      });

  Future<void> _openRegistration() async {
    setState(() {
      _loadingTeams = true;
      _error = null;
      _selectedTeam = null;
      _manualTeamEntry = false;
      _manualTeamNumber.clear();
      _manualTeamName.clear();
      _teamQuery = '';
      _view = _AuthView.teamSelect;
    });
    try {
      final teams = await TbaService.instance.israeliTeams(year: 2027);
      if (mounted) setState(() => _israeliTeams = teams);
    } catch (e) {
      final cached = await TbaService.instance.cachedIsraeliTeams(year: 2027);
      if (mounted) {
        setState(() {
          _israeliTeams = cached;
          _error = cached.isEmpty
              ? 'Could not load the 2027 Israeli team list. '
                  '${e.toString().replaceFirst('Bad state: ', '')}'
              : null;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingTeams = false);
    }
  }

  Future<void> _selectManualTeam() async {
    final number = int.tryParse(_manualTeamNumber.text.trim());
    if (number == null || number <= 0) {
      setState(() => _error = 'Enter a valid team number.');
      return;
    }

    setState(() {
      _resolvingManualTeam = true;
      _error = null;
    });
    try {
      var name = _manualTeamName.text.trim();
      if (name.isEmpty) {
        final listed = _israeliTeams.where((team) => team.number == number);
        if (listed.isNotEmpty) {
          name = listed.first.name;
        } else {
          final team = await TbaService.instance.teamByNumber(number);
          name = team.name;
        }
      }
      if (!mounted) return;
      if (name.isEmpty || name == 'Team $number') {
        setState(() {
          _error = 'Team name could not be found. Please enter it manually.';
        });
        return;
      }
      setState(() {
        _selectedTeam = TbaTeam(
          number: number,
          name: name,
          logoUrl: 'https://www.thebluealliance.com/avatar/2027/frc$number.png',
        );
        _error = null;
        _view = _AuthView.roleSelect;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _resolvingManualTeam = false);
    }
  }

  /// Where the back button / system back gesture leads from the current step.
  void _back() {
    if (_view == _AuthView.signUpForm) {
      _go(_AuthView.roleSelect);
    } else if (_view == _AuthView.roleSelect && _selectedTeam != null) {
      _go(_AuthView.teamSelect);
    } else {
      _go(_AuthView.splitChoice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final atRoot = _view == _AuthView.splitChoice;
    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _back();
      },
      child: Scaffold(
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          layoutBuilder: _expandLayout,
          child: atRoot
              ? _welcome()
              : Column(
                  key: const ValueKey('steps'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _compactHeader(),
                    Expanded(
                      child: SafeArea(
                        top: false,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: SizedBox.expand(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 240),
                                layoutBuilder: _expandLayout,
                                child: _current(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  static Widget _expandLayout(Widget? current, List<Widget> previous) => Stack(
        fit: StackFit.expand,
        children: [...previous, if (current != null) current],
      );

  bool get _dark => Theme.of(context).brightness == Brightness.dark;

  List<Color> get _brandColors => _dark
      ? const [Elysium.primaryDark, Elysium.navy]
      : const [Elysium.primary, Elysium.primaryDark];

  /// Theme toggle + language switch, white for the blue brand surfaces.
  Widget _headerActions() {
    final settings = AppSettingsService.instance;
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: Colors.white),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: LocaleService.instance.text(settings.isDarkMode
                ? 'Switch to light mode'
                : 'Switch to dark mode'),
            onPressed: () async {
              await settings.setDarkMode(!settings.isDarkMode);
            },
            icon: Icon(
              settings.isDarkMode
                  ? Icons.light_mode_rounded
                  : Icons.dark_mode_rounded,
            ),
          ),
          const LocaleSwitchButton(),
        ],
      ),
    );
  }

  /// Welcome screen: brand hero with the full logo, then the two actions.
  Widget _welcome() {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const ValueKey('split'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _brandColors,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 0),
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: _headerActions(),
                    ),
                  ),
                  // The logo sits in its own region so switching language
                  // (different tagline length) never moves it.
                  Expanded(
                    flex: 5,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: LayoutBuilder(
                        builder: (context, box) => Align(
                          alignment: Alignment.bottomCenter,
                          child: ElysiumFullLogo(
                            height: box.maxHeight.clamp(0, 150).toDouble(),
                            onDark: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Expanded(
                    flex: 4,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(32, 16, 32, 16),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.topCenter,
                          child: SizedBox(
                            width: 300,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'SCOUTING SYSTEM',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 3,
                                    fontSize: 13,
                                  ),
                                ),
                                SizedBox(height: 12),
                                Text(
                                  'Match scouting, strategy and analytics in one place',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    height: 1.4,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: SafeArea(
              top: false,
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 56,
                          child: ElevatedButton.icon(
                            onPressed: () => _go(_AuthView.loginForm),
                            icon: const Icon(Icons.login_rounded),
                            label: const Text(
                              'Log In',
                              style: TextStyle(fontSize: 16),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 56,
                          child: OutlinedButton.icon(
                            onPressed: _openRegistration,
                            icon: const Icon(Icons.person_add_alt_1_rounded),
                            label: const Text(
                              'Create account',
                              style: TextStyle(fontSize: 16),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Slim brand bar for the sub-steps: back, small logo, theme + language.
  Widget _compactHeader() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _brandColors,
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              const SizedBox(width: 4),
              IconButton(
                tooltip: LocaleService.instance.text('Back'),
                onPressed: _back,
                color: Colors.white,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 2),
              const Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ElysiumLogo(size: 32, onDark: true),
                  ),
                ),
              ),
              _headerActions(),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }

  Widget _current() {
    switch (_view) {
      case _AuthView.splitChoice:
        // The welcome screen is built by [_welcome]; never shown here.
        return const SizedBox.shrink(key: ValueKey('split'));
      case _AuthView.roleSelect:
        return _roleSelect();
      case _AuthView.teamSelect:
        return _teamSelect();
      case _AuthView.loginForm:
        return _credentials(false);
      case _AuthView.signUpForm:
        return _credentials(true);
    }
  }

  /// Step title (+ optional subtitle and sign-up progress).
  Widget _heading(String title, {String? subtitle, int? step}) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (step != null) ...[
          _StepProgress(step: step, total: 3),
          const SizedBox(height: 14),
        ],
        Text(
          title,
          style: TextStyle(
            fontSize: 26,
            height: 1.15,
            fontWeight: FontWeight.w900,
            color: scheme.onSurface,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: TextStyle(fontSize: 14.5, color: _mutedColor(context)),
          ),
        ],
      ],
    );
  }

  Widget _errorBox(String message) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Elysium.danger.fade(0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Elysium.danger.fade(0.4)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline_rounded,
                color: Elysium.danger, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Elysium.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _teamLogo(TbaTeam team, double size) => TeamLogo(
        team: TeamInfo.fromTba(
          number: team.number,
          name: team.name,
          logoUrl: team.logoUrl,
        ),
        size: size,
      );

  Widget _teamSelect() {
    final query = _teamQuery.trim().toLowerCase();
    final filtered = _israeliTeams
        .where((team) =>
            query.isEmpty ||
            team.number.toString().contains(query) ||
            team.name.toLowerCase().contains(query))
        .toList();
    final scheme = Theme.of(context).colorScheme;

    return Column(
      key: const ValueKey('teams'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _heading(
                'Choose your team',
                subtitle: 'Israeli FRC teams — 2027 season',
                step: 1,
              ),
              if (!_manualTeamEntry) ...[
                const SizedBox(height: 16),
                TextField(
                  onChanged: (value) => setState(() => _teamQuery = value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText:
                        LocaleService.instance.text('Search team number or name'),
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                _errorBox(_error!),
              ],
              if (_loadingTeams) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                ),
              ],
            ],
          ),
        ),
        if (_manualTeamEntry)
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _manualTeamNumber,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: LocaleService.instance.text('Team number'),
                      hintText: 'e.g. 1937',
                      prefixIcon: const Icon(Icons.tag_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _manualTeamName,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) =>
                        _resolvingManualTeam ? null : _selectManualTeam(),
                    decoration: InputDecoration(
                      labelText:
                          LocaleService.instance.text('Team name (optional)'),
                      hintText: 'e.g. Elysium',
                      prefixIcon: const Icon(Icons.groups_rounded),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      onPressed:
                          _resolvingManualTeam ? null : _selectManualTeam,
                      icon: _resolvingManualTeam
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.arrow_forward_rounded),
                      label: Text(
                        _resolvingManualTeam
                            ? 'Looking up team...'
                            : 'Continue with this team',
                        style: const TextStyle(fontSize: 16),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 48,
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _manualTeamEntry = false;
                        _error = null;
                      }),
                      icon: const Icon(Icons.list_rounded),
                      label: const Text('Back to team list'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (!_manualTeamEntry) ...[
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _loadingTeams
                            ? 'Loading teams...'
                            : 'No teams found. Try again later.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _mutedColor(context)),
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final team = filtered[index];
                      return Material(
                        color: scheme.surface,
                        clipBehavior: Clip.antiAlias,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: scheme.outline),
                        ),
                        child: ListTile(
                          contentPadding:
                              const EdgeInsetsDirectional.fromSTEB(12, 4, 8, 4),
                          leading: _teamLogo(team, 44),
                          title: Text(
                            '${team.number}',
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                          subtitle: Text(
                            team.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Icon(Icons.chevron_right_rounded,
                              color: _mutedColor(context)),
                          onTap: () {
                            setState(() {
                              _selectedTeam = team;
                              _error = null;
                              _view = _AuthView.roleSelect;
                            });
                          },
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: () => setState(() {
                  _manualTeamEntry = true;
                  _error = null;
                }),
                icon: const Icon(Icons.edit_outlined),
                label: const Text(
                  'Enter team manually',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Rounded "chip" with the chosen team (logo, number and name).
  Widget _teamSummary({VoidCallback? onChange}) {
    final team = _selectedTeam!;
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsetsDirectional.fromSTEB(
          10, 8, onChange == null ? 14 : 4, 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outline),
      ),
      child: Row(
        children: [
          _teamLogo(team, 36),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${team.number} - ${team.name}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          if (onChange != null)
            TextButton(onPressed: onChange, child: const Text('Change')),
        ],
      ),
    );
  }

  Widget _roleSelect() {
    void pick(String role) => setState(() {
          _role = role;
          _code.clear();
          _error = null;
          _view = _AuthView.signUpForm;
        });

    Widget card(String role, String subtitle, IconData icon) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _RoleCard(
            title: role,
            subtitle: subtitle,
            icon: icon,
            color: Elysium.roleColor(role),
            onTap: () => pick(role),
          ),
        );

    return ListView(
      key: const ValueKey('roles'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      children: [
        _heading('What is your role?', step: 2),
        if (_selectedTeam != null) ...[
          const SizedBox(height: 14),
          _teamSummary(),
        ],
        const SizedBox(height: 20),
        card(UserRole.scouter, 'Live match data collection (access code)',
            Icons.analytics_outlined),
        card(UserRole.strategy, 'Super scouting & analytics (access code)',
            Icons.insights_rounded),
        card(UserRole.leader, 'Scout rankings & moderation (access code)',
            Icons.shield_outlined),
      ],
    );
  }

  Widget _credentials(bool isSignUp) {
    // Every role needs its team's code (Scouters too, since V1.2).
    final needsCode = isSignUp;
    final quickSignIn = !isSignUp &&
        (_biometricName != null || AuthService.googleSignInAvailable);
    final muted = _mutedColor(context);
    return SingleChildScrollView(
      key: ValueKey(isSignUp ? 'signup' : 'login'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            isSignUp ? 'Create $_role Account' : 'Welcome Back',
            subtitle:
                isSignUp ? null : 'Enter your name and password to continue',
            step: isSignUp ? 3 : null,
          ),
          if (isSignUp) ...[
            const SizedBox(height: 14),
            _RoleBadge(role: _role, onChange: () => _go(_AuthView.roleSelect)),
            if (_selectedTeam != null) ...[
              const SizedBox(height: 8),
              _teamSummary(onChange: _openRegistration),
            ],
          ],
          const SizedBox(height: 22),
          TextField(
            controller: _name,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.username],
            decoration: InputDecoration(
              labelText: LocaleService.instance.text('Name'),
              prefixIcon: const Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _password,
            obscureText: !_showPassword,
            textInputAction:
                needsCode ? TextInputAction.next : TextInputAction.done,
            autofillHints: [
              isSignUp ? AutofillHints.newPassword : AutofillHints.password,
            ],
            decoration: InputDecoration(
              labelText: LocaleService.instance.text('Password'),
              helperText: isSignUp
                  ? LocaleService.instance
                      .text('At least 5 characters, no spaces')
                  : null,
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: LocaleService.instance.text(
                  _showPassword ? 'Hide password' : 'Show password',
                ),
                onPressed: () => setState(() => _showPassword = !_showPassword),
                icon: Icon(
                  _showPassword
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                ),
              ),
            ),
            onSubmitted: (_) => _loading ? null : _submit(),
          ),
          if (needsCode) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _code,
              decoration: InputDecoration(
                labelText: LocaleService.instance.text('$_role access code'),
                helperText: LocaleService.instance
                    .text('Ask your team lead for the code for this team'),
                prefixIcon: const Icon(Icons.vpn_key_outlined),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            _errorBox(_error!),
          ],
          const SizedBox(height: 22),
          SizedBox(
            height: 56,
            child: ElevatedButton(
              onPressed: _loading ? null : _submit,
              child: _loading
                  ? SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : Text(isSignUp ? 'Complete Sign Up' : 'Log In',
                      style: const TextStyle(fontSize: 16)),
            ),
          ),
          if (quickSignIn) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('or', style: TextStyle(color: muted)),
                ),
                const Expanded(child: Divider()),
              ],
            ),
          ],
          if (!isSignUp && _biometricName != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: _loading ? null : _biometricLogin,
                icon: const Icon(Icons.fingerprint_rounded),
                label: Text('Sign in as $_biometricName'),
              ),
            ),
          ],
          // Google is for signing in to an account that already
          // linked it (Profile); new accounts use a name and password.
          if (!isSignUp && AuthService.googleSignInAvailable) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: _loading ? null : _google,
                icon: const Icon(Icons.account_circle_rounded),
                label: const Text('Continue with Google'),
              ),
            ),
          ],
          ValueListenableBuilder<String?>(
            valueListenable: AuthService.instance.googleMessage,
            builder: (context, message, _) => message == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      message,
                      style: const TextStyle(
                        color: Elysium.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

Color _mutedColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFB4C4D9)
        : Elysium.muted;

/// Role accent, lifted in dark mode so the navy Leader color stays visible.
Color _roleAccent(BuildContext context, String role) {
  final color = Elysium.roleColor(role);
  final dark = Theme.of(context).brightness == Brightness.dark;
  return dark && color == Elysium.navy ? const Color(0xFF8DBEFF) : color;
}

/// Small segmented progress for the three sign-up steps.
class _StepProgress extends StatelessWidget {
  final int step;
  final int total;

  const _StepProgress({required this.step, required this.total});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= total; i++) ...[
          if (i > 1) const SizedBox(width: 6),
          AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            width: i == step ? 28 : 14,
            height: 6,
            decoration: BoxDecoration(
              color: i <= step ? scheme.primary : scheme.outline,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ],
      ],
    );
  }
}

/// Tappable role option: tinted icon circle, title, description, chevron.
class _RoleCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _RoleCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = _roleAccent(context, title);
    final muted = _mutedColor(context);
    return Material(
      color: scheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outline),
      ),
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 80),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 10, 14),
            child: Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: accent.fade(dark ? 0.22 : 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: accent, size: 26),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right_rounded, color: muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The chosen role on the sign-up form, with a shortcut to change it.
class _RoleBadge extends StatelessWidget {
  final String role;
  final VoidCallback onChange;

  const _RoleBadge({required this.role, required this.onChange});

  @override
  Widget build(BuildContext context) {
    final accent = _roleAccent(context, role);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 6, 4, 6),
      decoration: BoxDecoration(
        color: accent.fade(dark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.fade(0.4)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.fade(dark ? 0.24 : 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.badge_outlined, color: accent, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Role: $role',
              style: TextStyle(fontWeight: FontWeight.w800, color: accent),
            ),
          ),
          TextButton(onPressed: onChange, child: const Text('Change')),
        ],
      ),
    );
  }
}
