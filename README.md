# Elysium 1937 Scouting App

The scouting app of FRC team Elysium 1937. Scouts fill in forms on their phones during
an event, and the team's strategy members use the data to plan matches and alliance
selection. It runs on Android, Windows and the web, and works without internet.

Since V2.0 the app is also for FTC teams in Israel (see [FTC](#ftc)).

- Website: https://elysium-scouting.elysium-scouting-app.workers.dev
- Downloads: [GitHub releases](https://github.com/DovJNash/ElysiumScoutingApp/releases)

Built with Flutter and Supabase. The app is in English and Hebrew (right to left).

## Who does what

Every account belongs to a team. A team only sees its own forms (and its own
assignments), apart from the all-teams data screens.

| Role | Can do |
| --- | --- |
| **Scouter** | Match scouting, the schedule, their own forms |
| **Strategy** | Everything a Scouter does, plus Super Scouting, pit scouting and the Data screen |
| **Leader** | Everything, plus assignments, form review and editing, scout ratings and team settings |

A Scouter signs up without a code. Strategy and Leader accounts need their team's
access code (see [Team access codes](#team-access-codes)).

## What's in the app

**Match scouting.** One form per robot per match: Pre-match (start position),
Autonomous, Teleop (Hub active / Hub inactive) and Endgame. Counters can be tapped
to type an exact number. A match timer shows the time and period of the match; the
scout moves between pages with Next. On the last page, *Send to Pit Scouting* tells
the team's Strategy members and Leaders that something unusual happened to the robot.

**Super Scouting.** One report per robot per match, written by an experienced scout:
driving, defense, fouls, general notes and conclusions.

**Pit scouting.** Choose a team on the event's pit map (from Nexus) or from the list,
then fill in its pit form. Teams already done are green on the map.

**Pit alerts.** When a scout sends a robot to Pit Scouting, every Strategy member and
Leader of the team gets an alert with the robot's pit circled on the map. The first one
who taps *Perform Pit Scouting* gets a pit form with one more question, "What
malfunctioned on the robot during this match?", and the alert closes for everyone else.

**Picking a match.** Scouts pick from their to-do list (assigned matches), by match,
or by team. Match scouting and Super Scouting work the same way.

**Assignments.** Leaders assign scouts to robots, by hand or automatically. Automatic
assignment covers every robot and gives each scout shifts of a few matches in a row
with breaks in between. *Event > Assignments* shows everyone in the team who scouts
which robot in each match, or each person's shifts and breaks. An event's
coordinators see every team's scouts there, with a filter by team.

**Shared network (V2.2.1).** Teams scout an event together:
- *Shared plan:* each team's Leader picks the scouts the team gives to the event
  (Leader tools > Assignments > Shared plan). The event's coordinators, Leaders named
  by an admin, make one plan for all of them. Super Scouting stays with each team.
- *All teams' data:* a team gets every team's match forms at an event after its own
  scouts send 4 match forms there. Names are never shared, only the team number.
- *Core form:* every match question except the number of cycles and the notes is the
  same for all teams, so the shared numbers have no holes.
- *New teams:* a team that is not set up asks to be added from the sign-up screen,
  with its own codes; an admin approves it in Admin tools.
- *Admins* (table `app_admins`, added in the database) approve teams and name
  coordinators. *What is shared* (account menu) explains all of this.

**Event (V2.2.5, before: Schedule).** Everything official about the event, for FRC and
FTC: the matches (with live queue times from Nexus and match13 predictions), the teams,
the rankings with a choice of sorting, the playoff alliances and bracket, and the
assignments. A team opens its page: rank, place in the alliance (captain, choice 1,
choice 2), matches and, for Leaders and Strategy, every form sent about it. The bracket
is drawn for 8 alliances in FRC and 4 or 6 in FTC (`lib/models/playoffs.dart`); other
sizes show a list of matches.

**Own competitions.** Leaders can create a competition (practice days, off-season
events) from a checklist of the Israeli teams, or take the teams of any event on The
Blue Alliance, also from outside Israel. The app then makes a qualification schedule.

**Data.** Per team: fuel scored in Autonomous and Teleop, fuel delivered, climb rate and
level, where the robot collects fuel, defense and driving. Teams are ranked by estimated
points per match. When several scouts scouted the same robot in the same match, that
match counts once, with the median of their answers; a team's numbers are the average
of its matches. Forms can be filtered by who submitted them and by team, and opened
in the form's own layout.

**Offline.** Everything is saved on the device first and sent when there is a
connection. Schedules, teams, the pit map and all teams' forms of the last 3 events
are kept on the device; after the first download, only changed forms are downloaded.
The website keeps forms in the browser's IndexedDB (localStorage holds only about
5 MB) and a copy of itself, so it opens without internet too.

## FTC

FTC is made together with FTC team BTJ #13452 and has its own look (orange, with BTJ's
black and red). FRC or FTC is picked when the account is created; an FTC account opens
the FTC app every time and never sees FRC data. A name can be used only once, in FRC
or FTC.

- **Sign-up:** this season's Israeli FTC teams, as FIRST lists them
  ([FTC Events, region IL](https://ftc-events.firstinspires.org/2026/region/IL)),
  saved in `assets/ftc_israel_teams.json`. A team that is not listed types its number;
  the app looks it up on FTCScout and signs up with the number anyway.
- **Roles:** Scouter and Leader. Both need their team's code (`ftc_team_codes`).
- **Home (V2.1):** the same tabs as FRC. Leader: Data, Scout, Forms, Scout Ratings,
  Event. Scouter: Scout, Event, My forms. The tabs built on the forms say
  "Coming soon" until the FTC forms (match, pit and Super Scouting) are ready.
- **Data:** FRC's tabs; they wait for the FTC forms.
- **Official numbers:** Event > Rankings also sorts by OPR (and its Autonomous and Teleop
  parts) and by the alliance's average score, from FTCScout. A team's page adds the
  robot's own leave and park averages.
- **Logos (V2.2.4):** the logo a Leader uploaded, else the team's logo on FTCScout.
- **Events and schedule (V2.2):** the Israeli FTC events, their teams, matches
  (playoff alliances too) and rankings (Ranking Score, TB1, TB2, OPR), from
  [FTCScout](https://ftcscout.org) through `ftcscout-proxy`. FTC event keys are the
  season and FIRST's event code: `2627-ILSOM1` is South League Meet #1 of 2026/27.
- **Nexus (ftc.nexus):** at events that use Nexus, live queue times and the playoff
  alliances, through `nexus-proxy` (`program: "ftc"`, secret `NEXUS_FTC_API_KEY`).
  Nexus names FTC events by the season's first year and FIRST's event code
  (`2627-ILSOM1` → `2026ilsom1`).
- **Leader tools:** the Scouter and Leader codes, team members, assignments,
  auto-assign and clearing assignments, like FRC (FTC's own copies of the functions,
  `ftc_leader_*`, and the `ftc_match_assignments` table).
- **Offline:** like FRC. Everything loaded is kept on the device, and
  `assets/offline/ftc_snapshot.json` has the Israeli teams, every Israeli FTC event
  of both seasons (teams, matches, rankings) and the uploaded team logos, for a phone
  that was never online. Build it again before a release: `python -I tool/ftc_offline_snapshot.py`.
- **Team logos:** FTC has no team logos online, so a Leader uploads one (account
  menu > Team logo). Teams without one show their number.

FTC accounts are in their own tables (`ftc_users`, `ftc_sessions`, `ftc_team_codes`,
`ftc_team_logos`), separate from FRC's.

## How it works

- **The app** (`lib/`) keeps all forms in a local database (`local_db_service.dart`).
  `sync_service.dart` uploads new forms. `data_repository.dart` downloads only forms
  that changed since the last time, once a minute, plus a full download every 12 hours.
- **The database** is Supabase Postgres. The app never reads tables directly: every
  request is a database function that checks the account's password first (see
  `supabase_setup.sql`).
- **Server functions** (`supabase/functions/`) hold the API keys, so they are never in
  the app:
  - `tba-proxy`: The Blue Alliance (events, teams, schedules, rankings, alliances), seasons 2015-2029.
  - `nexus-proxy`: Nexus (live queue times, pit map and pit addresses). FTC events
    go to ftc.nexus with the `NEXUS_FTC_API_KEY` secret.
  - `ftcscout-proxy`: FTCScout (FTC teams, events, matches and rankings). No key.
  - `toa-proxy`: The Orange Alliance, used by V2.0-V2.1.1 only. Delete it once
    no one uses those versions.
  - `match13-proxy`: match13 predictions and team ratings, with a shared cache.

Main folders:

```
lib/models      forms and their data (match, Super Scouting, pit)
lib/services    database, sync, server calls, assignments, alerts
lib/screens     one home screen per role
lib/widgets     forms, pickers, schedule, data screen, pit map
test/           unit and widget tests
tool/           deploy and admin scripts
```

## Setting it up

### 1. Supabase

1. Create a Supabase project.
2. In the SQL Editor, run all of `supabase_setup.sql`. It can be run again at any time:
   every change in it is additive, and it never deletes data.
   (`supabase_reset.sql` deletes everything, accounts included. Use it only to start over.)
3. Put the project's URL and publishable key in `lib/config/supabase_config.dart`.

### 2. API keys and server functions

Add the keys as secrets (Supabase dashboard > Edge Functions > Secrets):

| Secret | Used by | Where to get it |
| --- | --- | --- |
| `tba_api_key` | `tba-proxy` | [The Blue Alliance account page](https://www.thebluealliance.com/account) |
| `NEXUS_API_KEY` | `nexus-proxy` | [frc.nexus/api](https://frc.nexus/api) |
| `MATCH13_API_KEY` | `match13-proxy` | match13 |
| `TOA_API_KEY` | `toa-proxy` (V2.0-V2.1.1 only) | [The Orange Alliance account page](https://theorangealliance.org/account) |

Then deploy the functions from the project folder:

```
supabase login
supabase link --project-ref YOUR_PROJECT_REF
supabase functions deploy tba-proxy
supabase functions deploy nexus-proxy
supabase functions deploy match13-proxy
supabase functions deploy ftcscout-proxy
```

Without Nexus or match13 the app still works; it just has no live times, pit map or
predictions.

### Team access codes

Each team has its own Strategy and Leader codes, kept only in the database's private
`team_role_codes` table. Never put them in the app.

```sql
insert into public.team_catalog(team_number, team_name)
values (1937, 'Elysium')
on conflict (team_number) do update set team_name = excluded.team_name;

insert into public.team_role_codes(team_number, strategy_code, leader_code)
values (1937, 'A_STRATEGY_CODE', 'A_LEADER_CODE')
on conflict (team_number) do update set
  strategy_code = excluded.strategy_code,
  leader_code = excluded.leader_code;
```

For many teams, `tool/team_codes_admin.py` builds the list from TBA
(`python tool/team_codes_admin.py generate`), and turns the codes you enter into SQL
(`python tool/team_codes_admin.py sql`). Its files are ignored by git; keep them private.
Leaders can change their own team's codes in the app.

FTC teams have Scouter and Leader codes in `ftc_team_codes`. The same tool makes them
with `--ftc`: `generate --ftc` lists the teams of `assets/ftc_israel_teams.json`, then
`push --ftc` (or `sql --ftc`) sends the codes.

### 3. Running and building

```
flutter pub get
flutter run                                     # on a connected phone or Windows
flutter test
flutter build apk --release                     # Android
flutter build windows --release                 # Windows
flutter build web --release --no-web-resources-cdn
```

The website is a Cloudflare Worker (`wrangler.jsonc`). `tool/deploy_web.ps1` builds
the website and deploys it. Build the website with `--no-web-resources-cdn`, so the
copy kept in the browser for offline use is complete.

iPhone builds need a Mac with Xcode (`flutter build ipa`).

### Updates

The app checks `version.json` on the website. When a newer version is published there
(and on GitHub releases), Android and Windows offer to download and install it.

## Releasing a version

1. Change `version:` in `pubspec.yaml` and `Elysium.version` in
   `lib/theme/elysium_theme.dart`.
2. If `supabase_setup.sql` changed, run the new part on the database first.
   Update the FTC offline data: `python -I tool/ftc_offline_snapshot.py`.
3. `flutter test`, then build Android, Windows and the website.
4. Create a GitHub release with the APK, the Windows zip and the website zip.
5. Deploy the website (`tool/deploy_web.ps1`).
