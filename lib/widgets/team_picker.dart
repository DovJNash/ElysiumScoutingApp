import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart' hide Text;
import 'package:cached_network_image/cached_network_image.dart';

import '../models/team_model.dart';
import '../services/auth_service.dart';
import '../services/tba_service.dart';
import '../services/locale_service.dart';
import '../theme/elysium_theme.dart';
import 'ftc_team_badge.dart';
import 'localized_text.dart';

class TeamLogo extends StatelessWidget {
  final TeamInfo team;
  final double size;

  const TeamLogo({super.key, required this.team, this.size = 44});

  /// Own logo for team 1937, otherwise The Blue Alliance avatar of this season
  /// and (if that does not exist) of the previous season.
  List<String> get _urls {
    if (team.logoUrl.isEmpty) return const [];
    final list = <String>[team.logoUrl];
    final year = RegExp(r'/avatar/(\d+)/').firstMatch(team.logoUrl);
    if (year != null) {
      final season = int.tryParse(year.group(1)!);
      if (season != null) {
        list.add(
          team.logoUrl.replaceFirst(
            '/avatar/$season/',
            '/avatar/${season - 1}/',
          ),
        );
      }
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    // FTC (V2.1): the logo the team's Leader uploaded, or the number.
    if (AuthService.instance.currentUser?.isFtc ?? false) {
      return FtcTeamBadge(teamNumber: team.number, size: size);
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fallback = Center(
      child: Text(
        '${team.number}',
        style: TextStyle(
          fontSize: size * 0.28,
          fontWeight: FontWeight.w700,
          color: Elysium.primary,
        ),
      ),
    );

    Widget content;
    if (team.number == 1937) {
      content = Padding(
        padding: EdgeInsets.all(size * 0.1),
        child: Image.asset(
          Elysium.iconAsset,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
        ),
      );
    } else if (_urls.isEmpty) {
      content = fallback;
    } else if (team.logoUrl.contains('thebluealliance.com/avatar/')) {
      // V1.5: Israeli teams' avatars are bundled in the app, so they show
      // without internet (and on the website offline); the others load
      // from The Blue Alliance.
      content = Image.asset(
        'assets/offline/avatars/${team.number}.png',
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) =>
            _NetworkAvatar(urls: _urls, fallback: fallback),
      );
    } else {
      content = _NetworkAvatar(urls: _urls, fallback: fallback);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: dark ? Elysium.darkRaisedNow : Elysium.surface2,
          border: Border.all(
            color: dark ? Elysium.darkBorderNow : Elysium.border,
          ),
          borderRadius: BorderRadius.circular(4),
        ),
        child: content,
      ),
    );
  }
}

class _NetworkAvatar extends StatefulWidget {
  final List<String> urls;
  final Widget fallback;
  const _NetworkAvatar({required this.urls, required this.fallback});

  @override
  State<_NetworkAvatar> createState() => _NetworkAvatarState();
}

class _NetworkAvatarState extends State<_NetworkAvatar> {
  int _i = 0;

  @override
  void didUpdateWidget(covariant _NetworkAvatar old) {
    super.didUpdateWidget(old);
    if (old.urls.first != widget.urls.first) _i = 0;
  }

  void _next() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _i++);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_i >= widget.urls.length) return widget.fallback;
    if (kIsWeb) {
      // The Blue Alliance does not allow other websites to download its
      // avatars (no CORS headers), so on the web the logo is shown with a
      // plain <img> element, which needs no permission.
      return Image.network(
        widget.urls[_i],
        key: ValueKey(widget.urls[_i]),
        fit: BoxFit.cover,
        webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
        errorBuilder: (_, __, ___) {
          _next();
          return widget.fallback;
        },
      );
    }
    return CachedNetworkImage(
      imageUrl: widget.urls[_i],
      imageBuilder: (context, provider) =>
          Image(image: provider, fit: BoxFit.cover),
      errorWidget: (_, __, ___) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _i++);
        });
        return widget.fallback;
      },
      placeholder: (_, __) => widget.fallback,
    );
  }
}

