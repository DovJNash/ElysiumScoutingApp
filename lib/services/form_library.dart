import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/filled_form.dart';
import '../models/form_file.dart';
import '../models/old_forms.dart';
import '../models/scouting_entry.dart';
import 'auth_service.dart';
import 'blob_store.dart';
import 'current_event.dart';
import 'form_settings_service.dart';
import 'ftc_data_service.dart';
import 'team_rpc.dart';

/// The form a scout fills in at an event: the shared form of the game
/// without the questions the team left out, and the team's own questions.
class TeamForm {
  final FormFile shared;
  final FormFile? extra;
  final List<FormQuestion> questions;

  /// False when the version it was filled in with is not on this device yet
  /// and the newest one is shown instead.
  final bool exact;

  /// Questions of [shared] that are not shown any more. Their answers stay in
  /// a sent form that is edited.
  final Set<String> hidden;

  const TeamForm(
    this.shared,
    this.extra,
    this.questions, {
    this.exact = true,
    this.hidden = const {},
  });

  /// The same questions as one form file.
  FormFile get all => shared.copyWith(questions: questions);

  FormQuestion? question(String key) =>
      questions.where((q) => q.key == key).firstOrNull;

  /// A follow-up question is asked only after its answer ("What broke?").
  bool isAsked(FormQuestion q, FormAnswers answers, [int depth = 0]) =>
      q.split && q.autoWhen != null
          ? _passes(q.autoWhen, answers, depth) ||
              _passes(q.when, answers, depth)
          : _passes(q.when, answers, depth);

  /// The same for one period: a split counter can depend on another question
  /// in Autonomous than in Teleop.
  bool isAskedIn(FormQuestion q, FormAnswers answers, String period) =>
      _passes(period == autoPeriod ? q.autoWhen ?? q.when : q.when, answers, 0);

  bool _passes(FormCondition? when, FormAnswers answers, int depth) {
    if (when == null || depth > 5) return true;
    final parent = question(when.key);
    // The question before it was left out: ask only when it needs no "yes".
    if (parent == null) return when.not != null;
    return isAsked(parent, answers, depth + 1) && when.matches(answers);
  }

  List<FormQuestion> asked(FormAnswers answers) => [
        for (final q in questions)
          if (isAsked(q, answers)) q,
      ];

  /// The answers as they are sent: answers to questions that are no longer
  /// asked are left out, and the team's own questions go apart.
  FilledForm fill(FormAnswers answers) {
    final shown = asked(answers);
    // Where a question was not asked in one period, nothing was counted.
    // Where it was asked in neither ("put nothing into a Flower"), that is
    // an answer too: 0.
    answers = answers.copy();
    for (final q in questions) {
      if (!q.split || q.autoWhen == null || !answers.has(q.key)) continue;
      for (final period in const [autoPeriod, teleopPeriod]) {
        if (!isAskedIn(q, answers, period)) answers.setCount(q.key, 0, period);
      }
      if (!shown.contains(q)) shown.add(q);
    }
    // "Parked in Autonomous?" is not asked for a robot that did not move:
    // that is a "No", or its share on the Data page would be too good.
    for (final q in questions) {
      if (q.kind != QuestionKind.yesNo || !q.data || q.when == null) continue;
      if (shown.contains(q) || !answers.has(q.when!.key)) continue;
      answers.set(q.key, false);
      shown.add(q);
    }
    // The same for a counter of one period: "put nothing into a Flower" is
    // a 0, or the average on the Data page would be too high.
    for (final q in questions) {
      if (q.kind != QuestionKind.counter || !q.data) continue;
      if (q.split || q.period == null || q.when == null) continue;
      if (shown.contains(q) || !answers.has(q.when!.key)) continue;
      answers.setCount(q.key, 0);
      shown.add(q);
    }
    String part(bool extra) {
      final keys = {
        for (final q in shown)
          if (q.extra == extra) q.key,
        if (!extra) ...hidden,
      };
      return FormAnswers(
        {
          for (final e in answers.values.entries)
            if (keys.contains(e.key) && answers.has(e.key)) e.key: e.value,
        },
        {...answers.unseen.where(keys.contains)},
      ).encode();
    }

    return FilledForm(
      formRef: shared.ref,
      answers: part(false),
      extraRef: extra?.ref ?? '',
      extraAnswers: extra == null ? '' : part(true),
    );
  }
}

