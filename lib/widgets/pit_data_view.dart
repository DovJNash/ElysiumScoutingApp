import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as material show Text;
import '../models/pit_scouting_entry.dart';
import '../models/scouting_form_config.dart';
import '../models/team_model.dart';
import '../services/english_only.dart';
import '../services/form_library.dart';
import '../services/locale_service.dart';
import '../services/pit_scouting_service.dart';
import '../theme/elysium_theme.dart';
import 'localized_text.dart';
import 'team_picker.dart';
import 'filled_by.dart';
import 'form_viewer.dart';
import 'robot_photo.dart';
import '../services/auth_service.dart';
import '../models/user_model.dart';

/// Every team of a competition with all of its pit scouting forms: the team's
/// logo, number and name, how many forms were submitted for it, and (when the
/// team is opened) the data of every form. Shown in the Data tab of the
/// Strategy and Leader roles.
class PitDataView extends StatefulWidget {
  final CompetitionInfo competition;

  /// These forms in place of the team's own, only to read (V3.3: those of
  /// the teams that share), and how to get the newest ones.
  final List<PitScoutingEntry>? forms;
  final Future<void> Function()? refresh;
  const PitDataView(
      {super.key, required this.competition, this.forms, this.refresh});

  @override
  State<PitDataView> createState() => _PitDataViewState();
}

class _PitDataViewState extends State<PitDataView> {
  final TextEditingController _search = TextEditingController();
  bool _onlyWithForms = false;
  bool _refreshing = false;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    if (widget.forms == null) _refresh();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (widget.forms != null) return widget.refresh?.call();
    if (_refreshing) return;
    setState(() => _refreshing = true);
    final error = await PitScoutingService.instance.pull();
    if (!mounted) return;
    setState(() {
      _refreshing = false;
      _offline = error != null;
    });
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');

  static String _when(String iso) {
    final time = DateTime.tryParse(iso)?.toLocal();
    if (time == null) return '';
    return '${time.year}-${_pad(time.month)}-${_pad(time.day)} '
        '${_pad(time.hour)}:${_pad(time.minute)}';
  }

