import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;

import '../models/form_file.dart';
import '../models/team_model.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/event_now.dart';
import '../services/form_library.dart';
import '../services/locale_service.dart';
import '../services/pick_list_service.dart';
import '../theme/elysium_theme.dart';
import 'auto_direction_text_field.dart';
import 'entry_detail_dialog.dart';
import 'event_bar.dart';
import 'localized_text.dart';
import 'shrink_text.dart';
import 'sort_table.dart';
import 'team_numbers_view.dart';
import 'team_picker.dart';
import 'while_shown.dart';

String _t(String key, [Map<String, Object> values = const {}]) {
  var text = LocaleService.instance.text(key);
  values.forEach((name, value) => text = text.replaceAll('{$name}', '$value'));
  return text;
}

/// The robots at the event, for the lists of the Strategy section.
class EventTeams {
  final Map<int, TeamInfo> byNumber;
  EventTeams(CompetitionInfo event)
      : byNumber = {
          for (final s in EventNumbers.instance.standings)
            s.teamNum: TeamInfo(
                number: s.teamNum, name: s.teamName, logoUrl: s.logoUrl),
          for (final t in event.teams) t.number: t,
        };

  TeamInfo of(int number) => byNumber[number] ?? TeamInfo.unlisted(number);
}

/// The numbers the scouts collected for this event's game.
List<TeamMetric> metricsOf(String competition) =>
    TeamMetric.of(FormLibrary.instance.dataForm(competition, own: true));

/// The numbers next to each team on a phone: the points and the climb.
List<TeamMetric> _mainMetrics(String competition) {
  final form = FormLibrary.instance.dataForm(competition, own: true);
  final climb = form.about(QuestionTopic.climb)?.key;
  return [
    for (final (i, metric) in TeamMetric.of(form).indexed)
      if (i == 0 || metric.id == climb) metric,
  ];
}

/// The teams we want in our alliance, best first (V2.3). Strategy members
/// and Leaders of the team drag them into order together; during alliance
/// selection a tap takes a team off the list.
class PickListView extends StatefulWidget {
  final CompetitionInfo competition;

  /// Shows a team next to others.
  final void Function(int robot)? onCompare;

  const PickListView({super.key, required this.competition, this.onCompare});

  @override
  State<PickListView> createState() => _PickListViewState();
}

class _PickListViewState extends State<PickListView> with WhileShown {
  final _list = PickListService.instance;
  bool _selecting = false;

  /// The teams that were taken here, for the undo button.
  final List<int> _takenHere = [];

  /// While a team is dragged, the list stays as it was when the drag began:
  /// the places are counted in it. What others change meanwhile shows after
  /// the drop.
  List<PickRow>? _held;
  Timer? _landing;
  int _fingers = 0;

  int get _ourTeam => AuthService.instance.currentUser?.teamNumber ?? 0;

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(covariant PickListView old) {
    super.didUpdateWidget(old);
    if (old.competition.id != widget.competition.id) {
      _takenHere.clear();
      _held = null;
      _open();
    }
  }

  @override
  void dispose() {
    _landing?.cancel();
    super.dispose();
  }

  void _open() {
    unawaited(_list.open(widget.competition.id));
    unawaited(EventNumbers.instance.open(widget.competition));
  }

  /// Asks for the changes of the others only while the list is on screen.
  @override
  void onShown() => _list.watch();
  @override
  void onShownAgain() => _list.sync();
  @override
  void onHidden() => _list.unwatch();

  // ---------------------------------------------------------------- changes

  /// The numbers of [teams] in the order of our data; the ones nobody
  /// scouted last.
  List<int> _byOurData(Set<int> teams) {
    final metric = metricsOf(widget.competition.id).firstOrNull;
    final order = [
      if (metric != null)
        for (final (_, t) in rankTeams(EventNumbers.instance.standings, metric))
          if (teams.contains(t.teamNum)) t.teamNum,
    ];
    return [...order, ...teams.difference(order.toSet()).toList()..sort()];
  }