/// The FRC match form of 2026 has pages of its own (V3: it is the one of
/// V2.2.5). Its questions are fixed; a team can add its own.
bool isFrc2026Match(FormFile form) =>
    form.program == 'frc' && form.season == 2026 && form.kind == FormKind.match;

/// Every form file this device knows: those that come with the app and the
/// published ones. Published versions never change, so they are downloaded
/// once and kept, and a submitted form can always be opened.
class FormLibrary extends ChangeNotifier {
  FormLibrary._();
  static final FormLibrary instance = FormLibrary._();

  /// The forms that come with the app. A changed form is a new file with the
  /// next version, and the old file stays: submitted forms open with it. The
  /// app cannot publish the shared FTC form, so its next number is free;
  /// published versions of the FRC forms start at 2.
  static const List<String> bundled = [
    'assets/forms/frc-2026-match.json',
    'assets/forms/frc-2026-super.json',
    'assets/forms/frc-2026-pit.json',
    'assets/forms/ftc-2026-match.json',
    'assets/forms/ftc-2026-match-v2.json',
  ];

  final Map<String, FormFile> _files = {};

  /// The published files as the server sent them.
  List<Map<String, dynamic>> _published = [];

  /// The team whose own questions are loaded (null: signed out), and
  /// whether it is an FTC team: the same number can be both.
  int? _team;
  bool _ftc = false;
  bool _opened = false;
  DateTime? _checkedAt;
  Future<void>? _checking;

  Future<void> initialize() async {
    for (final path in bundled) {
      try {
        _add(FormFile.tryDecode(await rootBundle.loadString(path)));
      } catch (e) {
        if (kDebugMode) debugPrint('Form file $path: $e');
      }
    }
    AuthService.instance.addListener(_onAccountChanged);
    await _openTeam();
    unawaited(refresh());
  }

  void _onAccountChanged() {
    if (!_isTeamNow) unawaited(refresh());
  }

  static int? _teamNow() {
    final user = AuthService.instance.currentUser;
    return user?.teamNumber;
  }

  void _add(FormFile? file) {
    if (file != null) _files[file.ref] = file;
  }

  bool get _isTeamNow => _teamNow() == _team && isFtcAccount == _ftc;

  static String _saveKey(int team) =>
      isFtcAccount ? 'forms_v1_ftc_$team' : 'forms_v1_$team';

  /// The saved files of the signed-in account's team.
  Future<void> _openTeam() async {
    final team = _teamNow(), ftc = isFtcAccount;
    if (_opened && _isTeamNow) return;
    List<Map<String, dynamic>> saved = [];
    if (team != null) {
      try {
        final raw = await BlobStore.instance.read(_saveKey(team));
        if (raw != null) {
          saved = [
            for (final row in json.decode(raw) as List)
              Map<String, dynamic>.from(row as Map),
          ];
        }
      } catch (_) {}
    }
    // Another account in the meantime.
    if (_teamNow() != team || isFtcAccount != ftc) return;
    for (final old in _published) {
      _files.remove(FormFile.fromJson(old)?.ref);
    }
    _team = team;
    _ftc = ftc;
    _opened = true;
    _published = saved;
    _checkedAt = null;
    for (final row in saved) {
      _add(FormFile.fromJson(row));
    }
    notifyListeners();
  }

