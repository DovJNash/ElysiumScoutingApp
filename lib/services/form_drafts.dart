import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/form_file.dart';
import '../models/match_title.dart';
import 'auth_service.dart';
import 'blob_store.dart';

/// A form that was started and not sent yet.
class FormDraft {
  final FormKind kind;
  final String competition;

  /// The match ('' and 0 for a pit form).
  final String level;
  final int set;
  final int number;
  final int team;

  /// The pit visit it belongs to ('' for a normal form).
  final String visit;

  /// The versions of the form it was started with: it is finished with the
  /// same questions, also when a new version is published in the meantime.
  final String formRef;
  final String extraRef;

  final FormAnswers answers;
  final bool robotShowed;

  /// Match form: the page it is on, and the state of the match timer.
  final String page;
  final Map<String, dynamic> timer;

  /// Seconds the form was open.
  final int seconds;
  final DateTime savedAt;

  FormDraft({
    required this.kind,
    required this.competition,
    this.level = '',
    this.set = 1,
    this.number = 0,
    required this.team,
    this.visit = '',
    required this.formRef,
    this.extraRef = '',
    required this.answers,
    this.robotShowed = true,
    this.page = '',
    this.timer = const {},
    this.seconds = 0,
    DateTime? savedAt,
  }) : savedAt = savedAt ?? DateTime.now();

  String get key => keyOf(kind, competition, level, set, number, team, visit);

  static String keyOf(FormKind kind, String competition, String level, int set,
          int number, int team,
          [String visit = '']) =>
      '${kind.id}|$competition|$level|$set|$number|$team|$visit';

  /// "Qualification 12" ('' for a pit form without a match).
  String get matchTitle =>
      number > 0 ? fullMatchTitle(level, set, number) : visitTitle;

  /// The match of a pit visit, from its tag ('qm1-12').
  String get visitTitle {
    final tag = RegExp(r'^([a-z]+)(\d+)-(\d+)$').firstMatch(visit);
    return tag == null
        ? ''
        : fullMatchTitle(tag[1]!, int.parse(tag[2]!), int.parse(tag[3]!));
  }

  Map<String, dynamic> toJson() => {
        'kind': kind.id,
        'competition': competition,
        'level': level,
        'set': set,
        'number': number,
        'team': team,
        if (visit.isNotEmpty) 'visit': visit,
        'formRef': formRef,
        if (extraRef.isNotEmpty) 'extraRef': extraRef,
        'form': answers.encode(),
        if (!robotShowed) 'absent': true,
        if (page.isNotEmpty) 'page': page,
        if (timer.isNotEmpty) 'timer': timer,
        'seconds': seconds,
        'savedAt': savedAt.toIso8601String(),
      };

  static FormDraft? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = FormKind.of('${json['kind']}');
    if (kind == null) return null;
    int i(String k, int d) => (json[k] as num?)?.toInt() ?? d;
    return FormDraft(
      kind: kind,
      competition: '${json['competition'] ?? ''}',
      level: '${json['level'] ?? ''}',
      set: i('set', 1),
      number: i('number', 0),
      team: i('team', 0),
      visit: '${json['visit'] ?? ''}',
      formRef: '${json['formRef'] ?? ''}',
      extraRef: '${json['extraRef'] ?? ''}',
      answers: FormAnswers.tryDecode('${json['form'] ?? ''}') ?? FormAnswers(),
      robotShowed: json['absent'] != true,
      page: '${json['page'] ?? ''}',
      timer: json['timer'] is Map
          ? Map<String, dynamic>.from(json['timer'] as Map)
          : const {},
      seconds: i('seconds', 0),
      savedAt: DateTime.tryParse('${json['savedAt']}'),
    );
  }
}

/// The unfinished forms of the signed-in person, saved on this device after
/// every change: closing the app, a call or an empty battery lose nothing.
class FormDrafts extends ChangeNotifier {
  FormDrafts._();
  static final FormDrafts instance = FormDrafts._();

  final Map<String, FormDraft> _drafts = {};
  String? _user;
  Timer? _timer;
  Future<void> _writing = Future.value();

  static String _saveKey(String user) => 'form_drafts_$user';

  Future<void> initialize() async {
    AuthService.instance.addListener(() => unawaited(open()));
    await open();
  }

  /// Reads the drafts of the signed-in person.
  Future<void> open() async {
    final user = AuthService.instance.currentUser?.id;
    if (user == _user) return;
    await flush();
    _user = user;
    _drafts.clear();
    if (user != null) {
      try {
        final raw = await BlobStore.instance.read(_saveKey(user));
        if (_user != user) return;
        if (raw != null) {
          for (final row in json.decode(raw) as List) {
            if (FormDraft.fromJson(row) case final draft?) {
              _drafts.putIfAbsent(draft.key, () => draft);
            }
          }
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  FormDraft? operator [](String key) => _drafts[key];

  /// The unfinished forms of an event, the newest first.
  List<FormDraft> of(FormKind kind, String competition) => [
        for (final d in _drafts.values)
          if (d.kind == kind && d.competition == competition) d,
      ]..sort((a, b) => b.savedAt.compareTo(a.savedAt));

  /// Kept at once, and written to the device within a moment (a scout taps
  /// a counter many times a second).
  void save(FormDraft draft) {
    final isNew = !_drafts.containsKey(draft.key);
    _drafts[draft.key] = draft;
    _timer ??= Timer(const Duration(milliseconds: 300), flush);
    if (isNew) notifyListeners();
  }

  Future<void> remove(String key) async {
    if (_drafts.remove(key) == null) return;
    notifyListeners();
    _timer ??= Timer(Duration.zero, flush);
    await flush();
  }

  /// Writes what is waiting (also when the app goes to the background).
  Future<void> flush() {
    if (_timer == null) return _writing;
    _timer?.cancel();
    _timer = null;
    final user = _user;
    if (user == null) return _writing;
    final text = json.encode([for (final d in _drafts.values) d.toJson()]);
    return _writing = _writing.then((_) async {
      try {
        await BlobStore.instance.write(_saveKey(user), text);
      } catch (_) {}
    });
  }

  @visibleForTesting
  Future<void> debugReset() async {
    _timer?.cancel();
    _timer = null;
    _drafts.clear();
    _user = null;
    _writing = Future.value();
  }
}
