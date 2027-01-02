import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/services.dart';

import '../models/form_file.dart';
import '../models/team_model.dart';
import '../models/user_model.dart';
import '../services/english_only.dart';
import '../services/auth_service.dart';
import '../services/blob_store.dart';
import '../services/current_event.dart';
import '../services/form_library.dart';
import '../services/team_rpc.dart';
import '../services/form_settings_service.dart';
import '../services/loaded_form.dart';
import '../services/locale_service.dart';
import '../services/match_timer.dart';
import '../services/network_service.dart';
import '../screens/scouter_home_screen.dart';
import '../theme/elysium_theme.dart';
import 'entry_detail_dialog.dart';
import 'form_blocks.dart';
import 'localized_text.dart';
import 'match_form.dart';
import 'question_editor.dart';
import 'question_form.dart';
import 'scout_hub.dart' show FormComingSoon;

/// The form editor on a page of its own.
class FormEditorPage extends StatelessWidget {
  const FormEditorPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: TopBar(title: const Text('Scouting forms')),
        body: const SafeArea(child: FormEditor()),
      );
}

/// Changing the scouting forms (V2.3). An admin edits the form of every team
/// and publishes it; every Leader adds questions for their own team and
/// leaves out those that may be left out. Changes stay on this device until
/// they are published.
class FormEditor extends StatefulWidget {
  const FormEditor({super.key});

  @override
  State<FormEditor> createState() => _FormEditorState();
}

class _FormEditorState extends State<FormEditor> {
  FormKind _kind = FormKind.match;
  late bool _everyTeam = NetworkService.instance.isAdmin;
  late int _season =
      FormLibrary.seasonOf(CurrentEvent.instance.competition?.id ?? '');

  /// The form as it is edited now. null: loading, or none for this season.
  FormFile? _draft;
  bool _loading = true;
  bool _publishing = false;

  bool get _isLeader =>
      AuthService.instance.currentUser?.role == UserRole.leader;
  int get _myTeam => AuthService.instance.currentUser?.teamNumber ?? 0;
  int get _team => _everyTeam ? 0 : _myTeam;

  /// The FRC match form of 2026 has pages of its own: only a team's own
  /// questions can be added to it.
  bool get _isFixed =>
      !isFtcAccount && _kind == FormKind.match && _season == 2026;
  String get _saveKey => 'form_edit_${_kind.id}_${_season}_$_team';

  /// The published form (null: none for this season yet).
  FormFile? get _inUse {
    final file = FormLibrary.instance.newest(_kind, _season, team: _team);
    return file?.season == _season ? file : null;
  }

  bool get _changed {
    final draft = _draft;
    if (draft == null) return false;
    final now = _inUse;
    return now == null
        ? draft.questions.isNotEmpty
        : draft.copyWith(version: now.version).encode() != now.encode();
  }

  @override
  void initState() {
    super.initState();
    FormLibrary.instance.addListener(_refresh);
    FormSettingsService.instance.addListener(_refresh);
    NetworkService.instance.addListener(_onAdmin);
    unawaited(NetworkService.instance.refreshAdmin());
    unawaited(FormSettingsService.instance.load());
    unawaited(FormLibrary.instance.refresh());
    _open();
  }