  static String _formsLabel(int n) => n == 1 ? '1 pit form' : '$n pit forms';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PitScoutingService.instance,
      builder: (context, _) {
        final comp = widget.competition;

        final byTeam = <int, List<PitScoutingEntry>>{};
        for (final entry
            in widget.forms ?? PitScoutingService.instance.entries) {
          if (entry.competition != comp.id) continue;
          byTeam.putIfAbsent(entry.teamNum, () => []).add(entry);
        }
        for (final list in byTeam.values) {
          list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        }

        // Every team of the competition, plus teams that have a form but are
        // not in the competition's list.
        final teams = <int, TeamInfo>{
          for (final team in comp.teams) team.number: team,
        };
        for (final number in byTeam.keys) {
          teams.putIfAbsent(number, () => TeamInfo.unlisted(number));
        }
        final all = teams.values.toList()
          ..sort((a, b) => a.number.compareTo(b.number));

        final scouted = all.where((t) => byTeam.containsKey(t.number)).length;
        final totalForms =
            byTeam.values.fold<int>(0, (sum, l) => sum + l.length);

        final query = _search.text.trim().toLowerCase();
        final shown = all.where((team) {
          if (_onlyWithForms && !byTeam.containsKey(team.number)) return false;
          if (query.isEmpty) return true;
          return '${team.number}'.contains(query) ||
              team.name.toLowerCase().contains(query);
        }).toList();

        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  const Expanded(child: SectionTitle('Pit scouting data')),
                  if (_refreshing)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    IconButton(
                      tooltip: LocaleService.instance.text('Refresh'),
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 2),
                child: Text(
                  '$scouted of ${all.length} teams scouted • '
                  '${totalForms == 1 ? '1 form' : '$totalForms forms'}',
                  style:
                      TextStyle(fontSize: 12, color: Elysium.mutedOf(context)),
                ),
              ),
              if (_offline)
                const Padding(
                  padding: EdgeInsets.only(left: 12, top: 4),
                  child: Text(
                    'Showing saved pit data (no connection)',
                    style: TextStyle(fontSize: 12, color: Elysium.warning),
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                inputFormatters: const [EnglishOnly()],
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintMaxLines: 3,
                  hintText:
                      LocaleService.instance.text('Search team number or name'),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilterChip(
                  label: const Text('Only teams with forms'),
                  selected: _onlyWithForms,
                  onSelected: (value) => setState(() => _onlyWithForms = value),
                ),
              ),
              const SizedBox(height: 8),
              if (shown.isEmpty)
                Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text('No team found.',
                        style: TextStyle(color: Elysium.mutedOf(context))),
                  ),
                ),
              ...shown.map((team) => _teamCard(
                    comp,
                    team,
                    byTeam[team.number] ?? const <PitScoutingEntry>[],
                  )),
            ],
          ),
        );
      },
    );
  }

  Widget _teamCard(
    CompetitionInfo comp,
    TeamInfo team,
    List<PitScoutingEntry> forms,
  ) {
    final hasForms = forms.isNotEmpty;
    final title = Row(
      children: [
        Text('${team.number}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(width: 10),
        Expanded(
          child: material.Text(
            team.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        RobotPhotoThumb(event: comp.id, team: team),
      ],
    );
    final subtitle = Padding(
      padding: const EdgeInsets.only(top: 4),
      child: hasForms
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: Elysium.success.fade(0.16),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                _formsLabel(forms.length),
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Elysium.success),
              ),
            )
          : Text('No pit forms yet',
              style: TextStyle(fontSize: 12, color: Elysium.mutedOf(context))),
    );
    return ElysiumCard(
      margin: const EdgeInsets.only(bottom: 10),
      child: !hasForms
          ? ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              leading: TeamLogo(team: team, size: 48),
              title: title,
              subtitle: subtitle,
            )
          : Theme(
              // no divider lines inside the card
              data:
                  Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: PageStorageKey('pit_${comp.id}_${team.number}'),
                tilePadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                leading: TeamLogo(team: team, size: 48),
                title: title,
                subtitle: subtitle,
                children: forms.map(_formCard).toList(),
              ),
            ),
    );
  }

  Widget _formCard(PitScoutingEntry entry) {
    final theme = Theme.of(context);
    final v5 = entry.v5Fields;
    final answers = entry.form.detailRows();
    final fields = <(String, String)>[
      if (entry.form.isNotEmpty) ...[
        for (final e in answers.entries) (e.key, e.value),
      ] else if (v5 != null) ...[
        for (final field in PitScoutingV5Config.fields)
          if (PitScoutingEntry.isAsked(field, v5))
            (field.label, v5[field.key] ?? ''),
        for (final field in PitScoutingV5Config.legacyFields)
          if ((v5[field.key] ?? '').isNotEmpty) (field.label, v5[field.key]!),
      ] else ...[
        ('AUTO types', entry.autonomousTypes),
        ('What the team does well', entry.strengths),
        ('What is difficult for the team', entry.difficulties),
        ('How the team plays defense', entry.defense),
        ('How is the team different', entry.otherNotes),
      ],
    ];
    final when = _when(entry.createdAt);
    final person = TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: Elysium.mutedOf(context));
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.brightness == Brightness.dark
            ? Elysium.darkRaisedNow
            : Elysium.surface2,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.person_outline_rounded,
                  size: 16, color: Elysium.mutedOf(context)),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FilledByLine(entry.scouterName, style: person),
                    if (when.isNotEmpty) material.Text(when, style: person),
                  ],
                ),
              ),
              if (!entry.isSynced)
                const Text('Waiting for internet',
                    style: TextStyle(fontSize: 11, color: Elysium.warning)),
              // Leaders: the form as it was filled in (and Edit).
              if (AuthService.instance.currentUser?.role == UserRole.leader)
                TextButton(
                  onPressed: () => openSubmittedForm(context,
                      pit: entry, canEdit: widget.forms == null),
                  child: const Text('Open form'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (fields.isEmpty)
            Text(
              FormLibrary.instance.formOf(entry.form) == null
                  ? 'This form cannot be shown yet'
                  : 'Left blank',
              style: TextStyle(color: Elysium.mutedOf(context)),
            ),
          for (final field in fields) ...[
            Text(field.$1,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Elysium.blueTextOf(context))),
            const SizedBox(height: 2),
            // The text a scouter typed is shown exactly as written.
            if (field.$2.trim().isEmpty)
              const Text(
                'Left blank',
                style: TextStyle(
                  color: Elysium.warning,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w600,
                ),
              )
            else
              material.Text(field.$2),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}