  /// Sorts the teams of our order. It adds none.
  Future<void> _sortAgain() async {
    final yes = await confirmDialog(
      context,
      title: 'Sort by our data again?',
      message: 'The order you made is replaced for everyone. Notes and "do '
          'not pick" stay.',
      confirmLabel: 'Sort again',
    );
    if (!yes || !mounted) return;
    final ours = {
      for (final r in _list.rows)
        if (!r.doNotPick) r.robot,
    };
    _list.change({
      for (final (i, robot) in _byOurData(ours).indexed)
        robot: {'position': i + 1.0},
    });
  }

  Future<void> _startEmpty() async {
    final yes = await confirmDialog(
      context,
      title: 'Start an empty list?',
      message: 'Every team leaves our order, for everyone. Notes and "do not '
          'pick" stay.',
      confirmLabel: 'Start over',
    );
    if (!yes || !mounted) return;
    setState(_takenHere.clear);
    _list.startEmpty();
  }

  void _take(int robot, bool taken) {
    setState(() {
      _takenHere.remove(robot);
      if (taken) _takenHere.add(robot);
    });
    _list.change({
      robot: {'taken': taken},
    });
  }

  Future<void> _clearTaken(List<PickRow> taken) async {
    final yes = await confirmDialog(
      context,
      title: 'Start alliance selection over?',
      message: 'Every team goes back to the list, for everyone.',
      confirmLabel: 'Start over',
    );
    if (!yes || !mounted) return;
    setState(_takenHere.clear);
    _list.change({
      for (final r in taken) r.robot: {'taken': false},
    });
  }

  /// The finger let go: also when the drag was cancelled or went nowhere,
  /// which the list does not tell.
  void _fingerUp(PointerEvent _) {
    _fingers = max(0, _fingers - 1);
    if (_fingers > 0 || _held == null) return;
    // The team first glides to its place.
    _landing?.cancel();
    _landing = Timer(const Duration(milliseconds: 600), _letGo);
  }

  void _letGo() {
    _landing?.cancel();
    if (_held != null && mounted) setState(() => _held = null);
  }