  @override
  void dispose() {
    FormLibrary.instance.removeListener(_refresh);
    FormSettingsService.instance.removeListener(_refresh);
    NetworkService.instance.removeListener(_onAdmin);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      // A newer version arrived and nothing was changed here.
      final draft = _draft, now = _inUse;
      if (!_loading &&
          now != null &&
          !(_everyTeam && _isFixed) &&
          (draft == null || draft.version < now.version) &&
          _saved == null) {
        _draft = now;
      }
    });
  }

  /// The first answer of the server may say that this account is an admin.
  void _onAdmin() {
    if (!mounted) return;
    final admin = NetworkService.instance.isAdmin;
    // An admin who is not a Leader has no questions of a team to edit.
    if (_everyTeam ? !admin : admin && !_isLeader) {
      _everyTeam = admin;
      _open();
    }
    setState(() {});
  }

  /// The unpublished changes of this form on this device.
  String? _saved;

  Future<void> _open() async {
    final key = _saveKey;
    setState(() {
      _loading = true;
      _draft = null;
      _saved = null;
    });
    String? raw;
    try {
      raw = await BlobStore.instance.read(key);
    } catch (_) {}
    if (!mounted || key != _saveKey) return;
    final saved = raw == null || raw.isEmpty ? null : FormFile.tryDecode(raw);
    setState(() {
      _loading = false;
      _saved = saved == null ? null : raw;
      _draft = _everyTeam && _isFixed
          ? null
          : saved ??
              _inUse ??
              (_everyTeam
                  ? null
                  : FormFile(
                      season: _season,
                      kind: _kind,
                      team: _myTeam,
                      version: 0,
                      questions: const [],
                    ));
    });
  }

  void _update(FormFile draft) {
    setState(() {
      _draft = draft;
      _saved = _changed ? draft.encode() : null;
    });
    final key = _saveKey, text = _saved;
    unawaited(() async {
      try {
        if (text == null) {
          await BlobStore.instance.delete(key);
        } else {
          await BlobStore.instance.write(key, text);
        }
      } catch (_) {}
    }());
  }

  // ------------------------------------------------------------- questions

  /// The own questions of a team belong to the shared form of the season.
  List<FormQuestion> get _sharedQuestions =>
      FormLibrary.instance.newest(_kind, _season)?.questions ?? const [];

  Future<void> _edit(FormQuestion q, {bool isNew = false}) async {
    final draft = _draft!;
    final at = draft.questions.indexWhere((x) => x.key == q.key);
    final earlier = [
      if (!_everyTeam) ..._sharedQuestions,
      ...at < 0 ? draft.questions : draft.questions.take(at),
    ];
    final edit = await Navigator.of(context).push(
      MaterialPageRoute<QuestionEdit>(
        builder: (_) => QuestionEditorPage(
          question: q,
          isNew: isNew,
          form: _kind,
          ownTeam: !_everyTeam,
          earlier: earlier,
        ),
      ),
    );
    if (edit == null || !mounted) return;
    final next = [..._draft!.questions];
    final changed = edit.question;
    if (changed == null) {
      next.removeWhere((x) => x.key == q.key);
      // Questions that waited for its answer are asked always.
      for (final (i, x) in next.indexed) {
        if (x.when?.key == q.key) next[i] = x.copyWith(when: () => null);
      }
    } else if (at < 0) {
      next.add(changed);
    } else {
      next[at] = changed;
    }
    _update(_draft!.copyWith(questions: _byStage(next)));
  }

  /// In the order of the match; inside a stage as they were.
  static List<FormQuestion> _byStage(List<FormQuestion> questions) => [
        for (final stage in FormStage.values)
          for (final q in questions)
            if (q.stage == stage) q,
      ];

  Future<void> _add() async {
    final kind = await showModalBottomSheet<QuestionKind>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('What kind of question?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              for (final kind in QuestionKind.values)
                if (kind != QuestionKind.robot)
                  ListTile(
                    title: Text(kind.title),
                    subtitle: Text(kind.help),
                    onTap: () => Navigator.of(context).pop(kind),
                  ),
            ],
          ),
        ),
      ),
    );
    if (kind == null || !mounted) return;
    final live = _kind == FormKind.match &&
        (kind == QuestionKind.counter || kind == QuestionKind.yesNo);
    await _edit(
      FormQuestion(
        key: newQuestionKey(team: _team),
        kind: kind,
        stage: live
            ? FormStage.during
            : _kind == FormKind.match && kind == QuestionKind.field
                ? FormStage.before
                : FormStage.after,
        steps: const [1],
        lines: kind == QuestionKind.text ? 3 : 1,
        extra: !_everyTeam,
      ),
      isNew: true,
    );
  }

  /// The rows of the list: the questions, and for the match form the
  /// heading of each part.
  List<Object> _rows(FormFile draft) => [
        for (final stage
            in _kind == FormKind.match ? FormStage.values : const [null]) ...[
          if (stage != null && draft.questions.isNotEmpty) stage,
          for (final q in draft.questions)
            if (stage == null || q.stage == stage) q,
        ],
      ];

  void _move(List<Object> rows, int from, int to) {
    final next = [...rows];
    final moved = next.removeAt(from) as FormQuestion;
    // The first heading stays first.
    final at = to.clamp(_kind == FormKind.match ? 1 : 0, next.length);
    next.insert(at, moved);
    var stage = _kind == FormKind.match ? FormStage.before : FormStage.after;
    final questions = <FormQuestion>[];
    for (final row in next) {
      if (row is FormStage) {
        stage = row;
      } else if (row is FormQuestion) {
        questions.add(row.copyWith(
          stage: stage,
          period: stage == FormStage.during ? null : () => null,
        ));
      }
    }
    _update(_draft!.copyWith(questions: questions));
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  // ------------------------------------------------------ preview, publish

  /// The form as the scouts would get it.
  TeamForm? _asScoutsSee() {
    final library = FormLibrary.instance;
    final shared = _everyTeam ? _draft : library.newest(_kind, _season);
    if (shared == null) return null;
    return _everyTeam
        ? library.withOwnQuestions(shared)
        : library.withOwnQuestions(shared, own: _draft);
  }

  void _preview() {
    final form = _asScoutsSee();
    if (form == null) return;
    if (_isFixed) {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ScouterHomeScreen(preview: _draft),
      ));
      return;
    }
    final team = TeamInfo.unlisted(_myTeam);
    const event = CompetitionInfo(id: 'preview', name: '', teams: []);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) {
        void close() => Navigator.of(context).pop();
        const match = (level: 'qm', set: 1, number: 1);
        return Scaffold(
          // The arrow of the form itself goes back inside the form.
          appBar: TopBar(
            leading: const CloseButton(),
            title: const Text('Preview'),
          ),
          body: _kind == FormKind.match
              ? MatchForm(
                  competition: event,
                  team: team,
                  match: match,
                  red: false,
                  form: form,
                  preview: true,
                  onLeave: close,
                  onSubmitted: close,
                )
              : QuestionForm(
                  kind: _kind,
                  competition: event,
                  team: team,
                  match: _kind == FormKind.pit ? null : match,
                  form: form,
                  preview: true,
                  onLeave: close,
                  onSubmit: (_, __) async {
                    close();
                    return true;
                  },
                ),
        );
      },
    ));
  }

  /// What has to be fixed before publishing.
  List<String> _problems(FormFile draft) {
    final t = LocaleService.instance.text;
    final keys = {
      for (final q in [
        if (!_everyTeam) ..._sharedQuestions,
        ...draft.questions,
      ])
        q.key,
    };
    return [
      if (_everyTeam && draft.questions.isEmpty)
        t('The form has no questions.'),
      for (final q in draft.questions) ...[
        if (questionProblem(q) case final problem?)
          '${q.title.isEmpty ? t(q.kind.title) : q.title}: ${t(problem)}',
        if (q.when != null && !keys.contains(q.when!.key))
          '${q.title}: ${t('It waits for a question that is not in the form.')}',
      ],
    ];
  }

  Future<void> _showProblems(String title, List<String> problems) =>
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final p in problems)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: m.Text(p),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );

  Future<void> _publish() async {
    final draft = _draft!, before = _inUse;
    final problems = _problems(draft);
    if (problems.isNotEmpty) {
      return _showProblems('Something is missing', problems);
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
            _everyTeam ? 'Publish to every team?' : 'Publish to your team?'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final line in _changes(before, draft))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: m.Text(line),
                ),
              const SizedBox(height: 6),
              Text(
                'Scouts get it the next time their app is online. Forms that '
                'were already sent stay as they are.',
                style: TextStyle(color: Elysium.mutedOf(context)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Publish'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _publishing = true);
    final key = _saveKey;
    try {
      final file =
          await FormLibrary.instance.publish(draft, ownTeam: !_everyTeam);
      await BlobStore.instance.delete(key);
      if (!mounted) return;
      setState(() {
        if (key == _saveKey) {
          _saved = null;
          _draft = file;
        }
      });
      _say(_everyTeam ? 'Published to every team.' : 'Published to your team.');
    } catch (e) {
      if (mounted) _say(FormLibrary.describe(e));
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  /// "Added: Balls passed", for the last look before publishing.
  static List<String> _changes(FormFile? before, FormFile after) {
    final t = LocaleService.instance.text;
    String names(Iterable<FormQuestion> list) =>
        list.map((q) => q.title).join(', ');
    final old = {
      for (final q in before?.questions ?? <FormQuestion>[]) q.key: q
    };
    final now = {for (final q in after.questions) q.key: q};
    String text(FormQuestion q) => '${q.toJson()}';
    final added = after.questions.where((q) => !old.containsKey(q.key));
    final removed = old.values.where((q) => !now.containsKey(q.key));
    final changed = after.questions
        .where((q) => old[q.key] != null && text(old[q.key]!) != text(q));
    return [
      if (added.isNotEmpty) '${t('Added')}: ${names(added)}',
      if (changed.isNotEmpty) '${t('Changed')}: ${names(changed)}',
      if (removed.isNotEmpty) '${t('Removed')}: ${names(removed)}',
      if (added.isEmpty && changed.isEmpty && removed.isEmpty)
        t('Only the order or the game changed.'),
    ];
  }

  Future<void> _discard() async {
    final discard = await confirmDialog(
      context,
      title: 'Discard your changes?',
      message: 'The form goes back to the published version.',
      confirmLabel: 'Discard',
    );
    if (!discard || !mounted) return;
    try {
      await BlobStore.instance.delete(_saveKey);
    } catch (_) {}
    if (mounted) await _open();
  }

  /// V3.2: the form of a new game, from a file made on a computer. It is a
  /// draft like any other until it is published.
  Future<void> _load() async {
    final key = _saveKey;
    final String text;
    try {
      final file = await openFile(acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Forms',
          extensions: ['txt', 'json'],
          mimeTypes: ['text/plain', 'application/json'],
          uniformTypeIdentifiers: ['public.plain-text', 'public.json'],
        ),
      ]);
      if (file == null) return;
      text = await file.readAsString();
    } catch (_) {
      if (mounted) _say('This file cannot be read.');
      return;
    }
    if (!mounted || key != _saveKey) return;
    final (form, problems) = loadedForm(text, kind: _kind, season: _season);
    if (form == null) return _showProblems('Fix the file first', problems);
    if (_changed) {
      final replace = await confirmDialog(
        context,
        title: 'Replace your changes?',
        message: 'You have changes that are not published yet. The file takes '
            'their place.',
        confirmLabel: 'Replace',
      );
      if (!replace || !mounted || key != _saveKey) return;
    }
    // Version 1 belongs to the form that comes with a later app.
    _update(form.copyWith(version: _inUse?.version ?? 1));
  }

  // ---------------------------------------------------------------- the page

  /// FTC's Super Scouting and Pit Scouting have no questions yet.
  bool get _soon => isFtcAccount && _kind != FormKind.match;

  @override
  Widget build(BuildContext context) {
    final admin = NetworkService.instance.isAdmin;
    return Column(children: [
      TextTabs<FormKind>(
        tabs: const [
          (FormKind.match, 'Match'),
          (FormKind.superScouting, 'Super'),
          (FormKind.pit, 'Pit'),
        ],
        selected: _kind,
        onSelected: (kind) {
          if (kind == _kind) return;
          _kind = kind;
          _open();
        },
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) => _loading
              ? const Center(child: CircularProgressIndicator())
              : _soon
                  ? FormComingSoon(_kind)
                  : _list(context, admin, box.maxWidth),
        ),
      ),
      if (!_loading && !_soon && _draft != null)
        FormBottomBar(children: [
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _asScoutsSee() == null ? null : _preview,
                child: const Text('Preview'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: _changed && !_publishing ? _publish : null,
                child: Text(_publishing ? 'Publishing...' : 'Publish'),
              ),
            ),
          ]),
        ]),
    ]);
  }

  Widget _list(BuildContext context, bool admin, double width) {
    final draft = _draft;
    final padding = formPadding(width);
    final header = _header(context, admin);
    if (draft == null) {
      return ListView(padding: padding, children: [header, _noForm(context)]);
    }
    final rows = _rows(draft);
    return ReorderableListView.builder(
      padding: padding,
      buildDefaultDragHandles: false,
      header: header,
      footer: _footer(context),
      itemCount: rows.length,
      onReorderItem: (from, to) => _move(rows, from, to),
      itemBuilder: (context, i) => switch (rows[i]) {
        final FormStage stage => Padding(
            key: ValueKey('stage-${stage.name}'),
            padding: const EdgeInsets.only(top: 18, bottom: 4),
            child: Text(
              stage.title,
              style: TextStyle(
                color: Elysium.mutedOf(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        final FormQuestion q => _questionRow(context, q, i),
        _ => SizedBox.shrink(key: ValueKey(i)),
      },
    );
  }

  Widget _header(BuildContext context, bool admin) {
    final t = LocaleService.instance.text;
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final now = _inUse, draft = _draft;
    final published = now == null || now.publishedAt.isEmpty
        ? null
        : [
            '${t('Version')} \u2066${now.version}\u2069',
            if (now.publishedBy.isNotEmpty) now.publishedBy,
            '\u2066${FilledByBanner.formatTime(now.publishedAt)}\u2069',
          ].inLine();
    final seasons = {
      // A form of FTC is called by the year its season starts in.
      for (final year in CompetitionRepository.seasons)
        isFtcAccount ? year - 1 : year,
      // Until the new game has a form, the last one is still in use.
      if (FormLibrary.instance.newest(_kind, CompetitionRepository.seasons.last)
          case final used?)
        used.season,
      _season,
    }.toList()
      ..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (admin && _isLeader) ...[
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: true, label: Text('Every team')),
              ButtonSegment(value: false, label: Text('Only our team')),
            ],
            selected: {_everyTeam},
            onSelectionChanged: (v) {
              _everyTeam = v.first;
              _open();
            },
          ),
          const SizedBox(height: 12),
        ],
        Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _everyTeam
                      ? 'Every team gets these questions.'
                      : 'Questions only your team gets.',
                  style: muted,
                ),
                if (published != null) m.Text(published, style: muted),
              ],
            ),
          ),
          if (seasons.length > 1)
            DropdownButton<int>(
              value: _season,
              items: [
                for (final year in seasons)
                  DropdownMenuItem(value: year, child: m.Text('$year')),
              ],
              onChanged: (year) {
                if (year == null || year == _season) return;
                _season = year;
                _open();
              },
            ),
        ]),
        if (_changed)
          Row(children: [
            const Expanded(
              child: Text('Your changes are not published yet.',
                  style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            TextButton(onPressed: _discard, child: const Text('Discard')),
          ]),
        if (_changed && now != null && (draft?.version ?? 0) < now.version)
          Text(
            'Someone published a newer version since you started. Discard '
            'your changes to see it.',
            style: TextStyle(color: Elysium.warning),
          ),
        if (_everyTeam && !_isFixed)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('Load from file'),
            ),
          ),
        if (_everyTeam && _kind == FormKind.match && draft != null)
          _gameRow(context, draft),
      ],
    );
  }

  /// The name of the game and the length of its match.
  Widget _gameRow(BuildContext context, FormFile draft) {
    final time = draft.timing;
    String clock(int seconds) => MatchTimer.format(Duration(seconds: seconds));
    return InkWell(
      onTap: () => _editGame(draft),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                m.Text(
                  draft.game.isEmpty ? '${draft.season}' : draft.game,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                m.Text(
                  '${LocaleService.instance.text('AUTO')} '
                  '\u2066${clock(time.auto)}\u2069 · '
                  '${LocaleService.instance.text('Teleop')} '
                  '\u2066${clock(time.teleop)}\u2069',
                  style: TextStyle(color: Elysium.mutedOf(context)),
                ),
              ],
            ),
          ),
          Icon(Icons.edit_outlined, color: Elysium.mutedOf(context), size: 20),
        ]),
      ),
    );
  }

  Future<void> _editGame(FormFile draft) async {
    final name = TextEditingController(text: draft.game);
    final time = draft.timing;
    final fields = [
      ('AUTO (seconds)', TextEditingController(text: '${time.auto}')),
      (
        'Pause after it (seconds)',
        TextEditingController(text: '${time.pause}')
      ),
      ('Teleop (seconds)', TextEditingController(text: '${time.teleop}')),
      (
        'Endgame, the last part of it (seconds)',
        TextEditingController(text: '${time.endgame}')
      ),
    ];
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('The game'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              inputFormatters: const [EnglishOnly()],
              controller: name,
              decoration: InputDecoration(
                labelText: LocaleService.instance.text('Name of the game'),
              ),
            ),
            for (final (label, controller) in fields)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(3),
                  ],
                  decoration: InputDecoration(
                    labelText: LocaleService.instance.text(label),
                  ),
                ),
              ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Done'),
          ),
        ],
      ),
    );
    if (save == true && mounted) {
      int seconds(int i, int old) => int.tryParse(fields[i].$2.text) ?? old;
      final teleop = seconds(2, time.teleop);
      _update(_draft!.copyWith(
        game: name.text.trim(),
        timing: FormTiming(
          auto: seconds(0, time.auto),
          pause: seconds(1, time.pause),
          teleop: teleop,
          endgame: seconds(3, time.endgame).clamp(0, teleop),
        ),
      ));
    }
    Future<void>.delayed(const Duration(seconds: 1), () {
      name.dispose();
      for (final (_, controller) in fields) {
        controller.dispose();
      }
    });
  }

  /// A season without a form: start one.
  Widget _noForm(BuildContext context) {
    if (_isFixed) {
      return const Padding(
        padding: EdgeInsets.only(top: 24),
        child: Text(
          'The FRC match form of 2026 is the same for every team. Each team '
          'can add its own questions to it.',
        ),
      );
    }
    final last = FormLibrary.instance.newest(_kind, _season);
    FormFile start(List<FormQuestion> questions) => FormFile(
          season: _season,
          kind: _kind,
          // Version 1 of a season belongs to the form that comes with a
          // later version of the app.
          version: 1,
          timing: last?.timing ?? const FormTiming(),
          questions: questions,
        );
    final t = LocaleService.instance.text;
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Column(children: [
        m.Text(
          t('No form for {year} yet').replaceAll('{year}', '$_season'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        if (last != null) ...[
          const SizedBox(height: 6),
          m.Text(
            t('Until you publish one, scouts get the form of {year}.')
                .replaceAll('{year}', '${last.season}'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Elysium.mutedOf(context)),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () => _update(start(last.questions)),
            child: m.Text(t('Start from the form of {year}')
                .replaceAll('{year}', '${last.season}')),
          ),
        ],
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () {
            setState(() => _draft = start(const []));
          },
          child: const Text('Start an empty form'),
        ),
      ]),
    );
  }

  String _describe(FormQuestion q) {
    final t = LocaleService.instance.text;
    return [
      t(q.kind.title),
      if (q.split) t('AUTO and Teleop apart'),
      if (q.period != null) t(q.period == autoPeriod ? 'AUTO' : 'Teleop'),
      if (q.when != null) t('Follow-up question'),
      if (q.data) t('On the Data page'),
    ].inLine();
  }

  Widget _questionRow(BuildContext context, FormQuestion q, int index) =>
      Container(
        key: ValueKey('question-${q.key}'),
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Material(
          color: Colors.transparent,
          child: ListTile(
            contentPadding: EdgeInsetsDirectional.zero,
            onTap: () => _edit(q),
            title: Text(q.title.isEmpty ? q.kind.title : q.title),
            subtitle: m.Text(_describe(q),
                style: TextStyle(color: Elysium.mutedOf(context))),
            trailing: ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(Icons.drag_handle_rounded,
                    color: Elysium.mutedOf(context)),
              ),
            ),
          ),
        ),
      );

  Widget _footer(BuildContext context) {
    final muted = TextStyle(color: Elysium.mutedOf(context));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: (_draft?.questions.length ?? 0) >= 80 ? null : _add,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add a question'),
          ),
        ),
        if (!_everyTeam && _sharedQuestions.isNotEmpty) ...[
          const SizedBox(height: 22),
          const Text('Questions of every team',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          Text(
            'Those with a blue * are the same for everyone.',
            style: muted,
          ),
          const SizedBox(height: 6),
          if (_isFixed)
            for (final item in FormCatalog.match)
              _switchRow(context, item.label, item.key, locked: item.core)
          else
            for (final q in _sharedQuestions)
              _switchRow(context, q.title, '${_kind.id}.${q.key}',
                  // Leaving questions out is not in FTC yet.
                  locked: isFtcAccount || !q.optional),
        ],
      ],
    );
  }

  Widget _switchRow(BuildContext context, String title, String key,
      {required bool locked}) {
    final shown = locked || FormSettingsService.instance.shows(key);
    return Container(
      decoration: BoxDecoration(
        border:
            Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: ListTile(
        contentPadding: EdgeInsetsDirectional.zero,
        title: m.Text.rich(TextSpan(
          text: LocaleService.instance.text(title),
          style: shown ? null : TextStyle(color: Elysium.mutedOf(context)),
          children: [
            if (locked)
              TextSpan(
                text: '*',
                style: TextStyle(
                  // Blue in FTC too, as the text above says.
                  color: Theme.of(context).brightness == Brightness.dark
                      ? Elysium.darkPrimary
                      : Elysium.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        )),
        trailing: locked
            ? null
            : Switch(
                value: shown,
                onChanged: (ask) => _askOrNot(key, ask),
              ),
      ),
    );
  }

  Future<void> _askOrNot(String key, bool ask) async {
    final next = {...FormSettingsService.instance.hidden};
    ask ? next.remove(key) : next.add(key);
    try {
      await FormSettingsService.instance.save(next);
    } catch (_) {
      if (mounted) _say('Could not save. Try again.');
    }
  }
}