/// Searchable team list. Typing a number that is not in competitions.json
/// offers "scout it anyway", so a missing team never blocks a scouter.
class TeamPicker extends StatefulWidget {
  final CompetitionInfo competition;
  final ValueChanged<TeamInfo> onSelected;

  /// Back to the previous list (null: no back button).
  final VoidCallback? onBack;

  /// What the back button goes back to.
  final String backLabel;
  final Color accent;

  const TeamPicker({
    super.key,
    required this.competition,
    required this.onSelected,
    required this.onBack,
    this.backLabel = 'Competitions',
    this.accent = Elysium.primary,
  });

  @override
  State<TeamPicker> createState() => _TeamPickerState();
}

class _TeamPickerState extends State<TeamPicker> {
  String _query = '';

  /// Israel District teams: only they can be added by number (null while
  /// loading; empty when the list could not be loaded at all, then any
  /// number is allowed so scouting never gets stuck offline).
  Map<int, TbaTeam>? _district;

  @override
  void initState() {
    super.initState();
    _loadDistrict();
  }

  Future<void> _loadDistrict() async {
    final year = int.tryParse(
            RegExp(r'^\d{4}').stringMatch(widget.competition.id) ?? '') ??
        CompetitionRepository.seasons.last;
    // This season's district teams, and next season's (new teams already
    // play at off-season events).
    final teams = <TbaTeam>[];
    for (final y in [year, year + 1]) {
      var list = await TbaService.instance.cachedIsraeliTeams(year: y);
      if (list.isEmpty) {
        try {
          list = await TbaService.instance.israeliTeams(year: y);
        } catch (_) {}
      }
      teams.addAll(list);
    }
    if (!mounted) return;
    setState(() => _district = {for (final t in teams) t.number: t});
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final teams = widget.competition.teams.where((t) {
      if (q.isEmpty) return true;
      return '${t.number}'.contains(q) || t.name.toLowerCase().contains(q);
    }).toList();

    final typed = int.tryParse(q);
    final notListed = typed != null &&
        typed > 0 &&
        !widget.competition.teams.any((t) => t.number == typed);
    final district = _district;
    // Only Israel District teams can be scouted.
    final showUnlisted = notListed &&
        district != null &&
        (district.isEmpty || district.containsKey(typed));
    final outsideDistrict = notListed &&
        district != null &&
        district.isNotEmpty &&
        !district.containsKey(typed);

    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(
              bottom: BorderSide(color: Theme.of(context).dividerColor),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(8, 6, 16, 10),
          child: Column(
            children: [
              // The event name is already in the bar above.
              if (widget.onBack != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: Text(widget.backLabel),
                  ),
                ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    isDense: true,
                    hintMaxLines: 3,
                    hintText: LocaleService.instance.text(
                      'Search team number or name',
                    ),
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (showUnlisted)
                ElysiumCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  borderColor: widget.accent,
                  child: ListTile(
                    leading: const Icon(Icons.add_circle_outline_rounded),
                    title: Text(
                      'Team $typed (not in list)',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text('Scout it anyway'),
                    trailing: ElevatedButton(
                      onPressed: () {
                        final known = district[typed];
                        widget.onSelected(
                          known == null
                              ? TeamInfo.unlisted(typed)
                              : TeamInfo.fromTba(
                                  number: known.number,
                                  name: known.name,
                                  logoUrl: known.logoUrl.isNotEmpty
                                      ? known.logoUrl
                                      : TeamInfo.unlisted(typed).logoUrl,
                                ),
                        );
                      },
                      child: const Text('Next'),
                    ),
                  ),
                ),
              if (outsideDistrict)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Team $typed is not an Israel District team. '
                    'Only Israel District teams can be scouted.',
                    style: TextStyle(color: Elysium.mutedOf(context)),
                  ),
                ),
              ...teams.map(
                (team) => ElysiumCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    leading: TeamLogo(team: team),
                    title: Text(
                      '${team.number}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                    subtitle: team.name.isEmpty || team.name == '${team.number}'
                        ? null
                        : Text(team.name),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => widget.onSelected(team),
                  ),
                ),
              ),
              if (teams.isEmpty && !showUnlisted && !outsideDistrict)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      'No team found. Type the team number to add it.',
                      style: TextStyle(color: Elysium.muted),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
