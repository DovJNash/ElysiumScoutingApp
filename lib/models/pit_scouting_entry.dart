import 'dart:convert';

import 'filled_form.dart';
import 'scouting_form_config.dart';

class PitScoutingEntry {
  final String id;
  final String uniqueKey;
  final String competition;
  final String scouterId;
  final String scouterName;
  final int teamNum;
  final String autonomousTypes;
  final String strengths;
  final String difficulties;
  final String defense;
  final String otherNotes;

  /// Pit form V5 answers: JSON map of question key -> short paragraph
  /// ('' for forms from older versions).
  final String v5Data;

  /// V2.3: the answers and the form file they belong to.
  final FilledForm form;
  final int durationSeconds;
  final String createdAt;
  final bool isSynced;

  const PitScoutingEntry({
    required this.id,
    required this.uniqueKey,
    required this.competition,
    required this.scouterId,
    required this.scouterName,
    required this.teamNum,
    required this.autonomousTypes,
    required this.strengths,
    required this.difficulties,
    required this.defense,
    required this.otherNotes,
    this.v5Data = '',
    this.form = FilledForm.none,
    required this.durationSeconds,
    required this.createdAt,
    this.isSynced = true,
  });

  /// [visit]: a pit visit after a match (V1.5, e.g. 'qm12') is a form of
  /// its own and never replaces the team's pit form.
  static String buildUniqueKey({
    required String competition,
    required int teamNum,
    required String scouterId,
    String visit = '',
  }) =>
      'PIT_${competition.trim()}_${teamNum}_${scouterId.trim()}'
      '${visit.isEmpty ? '' : '_$visit'}';

  Map<String, dynamic> toSupabaseMap() => {
        'id': id,
        'uniqueKey': uniqueKey,
        'competition': competition,
        'scouterId': scouterId,
        'scouterName': scouterName,
        'teamNum': teamNum,
        'autonomous_types': autonomousTypes,
        'strengths': strengths,
        'difficulties': difficulties,
        'defense': defense,
        'other_notes': otherNotes,
        'v5Data': v5Data,
        ...form.toMap(),
        'durationSeconds': durationSeconds,
        'createdAt': createdAt,
        'isSynced': isSynced,
      };

  factory PitScoutingEntry.fromMap(Map<String, dynamic> m,
      {bool? overrideSynced}) {
    String s(String k) => (m[k] ?? '').toString();
    return PitScoutingEntry(
      id: s('id'),
      uniqueKey: s('uniqueKey'),
      competition: s('competition'),
      scouterId: s('scouterId'),
      scouterName: s('scouterName'),
      teamNum: (m['teamNum'] as num?)?.toInt() ?? 0,
      autonomousTypes: s('autonomous_types'),
      strengths: s('strengths'),
      difficulties: s('difficulties'),
      defense: s('defense'),
      otherNotes: s('other_notes'),
      v5Data: s('v5Data'),
      form: FilledForm.fromMap(m),
      durationSeconds: (m['durationSeconds'] as num?)?.toInt() ?? 60,
      createdAt: s('createdAt'),
      isSynced: overrideSynced ??
          (m['isSynced'] is bool ? m['isSynced'] as bool : true),
    );
  }

  /// Answers of the V5 form by question key, or null for older forms.
  Map<String, String>? get v5Fields {
    if (v5Data.trim().isEmpty) return null;
    try {
      final decoded = json.decode(v5Data);
      if (decoded is! Map) return null;
      return {
        for (final field in [
          ...PitScoutingV5Config.fields,
          ...PitScoutingV5Config.legacyFields,
        ])
          field.key: (decoded[field.key] ?? '').toString(),
        for (final key in PitScoutingV5Config.visitKeys)
          if (decoded[key] != null) key: decoded[key].toString(),
      };
    } catch (_) {
      return null;
    }
  }

  /// Whether [field] was asked in a form with these [answers].
  static bool isAsked(
          PitScoutingFieldSchema field, Map<String, String> answers) =>
      field.showWhenKey == null ||
      (field.showWhenValue == null
          ? (answers[field.showWhenKey] ?? '').trim().isNotEmpty
          : answers[field.showWhenKey] == field.showWhenValue);

  bool _isAsked(PitScoutingFieldSchema field, Map<String, String> answers) =>
      isAsked(field, answers);

  static String encodeV5(Map<String, String> answers) => json.encode({
        for (final field in PitScoutingV5Config.fields)
          field.key:
              isAsked(field, answers) ? (answers[field.key] ?? '').trim() : '',
        // V1.5 pit visit: the match and what malfunctioned in it.
        for (final key in PitScoutingV5Config.visitKeys)
          if ((answers[key] ?? '').trim().isNotEmpty) key: answers[key]!.trim(),
      });

  /// [table]: for a spreadsheet, see [FilledForm.detailRows].
  Map<String, String> detailRows({bool table = false}) {
    final v5 = v5Fields;
    if (v5 != null) {
      final rows = form.detailRows(table: table);
      return {
        'Competition': competition,
        'Team': '$teamNum',
        'Scouter': scouterName,
        if (rows.isNotEmpty)
          ...rows
        else ...{
          for (final field in PitScoutingV5Config.fields)
            if (_isAsked(field, v5))
              field.label: (v5[field.key] ?? '').isEmpty ? '-' : v5[field.key]!,
          for (final field in PitScoutingV5Config.legacyFields)
            if ((v5[field.key] ?? '').isNotEmpty) field.label: v5[field.key]!,
        },
        if ((v5[PitScoutingV5Config.visitMatchKey] ?? '').isNotEmpty) ...{
          'Pit visit after': v5[PitScoutingV5Config.visitMatchKey]!,
          'What malfunctioned': v5[PitScoutingV5Config.malfunctionKey] ?? '-',
        },
        'Synced': isSynced ? 'Yes' : 'Waiting for internet',
      };
    }
    return _legacyDetailRows();
  }

  Map<String, String> _legacyDetailRows() => {
        'Competition': competition,
        'Team': '$teamNum',
        'Scouter': scouterName,
        'Autonomous types': autonomousTypes,
        'What they do well': strengths,
        'Difficulties': difficulties,
        'Defensive style': defense,
        'Other notes': otherNotes,
        'Synced': isSynced ? 'Yes' : 'Waiting for internet',
      };
}