  /// Asks the server for newer forms, unless it was asked less than
  /// [olderThan] ago. Offline the saved ones stay.
  Future<void> refresh({Duration olderThan = Duration.zero}) {
    final checked = _checkedAt;
    if (checked != null &&
        _isTeamNow &&
        DateTime.now().difference(checked) < olderThan) {
      return Future.value();
    }
    return _checking ??= _refresh().whenComplete(() => _checking = null);
  }

  Future<void> _refresh() async {
    await _openTeam();
    final team = _team;
    if (team == null) return;
    try {
      final account = await AuthService.instance.teamCredentials();
      if (account == null) return;
      while (true) {
        final last = _published.fold<int>(0, (m, row) {
          final id = (row['id'] as num?)?.toInt() ?? 0;
          return id > m ? id : m;
        });
        final result = await Supabase.instance.client.rpc(
          teamFunction('scouting_forms_get'),
          params: {
            'p_user_id': account.userId,
            'p_password': account.password,
            'p_after': last,
          },
        ).timeout(const Duration(seconds: 20));
        if (team != _team || !_isTeamNow) return;
        final rows = [
          for (final row in result as List)
            Map<String, dynamic>.from(row as Map),
        ];
        if (rows.isNotEmpty) {
          _published = [..._published, ...rows];
          for (final row in rows) {
            _add(FormFile.fromJson(row));
          }
          await BlobStore.instance
              .write(_saveKey(team), json.encode(_published));
          notifyListeners();
        }
        if (rows.length < 200) break;
      }
      _checkedAt = DateTime.now();
      await _savePictures();
    } catch (_) {
      // Offline, or a server without V2.3: keep what is on the device.
    }
  }

  // ------------------------------------------------------------- finding

  FormFile? byRef(String ref) => _files[ref];

  /// The newest form of [season], or of the last season before it that has
  /// one: a new season starts with the form of the old game.
  FormFile? newest(FormKind kind, int season, {int team = 0, String? program}) {
    final of = program ?? (isFtcAccount ? 'ftc' : 'frc');
    FormFile? best;
    for (final f in _files.values) {
      if (f.kind != kind || f.team != team || f.program != of) continue;
      if (f.season > season) continue;
      if (best == null ||
          f.season > best.season ||
          (f.season == best.season && f.version > best.version)) {
        best = f;
      }
    }
    return best;
  }

  /// The season of an event ("2026isios"). Competitions a Leader made have
  /// no year in their id: the season that is open.
  static int seasonOf(String competition) =>
      _yearIn(competition) ??
      CurrentEvent.instance.year - (isFtcAccount ? 1 : 0);

  /// The season [entry] counts for: the one of its event, or at a competition
  /// without a year in its id the one of the game it was filled in for.
  static int seasonOfEntry(ScoutingEntry entry) =>
      _yearIn(entry.competition) ?? entry.form.season;

  static int? _yearIn(String competition) {
    var year = CurrentEvent.yearOfKey(competition);
    // An FTC season is called by the year it starts in: "2627" is the game
    // of 2026.
    if (year != null && FtcDataService.isFtcEventKey(competition)) year--;
    return year != null && year >= 2020 && year <= 2100 ? year : null;
  }

  /// The team's own questions for a season.
  FormFile? ownQuestions(FormKind kind, int season) {
    final team = _team;
    if (team == null) return null;
    final own = newest(kind, season, team: team);
    return own == null || own.season != season || own.questions.isEmpty
        ? null
        : own;
  }

  /// The form to fill in at [competition], or null when there is none.
  TeamForm? formFor(FormKind kind, String competition) {
    // An event from before the first form file: the oldest one.
    final shared = newest(kind, seasonOf(competition)) ?? newest(kind, 2026);
    return shared == null ? null : withOwnQuestions(shared);
  }

  /// The questions an unfinished form was started with (null: not on this
  /// device).
  TeamForm? formOfDraft(String formRef, String extraRef) {
    final shared = _files[formRef];
    return shared == null
        ? null
        : withOwnQuestions(shared, own: _files[extraRef]);
  }