  /// Adds teams at the end of our order; "Undo" takes them back out.
  void _add(List<int> robots) {
    final event = widget.competition.id;
    _list.add(robots);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: m.Text(robots.length == 1
            ? _t('{team} was added', {'team': '\u2066${robots.first}\u2069'})
            : _t('{n} teams were added', {'n': robots.length})),
        action: SnackBarAction(
          label: _t('Undo'),
          // The color of the text beside it: the usual one is dark on dark.
          textColor: Theme.of(context).snackBarTheme.contentTextStyle?.color,
          onPressed: () => _list.takeOut(event, robots),
        ),
      ));
  }

  void _openTeam(int robot) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (_) => PickTeamSheet(
          competition: widget.competition,
          robot: robot,
          onCompare: widget.onCompare,
        ),
      );

  // ------------------------------------------------------------------- page

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_list, EventNumbers.instance]),
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) => _page(context, box.maxWidth),
        ),
      );

  Widget _page(BuildContext context, double width) {
    if (!_list.opened) {
      return const Center(child: CircularProgressIndicator());
    }
    final teams = EventTeams(widget.competition);
    final rows = _list.rows;
    if (rows.isEmpty && !_list.known) {
      // The team may have a list already.
      return _list.offline
          ? ListView(children: const [
              SizedBox(height: 40),
              EmptyState(
                icon: Icons.cloud_off_rounded,
                title: 'No connection to the server.',
                message: 'The pick list of your team opens here once there is '
                    'internet.',
              ),
            ])
          : const Center(child: CircularProgressIndicator());
    }
    final wide = width >= tableWidth;
    // On a phone the rows reach the edges, and what is between them does not.
    final margin = wide ? max(24.0, (width - _listWidth) / 2) : 0.0;
    Widget inset(Widget child) => Padding(
          padding: EdgeInsets.symmetric(horizontal: wide ? 0 : _phoneInset),
          child: child,
        );
    // As many numbers as fit next to the name of the team.
    final columns = wide
        ? metricsOf(widget.competition.id)
            .take(max(0, (width - 2 * margin - 340) ~/ _columnWidth))
            .toList()
        // On a very narrow phone only the points, so the names fit.
        : _mainMetrics(widget.competition.id)
            .take(width < 345 ? 1 : 2)
            .toList();
    final wanted = _held ??
        [
          for (final r in rows)
            if (!r.doNotPick) r,
        ];
    final places = {for (final (i, r) in wanted.indexed) r.robot: i + 1};
    final left = [
      for (final r in wanted)
        if (!r.taken) r,
    ];
    final taken = [
      for (final r in rows)
        if (r.taken) r,
    ];
    final unwanted = [
      for (final r in rows)
        if (r.doNotPick && !(_selecting && r.taken)) r,
    ];
    final listed = {for (final r in rows) r.robot};
    final others = _byOurData({
      for (final number in teams.byNumber.keys)
        if (!listed.contains(number) && number != _ourTeam) number,
    });

    Widget tile(PickRow r, {Widget? trailing, bool faded = false}) => _PickTile(
          key: ValueKey(r.robot),
          place: places[r.robot],
          team: teams.of(r.robot),
          row: r,
          numbers: EventNumbers.instance.of(r.robot),
          columns: columns,
          wide: wide,
          faded: faded,
          onTap: _selecting
              ? () => _take(r.robot, !r.taken)
              : () => _openTeam(r.robot),
          trailing: trailing,
        );

    final side = EdgeInsets.symmetric(horizontal: margin);
    SliverPadding part(List<Widget> children) => SliverPadding(
          padding: side,
          sliver: SliverList.list(children: children),
        );

    Widget line(List<String> sentences, {bool warn = false}) => m.Text(
          sentences.map(_t).join(' '),
          style: TextStyle(
            color: warn ? warningOf(context) : Elysium.mutedOf(context),
            fontSize: 13.5,
          ),
        );
    final about = line([
      'Shared live with the Strategy members and Leaders of your team.',
    ]);
    // What to know now; on a phone the rest stands under the list.
    final now = _list.offline
        ? line([
            'No connection. Your changes are saved on this device and sent '
                'later.',
          ], warn: true)
        : _selecting
            ? line(['Tap a team when an alliance takes it.'])
            : wide
                ? about
                : null;
    final menu = PopupMenuButton<VoidCallback>(
      tooltip: _t('More'),
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _sortAgain,
          child: const Text('Sort by our data again'),
        ),
        PopupMenuItem(
          value: _startEmpty,
          child: const Text('Start an empty list'),
        ),
      ],
      child: SizedBox(
        width: _endWidth,
        height: wide ? 48 : 36,
        child: Icon(Icons.more_vert_rounded, size: wide ? 24 : 20),
      ),
    );

    // With no team in our order there is nothing to sort or to empty.
    final end = _selecting || wanted.isEmpty ? null : menu;
    Widget hint(String text) => inset(Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: line([text]),
        ));

    final list = CustomScrollView(slivers: [
      part([
        const SizedBox(height: 12),
        inset(Align(
          alignment: AlignmentDirectional.centerStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SegmentedButton<bool>(
              expandedInsets: EdgeInsets.zero,
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Our order')),
                ButtonSegment(value: true, label: Text('Alliance selection')),
              ],
              selected: {_selecting},
              onSelectionChanged: (v) => setState(() => _selecting = v.first),
            ),
          ),
        )),
        if (wide)
          Row(children: [
            Expanded(child: now!),
            end ?? const SizedBox(height: 48),
          ])
        else if (now != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(_phoneInset, 8, _phoneInset, 0),
            child: now,
          ),
        if (wide)
          _ColumnNames(columns, wide: true)
        else
          _ColumnNames(
            columns,
            title: _selecting
                ? '${_t('Best teams left')} (${left.length})'
                : '${_t('Our selected order')} (${wanted.length})',
            wide: false,
            end: end,
          ),
      ]),
      if (_selecting) ...[
        part([
          if (wide) _Heading('Best teams left', count: left.length),
          if (wanted.isEmpty) hint('No pick list yet'),
          for (final r in left) tile(r),
          if (unwanted.isNotEmpty) ...[
            inset(const _Heading('Do not pick')),
            for (final r in unwanted) tile(r, faded: true),
          ],
          if (taken.isNotEmpty) ...[
            inset(Row(children: [
              Expanded(child: _Heading('Taken', count: taken.length)),
              TextButton(
                onPressed: () => _clearTaken(taken),
                child: const Text('Start over'),
              ),
            ])),
            for (final r in taken) tile(r, faded: true),
          ],
          const SizedBox(height: 24),
        ]),
      ] else ...[
        part([
          if (wide) _Heading('Our selected order', count: wanted.length),
          if (wanted.isEmpty)
            hint(others.isEmpty
                ? 'No pick list yet'
                : 'Tap a team below to add it.'),
        ]),
        SliverPadding(
          padding: side,
          sliver: SliverReorderableList(
            itemCount: wanted.length,
            onReorderStart: (_) {
              _landing?.cancel();
              _held = wanted;
            },
            onReorderItem: (from, to) {
              final moved = wanted[from];
              _list.move(
                moved.robot,
                [
                  for (final r in wanted)
                    if (r.robot != moved.robot) r,
                ],
                to,
              );
              _letGo();
            },
            itemBuilder: (context, i) => ReorderableDelayedDragStartListener(
              key: ValueKey(wanted[i].robot),
              index: i,
              child: Material(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: tile(
                  wanted[i],
                  trailing: ReorderableDragStartListener(
                    index: i,
                    // All of the cell takes hold of the team.
                    child: ColoredBox(
                      color: Colors.transparent,
                      child: SizedBox(
                        height: 48,
                        child: Icon(Icons.drag_handle_rounded,
                            size: wide ? 24 : 20,
                            color: Elysium.mutedOf(context)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        part([
          if (unwanted.isNotEmpty) ...[
            inset(const _Heading('Do not pick')),
            for (final r in unwanted) tile(r, faded: true),
          ],
          if (others.isNotEmpty) ...[
            inset(Row(children: [
              Expanded(
                child: _Heading('Not on the list', count: others.length),
              ),
              TextButton(
                onPressed: () => _add(others),
                child: const Text('Add all'),
              ),
            ])),
            for (final number in others)
              _PickTile(
                place: null,
                team: teams.of(number),
                row: null,
                numbers: EventNumbers.instance.of(number),
                columns: columns,
                wide: wide,
                faded: true,
                onTap: () => _add([number]),
                trailing: Icon(Icons.add_rounded,
                    color: Theme.of(context).colorScheme.primary),
              ),
          ],
          if (!wide)
            Padding(
              padding:
                  const EdgeInsets.fromLTRB(_phoneInset, 16, _phoneInset, 0),
              child: about,
            ),
          const SizedBox(height: 24),
        ]),
      ],
    ]);

    final last = _takenHere.lastOrNull;
    return Column(children: [
      Expanded(
        child: Listener(
          onPointerDown: (_) => _fingers++,
          onPointerUp: _fingerUp,
          onPointerCancel: _fingerUp,
          child: list,
        ),
      ),
      if (_selecting && last != null)
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _take(last, false),
                icon: const Icon(Icons.undo_rounded),
                label: m.Text('${_t('Undo')} · \u2066$last\u2069'),
              ),
            ),
          ),
        ),
    ]);
  }
}

class _Heading extends StatelessWidget {
  final String text;
  final int? count;
  const _Heading(this.text, {this.count});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 4),
        child: m.Text(
          count == null ? _t(text) : '${_t(text)} ($count)',
          style: TextStyle(
            color: Elysium.mutedOf(context),
            fontWeight: FontWeight.w600,
          ),
        ),
      );
}

