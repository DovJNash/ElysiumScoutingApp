import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import '../models/user_model.dart';
import '../services/english_only.dart';
import '../services/auth_service.dart';
import '../services/ftc_logo_service.dart';
import '../services/app_settings_service.dart';
import '../services/locale_service.dart';
import '../services/tba_service.dart';
import '../services/ftc_data_service.dart';
import '../theme/elysium_theme.dart';
import '../models/team_model.dart';
import '../widgets/forgot_password_page.dart';
import '../widgets/ftc_team_badge.dart';
import '../widgets/team_picker.dart';
import '../widgets/team_request_page.dart';
import '../widgets/localized_text.dart';

enum _AuthView {
  splitChoice,
  loginForm,
  programSelect,
  teamSelect,
  roleSelect,
  signUpForm,
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  _AuthView _view = _AuthView.splitChoice;
  String _role = UserRole.scouter;

  /// FRC or FTC, picked in the first sign-up step (V2.0).
  String _program = Program.frc;
  bool get _ftc => _program == Program.ftc;

  /// "Sign up with Google" was picked in the first step (V3.2): no password,
  /// and Google opens at the end.
  bool _withGoogle = false;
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
    AuthService.instance.googleMessage.addListener(_openFailedSignUp);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openFailedSignUp());
  }

  /// A sign-up with Google failed: back to its form. On the website the app
  /// started again in between; elsewhere the form is still open.
  void _openFailedSignUp() {
    if (!mounted) return;
    final form = AuthService.instance.takeFailedGoogleSignUp();
    if (form == null || _view == _AuthView.signUpForm) return;
    setState(() {
      _withGoogle = true;
      _program = form.program;
      _role = form.role;
      _name.text = form.name;
      _selectedTeam = TbaTeam(
        number: form.teamNumber,
        name: form.teamName,
        logoUrl: _ftc ? '' : _avatarUrl(form.teamNumber),
      );
      _error = null;
      _view = _AuthView.signUpForm;
    });
  }

  static String _avatarUrl(int team) =>
      'https://www.thebluealliance.com/avatar/2027/frc$team.png';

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

  Future<void> _google({bool signUp = false}) async {
    setState(() => _error = null);
    try {
      final auth = AuthService.instance;
      if (signUp) {
        await auth.signUpWithGoogle(
          GoogleSignUp(
            program: _program,
            role: _role,
            name: _name.text,
            teamNumber: _selectedTeam!.number,
            teamName: _selectedTeam!.name,
          ),
          _code.text,
        );
      } else {
        await auth.loginWithGoogle();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  @override
  void dispose() {
    AuthService.instance.googleMessage.removeListener(_openFailedSignUp);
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
          program: _program,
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

  Future<void> _forgotPassword() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ForgotPasswordPage(name: _name.text.trim()),
      ),
    );
    if (changed != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Your new password is set.')),
    );
  }

  void _go(_AuthView v) {
    AuthService.instance.googleMessage.value = null;
    setState(() {
      _error = null;
      _view = v;
    });
  }

  void _pickProgram(String program) {
    _program = program;
    program == Program.ftc ? _openFtcRegistration() : _openRegistration();
  }

  /// Step "Choose your team" for FTC: the Israeli FTC teams (FIRST's list).
  Future<void> _openFtcRegistration() async {
    setState(() {
      _loadingTeams = true;
      _error = null;
      _selectedTeam = null;
      _israeliTeams = [];
      _manualTeamEntry = false;
      _manualTeamNumber.clear();
      _manualTeamName.clear();
      _teamQuery = '';
      _view = _AuthView.teamSelect;
    });
    unawaited(FtcLogoService.instance.refresh());
    try {
      final teams = await FtcDataService.instance.israeliTeams();
      if (mounted) {
        setState(() => _israeliTeams = [
              for (final t in teams)
                TbaTeam(number: t.number, name: t.name, country: t.city),
            ]);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Could not load the Israeli FTC team list. You can '
              'enter your team number instead.';
        });
      }
    } finally {
      if (mounted) setState(() => _loadingTeams = false);
    }
  }

  Future<void> _openRegistration() async {
    setState(() {
      _israeliTeams = [];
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
    if (_ftc) {
      // FTC: the name typed, else FTCScout's, else just the number (a team that
      // is not on FTCScout can still sign up).
      var name = _manualTeamName.text.trim();
      if (name.isEmpty) {
        final listed = _israeliTeams.where((team) => team.number == number);
        name = listed.isNotEmpty
            ? listed.first.name
            : (await FtcDataService.instance.teamByNumber(number))?.name ??
                'Team $number';
      }
      if (!mounted) return;
      setState(() {
        _selectedTeam = TbaTeam(number: number, name: name);
        _resolvingManualTeam = false;
        _view = _AuthView.roleSelect;
      });
      return;
    }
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
          logoUrl: _avatarUrl(number),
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
    } else if (_view == _AuthView.teamSelect) {
      _go(_AuthView.programSelect);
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

  /// Theme toggle + language switch.
  Widget _headerActions({bool onBar = false}) {
    final settings = AppSettingsService.instance;
    return IconButtonTheme(
      data: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor:
              onBar ? Colors.white : Theme.of(context).colorScheme.onSurface,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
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

  /// Welcome screen: the team logo, one line about the app, two buttons.
  Widget _welcome() {
    final scheme = Theme.of(context).colorScheme;
    final muted = _mutedColor(context);
    return ColoredBox(
      key: const ValueKey('split'),
      color: scheme.surface,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _headerActions(),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: LayoutBuilder(
                      // The logo sits at a fixed height from the top and the
                      // text grows downward, so switching language never
                      // moves the logo.
                      builder: (context, box) => SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(height: box.maxHeight * 0.16),
                            ElysiumFullLogo(
                              height: (box.maxHeight * 0.32)
                                  .clamp(60, 130)
                                  .toDouble(),
                            ),
                            const SizedBox(height: 28),
                            Text(
                              'Elysium Scouting',
                              style: TextStyle(
                                fontSize: 28,
                                height: 1.1,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                                color: scheme.onSurface,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Made by team 1937 for FRC and FTC teams in Israel.',
                              style: TextStyle(
                                fontSize: 15.5,
                                height: 1.4,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _googleMessage(const EdgeInsets.only(bottom: 14)),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton(
                          onPressed: () => _go(_AuthView.loginForm),
                          child: const Text('Log In'),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 52,
                        child: OutlinedButton(
                          onPressed: () {
                            _withGoogle = false;
                            _go(_AuthView.programSelect);
                          },
                          child: const Text('Create account'),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '${LocaleService.instance.text('Version')} '
                        '\u2066${Elysium.version}\u2069',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Slim bar for the sub-steps: back, small logo, theme + language. The same
  /// for FRC and FTC, and in both languages (V3.2).
  Widget _compactHeader() {
    return Container(
      color: Elysium.primary,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Directionality(
            textDirection: TextDirection.ltr,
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
                    alignment: Alignment.centerLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ElysiumLogo(size: 30, onDark: true),
                    ),
                  ),
                ),
                _headerActions(onBar: true),
                const SizedBox(width: 4),
              ],
            ),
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
      case _AuthView.programSelect:
        return _programSelect();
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
          _StepProgress(step: step, total: 4),
          const SizedBox(height: 6),
        ],
        Text(
          title,
          style: TextStyle(
            fontSize: 26,
            height: 1.15,
            fontWeight: FontWeight.w700,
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
          borderRadius: BorderRadius.circular(4),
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

  /// First sign-up step (V2.0): FRC or FTC. An account stays in its program.
  Widget _programSelect() {
    Widget option(String program, String title, Widget logo, Color color) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _ProgramCard(
            title: title,
            logo: logo,
            color: color,
            onTap: () => _pickProgram(program),
          ),
        );
    return ListView(
      key: const ValueKey('programs'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      children: [
        _heading('FRC or FTC?', step: 1),
        const SizedBox(height: 20),
        option(Program.frc, 'FRC', const ElysiumLogo(size: 30, wordmark: false),
            Elysium.primary),
        option(Program.ftc, 'FTC', const FtcLogo(size: 30), Elysium.ftcOrange),
        Text(
          "Your account stays in the program you choose. You can't change "
          'it later.',
          style: TextStyle(fontSize: 13, color: _mutedColor(context)),
        ),
        if (AuthService.googleSignInAvailable) ...[
          const SizedBox(height: 18),
          _orLine(),
          const SizedBox(height: 12),
          if (_withGoogle) ...[
            const Text(
              'Choose your program, team and role. Google opens at the end.',
              textAlign: TextAlign.center,
            ),
            TextButton(
              onPressed: () => setState(() => _withGoogle = false),
              child: const Text('Use a password instead'),
            ),
          ] else
            _googleButton(
              'Sign up with Google',
              () => setState(() => _withGoogle = true),
            ),
        ],
      ],
    );
  }

  Widget _orLine() => Row(
        children: [
          const Expanded(child: Divider()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text('or', style: TextStyle(color: _mutedColor(context))),
          ),
          const Expanded(child: Divider()),
        ],
      );

  Widget _googleButton(String label, VoidCallback onPressed) => SizedBox(
        height: 52,
        child: OutlinedButton.icon(
          onPressed: _loading ? null : onPressed,
          icon: const Icon(Icons.account_circle_rounded),
          label: Text(label),
        ),
      );

  Widget _teamLogo(TbaTeam team, double size) => _ftc
      ? FtcTeamBadge(teamNumber: team.number, size: size)
      : TeamLogo(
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
                subtitle: _ftc
                    ? 'Israeli FTC teams — 2026/27 season'
                    : 'Israeli FRC teams — 2027 season',
                step: 2,
              ),
              if (!_manualTeamEntry) ...[
                const SizedBox(height: 16),
                TextField(
                  inputFormatters: const [EnglishOnly()],
                  onChanged: (value) => setState(() => _teamQuery = value),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintMaxLines: 3,
                    hintText: LocaleService.instance
                        .text('Search team number or name'),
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
                      hintMaxLines: 3,
                      hintText: _ftc ? 'e.g. 13452' : 'e.g. 1937',
                      prefixIcon: const Icon(Icons.tag_rounded),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    inputFormatters: const [EnglishOnly()],
                    controller: _manualTeamName,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) =>
                        _resolvingManualTeam ? null : _selectManualTeam(),
                    decoration: InputDecoration(
                      labelText:
                          LocaleService.instance.text('Team name (optional)'),
                      hintMaxLines: 3,
                      hintText: _ftc ? 'e.g. BTJ' : 'e.g. Elysium',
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
                    padding: const EdgeInsets.fromLTRB(8, 10, 8, 14),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) =>
                        const Divider(indent: 68, endIndent: 12),
                    itemBuilder: (context, index) {
                      final team = filtered[index];
                      return Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          contentPadding:
                              const EdgeInsetsDirectional.fromSTEB(12, 2, 8, 2),
                          leading: _teamLogo(team, 40),
                          title: Text(
                            '${team.number}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            team.name,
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
      padding:
          EdgeInsetsDirectional.fromSTEB(10, 8, onChange == null ? 14 : 4, 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(Elysium.radius),
        border: Border.all(color: scheme.outline),
      ),
      child: Row(
        children: [
          _teamLogo(team, 36),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${team.number} · ${team.name}',
              style: const TextStyle(fontWeight: FontWeight.w600),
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
        _heading('What is your role?', step: 3),
        if (_selectedTeam != null) ...[
          const SizedBox(height: 14),
          _teamSummary(),
        ],
        const SizedBox(height: 20),
        card(UserRole.scouter, 'You fill in a form for each match you watch.',
            Icons.edit_note_rounded),
        card(
            UserRole.strategy,
            _ftc
                ? 'Team data and alliance picks.'
                : 'Super scouting, team data and alliance picks.',
            Icons.insights_rounded),
        card(
            UserRole.leader,
            _ftc
                ? "Runs the team's scouting and gives out the access codes."
                : 'Runs the scouting: assignments, codes and rankings.',
            Icons.shield_outlined),
        Text(
          'Every role needs the access code your team lead gives you.',
          style: TextStyle(fontSize: 13, color: _mutedColor(context)),
        ),
        if (!_ftc) ...[
          const SizedBox(height: 8),
          _teamRequestLink(),
        ],
      ],
    );
  }

  /// FRC (V2.2.1 beta): add a team that is not on the app yet.
  Widget _teamRequestLink() => Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TeamRequestPage(
              teamNumber: _selectedTeam?.number,
              teamName: _selectedTeam?.name,
            ),
          )),
          child: const Text('Team not on the app yet? Ask to add it'),
        ),
      );

  /// How the last Google step ended (nothing when it went well).
  Widget _googleMessage(EdgeInsets padding) => ValueListenableBuilder<String?>(
        valueListenable: AuthService.instance.googleMessage,
        builder: (context, message, _) => message == null
            ? const SizedBox.shrink()
            : Padding(
                padding: padding,
                child: Text(
                  message,
                  style: const TextStyle(
                    color: Elysium.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
      );

  /// The sign-up failed because the team has no codes on the app yet.
  bool get _teamNotSetUp {
    final error = _error ?? '';
    return error.contains('has not configured') ||
        error.contains('has not set a Scouter') ||
        error.contains(LocaleService.instance.text(
            'This team has not configured Strategy/Leader registration codes')) ||
        error.contains(LocaleService.instance.text(
            'This team has not set a Scouter access code yet. Ask your team Leader'));
  }

  Widget _credentials(bool isSignUp) {
    // Every role needs its team's code (Scouters too, since V1.2).
    final needsCode = isSignUp;
    // Google was picked in the first step: only the code and the name.
    final withGoogle = isSignUp && _withGoogle;
    final google = !isSignUp && AuthService.googleSignInAvailable;
    final quickSignIn = google || (!isSignUp && _biometricName != null);
    final code = TextField(
      controller: _code,
      textInputAction: withGoogle ? TextInputAction.next : TextInputAction.done,
      decoration: InputDecoration(
        labelText: LocaleService.instance.text('$_role access code'),
        helperText: LocaleService.instance
            .text('Ask your team lead for the code for this team'),
        prefixIcon: const Icon(Icons.vpn_key_outlined),
      ),
    );
    return SingleChildScrollView(
      key: ValueKey(isSignUp ? 'signup' : 'login'),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            isSignUp ? 'Create $_role Account' : 'Log in',
            subtitle: isSignUp
                ? null
                : 'Use the name and password you signed up with.',
            step: isSignUp ? 4 : null,
          ),
          if (isSignUp) ...[
            const SizedBox(height: 14),
            _RoleBadge(role: _role, onChange: () => _go(_AuthView.roleSelect)),
            if (_selectedTeam != null) ...[
              const SizedBox(height: 8),
              _teamSummary(
                onChange: _ftc ? _openFtcRegistration : _openRegistration,
              ),
            ],
          ],
          const SizedBox(height: 22),
          if (withGoogle) ...[code, const SizedBox(height: 14)],
          TextField(
            // A Hebrew name from before still logs in.
            inputFormatters: [if (isSignUp) const EnglishOnly()],
            controller: _name,
            textInputAction:
                withGoogle ? TextInputAction.done : TextInputAction.next,
            autofillHints: const [AutofillHints.username],
            decoration: InputDecoration(
              labelText: LocaleService.instance.text('Name'),
              prefixIcon: const Icon(Icons.person_outline_rounded),
            ),
          ),
          if (!withGoogle) ...[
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
                  onPressed: () =>
                      setState(() => _showPassword = !_showPassword),
                  icon: Icon(
                    _showPassword
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_rounded,
                  ),
                ),
              ),
              onSubmitted: (_) => _loading ? null : _submit(),
            ),
          ],
          if (needsCode && !withGoogle) ...[const SizedBox(height: 14), code],
          if (_error != null) ...[
            const SizedBox(height: 14),
            _errorBox(_error!),
            if (isSignUp && !_ftc && _teamNotSetUp) _teamRequestLink(),
          ],
          const SizedBox(height: 22),
          SizedBox(
            height: 56,
            child: ElevatedButton(
              onPressed: _loading
                  ? null
                  : withGoogle
                      ? () => _google(signUp: true)
                      : _submit,
              child: _loading
                  ? SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : Text(
                      withGoogle
                          ? 'Sign up with Google'
                          : isSignUp
                              ? 'Complete Sign Up'
                              : 'Log In',
                      style: const TextStyle(fontSize: 16),
                    ),
            ),
          ),
          if (!isSignUp) ...[
            const SizedBox(height: 6),
            Center(
              child: TextButton(
                onPressed: _loading ? null : _forgotPassword,
                child: const Text('Forgot your password?'),
              ),
            ),
          ],
          if (quickSignIn) ...[
            const SizedBox(height: 18),
            _orLine(),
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
          if (google) ...[
            const SizedBox(height: 12),
            _googleButton('Continue with Google', _google),
          ],
          _googleMessage(const EdgeInsets.only(top: 12)),
        ],
      ),
    );
  }
}

Color _mutedColor(BuildContext context) => Elysium.mutedOf(context);

/// FRC or FTC option of the first sign-up step.
class _ProgramCard extends StatelessWidget {
  final String title;
  final Widget logo;
  final Color color;
  final VoidCallback onTap;

  const _ProgramCard({
    required this.title,
    required this.logo,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: scheme.outline),
      ),
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 76),
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 10, 12),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: color, width: 4),
            ),
          ),
          child: Row(
            children: [
              material.Text(
                title,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const Spacer(),
              logo,
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: _mutedColor(context)),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Step 1 of 3" above the sign-up step titles.
class _StepProgress extends StatelessWidget {
  final int step;
  final int total;

  const _StepProgress({required this.step, required this.total});

  @override
  Widget build(BuildContext context) => Text(
        'Step $step of $total',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: _mutedColor(context),
        ),
      );
}

/// Tappable role option: icon, title, description, chevron.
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
    final accent =
        dark && color == Elysium.navy ? Elysium.darkPrimarySoft : color;
    final muted = _mutedColor(context);
    return Material(
      color: scheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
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
                Icon(icon, color: accent, size: 26),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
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
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 4),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(Elysium.radius),
        border: Border.all(color: scheme.outline),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Role: $role',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
          ),
          TextButton(onPressed: onChange, child: const Text('Change')),
        ],
      ),
    );
  }
}