  /// [shared] as the scouts of this team get it.
  TeamForm withOwnQuestions(FormFile shared, {FormFile? own}) {
    own ??= ownQuestions(shared.kind, shared.season);
    final settings = FormSettingsService.instance;
    return TeamForm(shared, own, [
      ..._together(
        [
          for (final q in shared.questions)
            if (!q.optional || settings.shows('${shared.kind.id}.${q.key}')) q,
        ],
        own?.questions ?? const [],
      ),
    ]);
  }

  /// The questions the data of [competition] is counted by: the shared match
  /// form of its season, and with [own] also the team's own questions.
  FormFile dataForm(String competition, {bool own = true}) =>
      dataFormOfSeason(seasonOf(competition), own: own);

  FormFile dataFormOfSeason(int season, {bool own = true}) {
    final shared = newest(FormKind.match, season) ?? oldMatchForm;
    final extra = own ? ownQuestions(FormKind.match, shared.season) : null;
    return extra == null
        ? shared
        : shared.copyWith(
            questions: _together(shared.questions, extra.questions),
          );
  }

  /// The form [filled] was filled in with, whatever is asked today.
  TeamForm? formOf(FilledForm filled) {
    final exact = _files[filled.formRef];
    final own = filled.extraRef.isEmpty ? null : _files[filled.extraRef];
    var shared = exact;
    // Only the team's own questions: the FRC form of 2026.
    if (filled.formRef.isEmpty) {
      return own == null ? null : TeamForm(own, null, own.questions);
    }
    if (shared == null) {
      final parts = RegExp(r'^(frc|ftc)-(\d{4})-(match|super|pit)-v\d+$')
          .firstMatch(filled.formRef);
      if (parts == null) return null;
      shared = newest(FormKind.of(parts.group(3)!)!, int.parse(parts.group(2)!),
          program: parts.group(1));
      unawaited(refresh(olderThan: const Duration(minutes: 1)));
    }
    if (shared == null) return null;
    final asked = _withoutAutoFlower(shared, filled);
    return TeamForm(
      shared,
      own,
      _together(asked, own?.questions ?? const []),
      exact: exact != null && (own != null || filled.extraRef.isEmpty),
      hidden: {
        for (final q in shared.questions)
          if (!asked.any((a) => a.key == q.key)) q.key,
      },
    );
  }

  /// The first form of FTC 2026 also asked about the Flower and the Garden in
  /// Autonomous, where nobody scores there (V3.1.2). Its forms show these
  /// questions like the newest one, unless something was counted there.
  List<FormQuestion> _withoutAutoFlower(FormFile shared, FilledForm filled) {
    if (filled.formRef != 'ftc-2026-match-v1') return shared.questions;
    const counters = ['flowerPollen', 'flowerNectar', 'garden'];
    final answers = FormAnswers.tryDecode(filled.answers) ?? FormAnswers();
    final newer = newest(FormKind.match, 2026, program: 'ftc');
    if (newer == null ||
        answers.textOf('autoFlower') == 'Yes' ||
        counters.any((key) => (answers.count(key, autoPeriod) ?? 0) > 0)) {
      return shared.questions;
    }
    return [
      for (final q in shared.questions)
        if (counters.contains(q.key))
          newer.question(q.key) ?? q
        else if (q.key != 'autoFlower')
          q,
    ];
  }

  /// The team's own questions come last in their part of the form, but
  /// before the notes.
  static List<FormQuestion> _together(
    List<FormQuestion> shared,
    List<FormQuestion> own,
  ) =>
      [
        for (final stage in FormStage.values) ...[
          for (final q in shared)
            if (q.stage == stage && q.topic != QuestionTopic.notes) q,
          // Marked again here: other teams must never get these answers.
          for (final q in own)
            if (q.stage == stage) q.extra ? q : q.copyWith(extra: true),
          for (final q in shared)
            if (q.stage == stage && q.topic == QuestionTopic.notes) q,
        ],
      ];