const double _columnWidth = 78;

/// The columns of a phone: the points, and the climb after them.
const _phoneWidths = [50.0, 44.0];
const double _phoneInset = 14;

/// The last column: the handle to drag a team with.
const double _endWidth = 44;

/// The list does not get wider than this, so a row stays easy to follow.
const double _listWidth = 1100;

double _widthOf(int column, bool wide) =>
    wide ? _columnWidth : _phoneWidths[min(column, 1)];

/// The names of the numbers above the list.
class _ColumnNames extends StatelessWidget {
  final List<TeamMetric> columns;
  final String title;
  final bool wide;
  final Widget? end;
  const _ColumnNames(
    this.columns, {
    this.title = '',
    required this.wide,
    this.end,
  });

  @override
  Widget build(BuildContext context) {
    final style =
        TextStyle(fontSize: wide ? 12.5 : 13, color: Elysium.mutedOf(context));
    final names = Row(children: [
      Expanded(child: m.Text(title, style: style)),
      for (final (i, c) in columns.indexed)
        SizedBox(
          width: _widthOf(i, wide),
          child: Text(
            c.label,
            textAlign: TextAlign.center,
            maxLines: wide ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      SizedBox(width: _endWidth, child: end),
    ]);
    return wide
        ? Padding(padding: const EdgeInsets.only(bottom: 4), child: names)
        : Container(
            constraints: const BoxConstraints(minHeight: 36),
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsetsDirectional.only(start: _phoneInset),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            child: names,
          );
  }
}

/// A team of the list: its place, its name, and its numbers one under the
/// other.
class _PickTile extends StatelessWidget {
  final int? place;
  final TeamInfo team;
  final PickRow? row;
  final TeamStandingSummary? numbers;
  final List<TeamMetric> columns;

  /// On a laptop; a phone has tighter rows.
  final bool wide;
  final bool faded;
  final VoidCallback onTap;
  final Widget? trailing;

  const _PickTile({
    super.key,
    required this.place,
    required this.team,
    required this.row,
    required this.numbers,
    required this.columns,
    required this.wide,
    this.faded = false,
    required this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final grey = Elysium.mutedOf(context);
    final muted = TextStyle(color: grey, fontSize: 13);
    final notes = row?.notes.trim() ?? '';
    final taken = row?.taken ?? false;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: wide ? 58 : 48),
        padding: wide
            ? const EdgeInsets.symmetric(vertical: 7)
            : const EdgeInsetsDirectional.only(start: _phoneInset),
        decoration: BoxDecoration(
          border:
              Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: Row(children: [
          SizedBox(
            width: wide ? 32 : 24,
            child: m.Text(
              place == null ? '' : '$place',
              style: muted.copyWith(
                fontSize: wide ? 15 : 14,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          TeamLogo(team: team, size: 28),
          SizedBox(width: wide ? 10 : 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: wide ? 0 : 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShrinkText(
                    child: m.Text(
                      '\u2066${team.number}\u2069 — ${team.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: wide ? null : 15,
                        fontWeight: taken ? FontWeight.w500 : FontWeight.w600,
                        color: faded || taken ? grey : null,
                        decoration: taken ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                  if (wide && numbers == null)
                    Text('Not scouted yet', style: muted),
                  if (notes.isNotEmpty)
                    m.Text(notes,
                        textDirection:
                            isEnglishSentence(notes) ? TextDirection.ltr : null,
                        textAlign:
                            isEnglishSentence(notes) ? TextAlign.right : null,
                        maxLines: wide ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: muted),
                ],
              ),
            ),
          ),
          if (!wide) const SizedBox(width: 6),
          for (final (i, c) in columns.indexed)
            SizedBox(
              width: _widthOf(i, wide),
              child: m.Text(
                switch (numbers) {
                  final numbers? => c.format(c.valueOf(numbers)),
                  null => wide ? '' : '–',
                },
                textAlign: TextAlign.center,
                maxLines: 1,
                style: TextStyle(
                  // On a phone the points lead, and the climb is beside them.
                  fontSize: wide ? null : (i == 0 ? 16 : 14),
                  fontWeight: !wide && i == 0 ? FontWeight.w600 : null,
                  color: faded || taken || (!wide && (i > 0 || numbers == null))
                      ? grey
                      : null,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          SizedBox(width: _endWidth, child: trailing),
        ]),
      ),
    );
  }
}

/// One team of the pick list: its numbers, our notes, and "do not pick".
class PickTeamSheet extends StatefulWidget {
  final CompetitionInfo competition;
  final int robot;
  final void Function(int robot)? onCompare;

  const PickTeamSheet({
    super.key,
    required this.competition,
    required this.robot,
    this.onCompare,
  });

  @override
  State<PickTeamSheet> createState() => _PickTeamSheetState();
}

class _PickTeamSheetState extends State<PickTeamSheet> {
  final _list = PickListService.instance;
  final _notes = TextEditingController();

  /// The note as it was last read from the list or saved here. Only a text
  /// that was changed here is saved, so what somebody else wrote while the
  /// sheet was open stays.
  String _known = '';
  Timer? _timer;

  String get _listed => _list.of(widget.robot)?.notes ?? '';
  bool get _edited => _notes.text != _known;

  @override
  void initState() {
    super.initState();
    _notes.text = _known = _listed;
    _notes.addListener(() {
      _timer?.cancel();
      if (_edited) {
        _timer = Timer(const Duration(milliseconds: 700), _saveNotes);
      }
    });
    _list.addListener(_follow);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _list.removeListener(_follow);
    if (_edited) {
      // After this frame: the list behind the sheet listens to the service.
      final robot = widget.robot, text = _notes.text;
      scheduleMicrotask(() => _list.change({
            robot: {'notes': text},
          }));
    }
    _notes.dispose();
    super.dispose();
  }

  /// Shows what somebody else wrote, unless it is being changed here.
  void _follow() {
    final now = _listed;
    if (_edited || now == _known) return;
    _known = now;
    _notes.value = TextEditingValue(
      text: now,
      selection: TextSelection.collapsed(offset: now.length),
    );
  }

  void _saveNotes() {
    if (!_edited) return;
    _known = _notes.text;
    _list.change({
      widget.robot: {'notes': _known},
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_list, EventNumbers.instance]),
        builder: (context, _) => _sheet(context),
      );

  Widget _sheet(BuildContext context) {
    final numbers = EventNumbers.instance.of(widget.robot);
    final team = EventTeams(widget.competition).of(widget.robot);
    final row = _list.of(widget.robot);
    final muted = TextStyle(color: Elysium.mutedOf(context));
    final navigator = Navigator.of(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            TeamLogo(team: team, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: m.Text(
                '\u2066${team.number}\u2069 — ${team.name}',
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          if (numbers == null)
            Text('Not scouted yet', style: muted)
          else
            Wrap(spacing: 22, runSpacing: 10, children: [
              for (final metric in metricsOf(widget.competition.id))
                if (metric.valueOf(numbers) != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      m.Text(
                        metric.format(metric.valueOf(numbers)),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700),
                      ),
                      Text(metric.label, style: muted.copyWith(fontSize: 12.5)),
                    ],
                  ),
            ]),
          const SizedBox(height: 16),
          AutoDirectionTextField(
            controller: _notes,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(labelText: _t('Notes')),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Do not pick'),
            value: row?.doNotPick ?? false,
            onChanged: (v) => _list.change({
              widget.robot: {'do_not_pick': v},
            }),
          ),
          Wrap(spacing: 8, children: [
            if (numbers != null)
              TextButton(
                onPressed: () => navigator.push(MaterialPageRoute<void>(
                    builder: (_) => TeamNumbersPage(numbers))),
                child: const Text('Team page'),
              ),
            if (widget.onCompare case final compare?)
              TextButton(
                onPressed: () {
                  navigator.pop();
                  compare(widget.robot);
                },
                child: const Text('Compare'),
              ),
          ]),
        ],
      ),
    );
  }
}
