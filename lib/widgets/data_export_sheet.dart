import 'dart:convert';
import 'dart:typed_data';

import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;

import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/data_repository.dart';
import '../services/locale_service.dart';
import '../services/pit_scouting_service.dart';
import '../theme/elysium_theme.dart';
import 'form_blocks.dart';
import 'localized_text.dart';

/// Which forms to download.
enum ExportKind { match, superScouting, pit }

/// Builds the CSV text of the export (also used by the tests).
class DataExport {
  /// The forms of [kind] for [competitionId] as rows of (field → value).
  /// Only this team's forms: the app never holds other teams' Super or pit
  /// forms, and the match forms come from this team's own data.
  static List<Map<String, String>> rows(ExportKind kind, String competitionId) {
    final repo = DataRepository.instance;
    return switch (kind) {
      ExportKind.match => [
          for (final e in repo.scouting)
            if (e.competition == competitionId && !e.isPractice)
              e.detailRows(table: true),
        ],
      ExportKind.superScouting => [
          for (final e in repo.superScouting)
            if (e.competition == competitionId && !e.isPractice)
              e.detailRows(table: true),
        ],
      ExportKind.pit => [
          for (final e in PitScoutingService.instance.entries)
            if (e.competition == competitionId) e.detailRows(table: true),
        ],
    };
  }

  /// Every field that appears in [rows], in the order they first appear.
  static List<String> fields(List<Map<String, String>> rows) {
    final seen = <String>{};
    return [
      for (final row in rows)
        for (final key in row.keys)
          if (key != 'Synced' && seen.add(key)) key,
    ];
  }

  /// CSV with a header line; [tr] translates field names and values.
  static String csv(
    List<Map<String, String>> rows,
    List<String> fields,
    String Function(String) tr,
  ) {
    String cell(String v) {
      final text = v.replaceAll('\r', '');
      return text.contains(RegExp('[",\n]'))
          ? '"${text.replaceAll('"', '""')}"'
          : text;
    }

    final lines = [
      fields.map((f) => cell(tr(f))).join(','),
      for (final row in rows)
        fields.map((f) => cell(tr(row[f] ?? ''))).join(','),
    ];
    return '${lines.join('\r\n')}\r\n';
  }
}

/// Leader only: choose the form type and the fields, then save a CSV file
/// (opens in Excel / Google Sheets) with this team's forms of the event.
Future<void> showDataExportSheet(
  BuildContext context,
  CompetitionInfo competition,
) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ExportSheet(competition: competition),
    );

class _ExportSheet extends StatefulWidget {
  final CompetitionInfo competition;
  const _ExportSheet({required this.competition});

  @override
  State<_ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends State<_ExportSheet> {
  ExportKind _kind = ExportKind.match;
  late List<Map<String, String>> _rows;
  late List<String> _fields;
  final Set<String> _chosen = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _rows = DataExport.rows(_kind, widget.competition.id);
    _fields = DataExport.fields(_rows);
    _chosen
      ..clear()
      ..addAll(_fields);
  }

  static String _label(ExportKind kind) => switch (kind) {
        ExportKind.match => 'Match',
        ExportKind.superScouting => 'Super',
        ExportKind.pit => 'Pit',
      };

  Future<void> _save() async {
    final fields = _fields.where(_chosen.contains).toList();
    if (fields.isEmpty || _rows.isEmpty) return;
    setState(() => _saving = true);
    final text = DataExport.csv(_rows, fields, LocaleService.instance.text);
    // A byte order mark so Excel reads Hebrew correctly.
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]);
    final kind = switch (_kind) {
      ExportKind.match => 'match',
      ExportKind.superScouting => 'super',
      ExportKind.pit => 'pit',
    };
    final team = AuthService.instance.currentUser?.teamNumber ?? 0;
    final name = '${team > 0 ? '$team-' : ''}${widget.competition.id}-$kind';
    String? error;
    try {
      await FileSaver.instance.saveFile(
        name: name,
        bytes: bytes,
        fileExtension: 'csv',
        mimeType: MimeType.csv,
      );
    } catch (e) {
      error = '$e';
    }
    if (!mounted) return;
    setState(() => _saving = false);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(
      SnackBar(
        content: material.Text(
          error == null
              ? '${LocaleService.instance.text('Saved')}: $name.csv'
              : LocaleService.instance.text('Could not save the file.'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = LocaleService.instance.text;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: SectionTitle(
                'Download data',
                subtitle: 'Only forms written by your team. Choose the fields '
                    'to include.',
              ),
            ),
            TextTabs<ExportKind>(
              tabs: [for (final k in ExportKind.values) (k, _label(k))],
              selected: _kind,
              onSelected: (k) => setState(() {
                _kind = k;
                _load();
              }),
            ),
            if (_rows.isEmpty)
              Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No forms of this type for this competition yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Elysium.mutedOf(context)),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: material.Text(
                        '${_rows.length} ${t(_rows.length == 1 ? 'form' : 'forms')} · '
                        '${_chosen.length}/${_fields.length} ${t('fields')}',
                        style: TextStyle(color: Elysium.mutedOf(context)),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        if (_chosen.length == _fields.length) {
                          _chosen.clear();
                        } else {
                          _chosen.addAll(_fields);
                        }
                      }),
                      child: Text(
                        _chosen.length == _fields.length
                            ? 'Clear all'
                            : 'Select all',
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final field in _fields)
                      CheckboxListTile(
                        dense: true,
                        value: _chosen.contains(field),
                        title: Text(field),
                        onChanged: (on) => setState(() {
                          if (on == true) {
                            _chosen.add(field);
                          } else {
                            _chosen.remove(field);
                          }
                        }),
                      ),
                  ],
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: _saving || _rows.isEmpty || _chosen.isEmpty
                      ? null
                      : _save,
                  icon: const Icon(Icons.download_rounded),
                  label: Text(_saving ? 'Saving...' : 'Download CSV'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