  // ---------------------------------------------------------- publishing

  /// Publishes [draft] as the version after [FormFile.version], for every
  /// team (admins) or for the Leader's own team. Throws when it fails; see
  /// [describe].
  Future<FormFile> publish(FormFile draft, {required bool ownTeam}) async {
    final account = await AuthService.instance.teamCredentials();
    if (account == null) throw StateError('Log in again.');
    final row = await Supabase.instance.client.rpc(
      teamFunction('scouting_form_publish'),
      params: {
        'p_user_id': account.userId,
        'p_password': account.password,
        'p_body': draft.toJson(),
        'p_base': draft.version,
        'p_own_team': ownTeam,
      },
    ).timeout(const Duration(seconds: 20));
    final file = FormFile.fromJson(row);
    if (file == null) throw const FormatException('Invalid form');
    await refresh();
    if (!_files.containsKey(file.ref)) {
      // Published, but the download failed: it is saved with the next one.
      _add(file);
      notifyListeners();
    }
    return file;
  }

  /// A short message for a failed publish.
  static String describe(Object error) {
    final code = error is PostgrestException ? error.code : null;
    if (code == 'PT409') {
      return 'Someone published a newer version in the meantime. Open the '
          'form again to see it.';
    }
    if (code == '42501' || code == '28000') {
      return 'This account cannot publish this form.';
    }
    if (code == '54000') {
      return 'The limit was reached: too many pictures or versions.';
    }
    if (code == 'PGRST202') {
      return 'The server needs an update for this version of the app.';
    }
    return 'Could not publish. Check the connection and try again.';
  }

  // ------------------------------------------------------------ pictures

  final Map<String, Uint8List> _pictures = {};

  static String _pictureKey(String id) => 'form_picture_$id';

  /// An uploaded picture of a field (null: not on the device and offline).
  Future<Uint8List?> picture(String id) async {
    if (_pictures[id] case final bytes?) return bytes;
    try {
      var data = await BlobStore.instance.read(_pictureKey(id));
      if (data == null) {
        final account = await AuthService.instance.teamCredentials();
        if (account == null) return null;
        data = await Supabase.instance.client.rpc(
          teamFunction('form_image_get'),
          params: {
            'p_user_id': account.userId,
            'p_password': account.password,
            'p_id': id,
          },
        ).timeout(const Duration(seconds: 30)) as String?;
        if (data == null) return null;
        await BlobStore.instance.write(_pictureKey(id), data);
      }
      return _pictures[id] = base64.decode(data);
    } catch (_) {
      return null;
    }
  }

  /// The pictures of the forms in use, so they are there offline too.
  Future<void> _savePictures() async {
    for (final file in _files.values.toList()) {
      if (newest(file.kind, file.season, team: file.team) != file) continue;
      for (final q in file.questions) {
        if (q.image.isNotEmpty && !q.image.startsWith('asset:')) {
          await picture(q.image);
        }
      }
    }
  }

  /// Uploads a picture and returns its id.
  Future<String> uploadPicture(Uint8List bytes, {required bool ownTeam}) async {
    final account = await AuthService.instance.teamCredentials();
    if (account == null) throw StateError('Log in again.');
    final data = base64.encode(bytes);
    final id = await Supabase.instance.client.rpc(
      teamFunction('form_image_put'),
      params: {
        'p_user_id': account.userId,
        'p_password': account.password,
        'p_data': data,
        'p_own_team': ownTeam,
      },
    ).timeout(const Duration(seconds: 60)) as String;
    _pictures[id] = bytes;
    await BlobStore.instance.write(_pictureKey(id), data);
    return id;
  }

  /// Tests: only these files.
  @visibleForTesting
  void debugSet(List<FormFile> files, {int? team}) {
    _files.clear();
    _published = [];
    _team = team;
    _opened = true;
    files.forEach(_add);
    notifyListeners();
  }
}
