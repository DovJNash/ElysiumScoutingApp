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
assignments), apart from *Shared* in teams that take part in shared scouting.

| Role | Can do |
| --- | --- |
| **Scouter** | Match scouting, the schedule, and their own forms |
| **Strategy** | Everything a Scouter does, plus Super Scouting, pit scouting, the Data screen, the pick list and comparing teams |
| **Leader** | Everything, plus assignments, the team's own questions in the forms, form review and editing, and team settings |

Every account needs its team's code for that role (see
[Team access codes](#team-access-codes)). A new account needs either a password or a
Google account (V3; website and Android).

## New in V3.3

- Shared scouting also has the Super and Pit forms of the other teams, and every shared form shows the
  first name and the team of its scout. Teams that said Yes in V3.2 are asked again, and until then
  they share what they agreed to.
- Shared assignments: the teams that share plan the scouting of an event together. Every Leader
  chooses which scouts to give, and the coordinators that an admin chose make the plan.
- FTC teams have shared scouting too, with other FTC teams.
- On Windows the app updates without black windows, and opens again by itself. The update to V3.3
  still runs the old way.

## New in V3.2

- The forms of a new game: write the questions in a list, load it in the form editor and publish
  (see "A new season" in [UPDATING.md](UPDATING.md)).
- A form that was sent always opens with the questions it was filled in with.
- Everybody writes in English. Accounts with a Hebrew name are asked for an English one. Game words
  (Fuel, Climb, Teleop, Playoffs) are English in the Hebrew app too.
- Signing in looks the same for FRC and FTC, "Sign up with Google" comes first, and an admin can
  create a Password Recovery Code for anybody.
- The Scouting page starts with your next match, and counters start at 0.
- Submitted forms: choose several scouts and teams at once.
- Assignments open on "By team member". The saved picture has the matches down and the scouts across,
  for Match or for Super Scouting, in Hebrew or English.
- Data: graphs, a Super Scouting summary of every team, and averages next to the numbers.
- Pick list: a new list is empty, and a tap adds a team.
- Compare: you choose what counts and in which order, and the app shows 1st, 2nd and 3rd.
- Shared scouting is only for teams that want it, in a section of its own. The rest of the app uses
  only the own team's forms.
- "Create competition" stands at the top of the list of events: a copy of a real event, or teams
  you choose.
- The season of 2025/26, match13 and the scout ratings are gone from the app.

## New in V3.1.4

- Pages, menus and forms end above the phone's own buttons, also the Send button.
- "Assign matches" on Home opens the assignments.
- An event that is over has no "up next" and nothing to assign.
- Matches have the same name everywhere, for example "Practice 2" and "Qualification 2".
- While writing a note in a form, the text gets the room of the buttons.
- Long team names are not cut in the middle, and gray texts are easier to read in dark mode.
- The sync warning shows only when a second try fails too.

## New in V3.1.3

- Auto-assign: of robots that need people equally, the one the team scouted least so far comes
  first. Match scouting and Super Scouting are counted apart.
- No "starts in about" for a match that was played. At an event where nobody moves the Nexus
  queue, its times are ignored and the schedule counts.

## New in V3.1.2

- Notifications on Android: an upcoming match of yours, new assignments and new versions.
  Match reminders also come without internet. Each one can be turned off in the profile.
- Works better without internet: a Wi-Fi without internet is noticed within 6 seconds, what is
  saved on the device shows at once, and the website keeps all the forms and field pictures.
- The match clock shows the same as the field, also in the pause before Teleop. It starts only
  with the button, and "Teleop starts now" sets it right.
- FTC points: a Hive tip belongs to the whole alliance, so a robot gets only the part its own
  balls can do (about one tip for 8 balls). The forms themselves stay as they were sent.
- The download of a new version goes on in another window, and a version that is already on the
  device is not downloaded again. The profile says when an installation did not finish.
- The saved pictures of the assignments and breaks are made for a phone: a row for every
  person and a column for every match, Super Scouting dark and normal scouting light, and
  the robots that nobody scouts at the bottom.
- The FTC field shows red on the left and blue on the right. Saved positions are the same.
- The match plans are gone. The match schedule and the pick list stay.

## New in V3.1.1

- Match lists, assignments and match cards show the name of each team under its number.
- The FTC match form: Hive tips come first, Autonomous no longer asks about the Flower and
  the Garden, and Pollen intake is gone. Forms that were already sent keep all their answers.
- The FTC starting position picture is turned a quarter to the left: red is on the right.

## New in V3.1

- The forms of a deleted account stay with the team, without the person's name or id.
- Forms that other teams see no longer hold the scout's id in any field.
- A forgotten password: a Leader makes a one-time code for a member (Leader tools > Access
  codes), an admin makes one for a Leader (Admin tools). It works for one hour, on the
  login screen under "Forgot your password?".
- A form that the device could not save says so, and stays open with its answers.
- Android has its own app ID and signing key, so phones see V3.1 as a new app: send every
  form in the old app, install V3.1, sign in, then remove the old app.

## New in V3

- FTC has its own scouting form for BIOBUZZ, a Strategy role, and the same screens as FRC.
- A home screen for every role, a pick list, match plans and comparing teams.
- The questions of the forms can be changed in the app.
- A picture of the robot from pit scouting, shown to the scouts in their forms.
- Practice competitions made from a real event.
- Shifts and breaks can be saved as an image.
- Signing up with Google, without a password.

## What's in the app

**Home and sections (V3).** The first screen of every role says what to do now: the
next match to scout, the forms that were not sent yet, and our next match with its plan.
Strategy members also see the top of the pick list. Leaders also see whose forms are
missing and which teams nobody has scouted. The sections (Home, Scout, Data, Strategy,
Event; for Scouters: Home, Scout, Event, My forms) are at the bottom of a phone and at
the side of a laptop. They hide while a form is open. The event stands in the blue bar,
and a tap on it changes the event.

**Match scouting.** One form per robot per match. It has four
steps, in FRC and in FTC (V3): Pre-match (did the robot come, and where it starts),
AUTO, Teleop and Endgame. A match clock shows the time of the period; the scout
moves on with *Next*. "Didn't see" is an answer too, and it changes no average. An event
that has not started yet cannot be scouted: use a practice competition for that.

Every answer is saved at once, so a form that was closed in the middle opens where it
was left. On the last step (FRC), *Send to Pit Scouting* tells the team's Strategy members and
Leaders that something unusual happened to the robot.

**Super Scouting.** One report per robot per match, written by an experienced scout:
driving, defense, fouls, general notes and conclusions.

**Pit scouting.** Choose a team on the event's pit map (from Nexus) or from the list,
then fill in its pit form. Teams already done are green on the map. The form takes a
picture of the robot (V3), and the scouts see it in their match and Super Scouting forms
at that event: one picture per robot, the newest one.

**Pit alerts.** When a scout sends a robot to Pit Scouting, every Strategy member and
Leader of the team gets an alert with the robot's pit circled on the map. The first one
who taps *Perform Pit Scouting* gets a pit form with one more question, "What
malfunctioned on the robot during this match?", and the alert closes for everyone else.

**The questions of the forms (V3).** The match, Super Scouting and pit forms are
changed in the app, without a new version of it. A Leader adds questions for the own
team and leaves out the ones that may be left out (Leader tools > Forms). An admin
changes the questions of every team and makes the forms of a new season (Admin tools).
The shared questions of the FRC match form of 2026 cannot be changed (V3).
A change reaches the other phones once it is published. See [Form files](#form-files).

**Picking a match.** Scouts pick from their to-do list (assigned matches), by match,
or by team. Match scouting and Super Scouting work the same way.

**Assignments.** Leaders assign scouts to robots, by hand or automatically. Automatic
assignment covers every robot and gives each scout shifts of a few matches in a row
with breaks in between. *Event > Assignments* shows everyone in the team who scouts
which robot in each match, or each person's shifts and breaks. *Save as image* makes a
picture of the shifts or of the breaks, to send to the team (V3).

**Shared scouting (V3.2: only for teams that want it).** A window asks a Leader whose team did
not choose yet: Yes or No, for the whole team. FRC teams share with FRC teams, and FTC teams with
FTC teams (V3.3).
- *Yes:* the team gets a section of its own, *Shared*, left of Strategy, with the Match, Super and Pit
  forms of all the teams that share (FTC: match forms). It opens after the own scouts sent 4 match
  forms at the event. Every form shows the first name and the team of its scout, never the whole name.
  *What is shared* explains it, and a Leader can stop there.
- *Yes in V3.2:* that question was only about match forms without names. Such a team shares only
  that until a Leader answers the new question.
- *Shared, Assignments (V3.3, Leaders):* one plan for the scouts of all the teams that share. Each
  Leader chooses which scouts to give. The coordinators of the event, whom an admin turns on in the
  Admin tools, assign them, by hand or automatically. What a scout's own team assigned always stays.
  The scouts see these matches in *Assigned to you* like any other.
- *No:* the app shows nothing about sharing. The server gives nothing of the team to other teams,
  and nothing of theirs to it, also the pictures of robots. An admin can turn it on again for the
  team in the Admin tools, which list the teams that said No.
- Everything outside *Shared* (Data, pick list, Compare, assignments) is only from the own team.
- A team that did not answer yet stays as it was before V3.2.

**Teams and forms.**
- *Core form:* every team gets the questions an admin publishes, and a Leader can only
  leave out the ones marked for it. The questions a Leader adds, and their answers, stay
  with the team (V3).
- *New teams:* a team that is not set up asks to be added from the sign-up screen,
  with its own codes; an admin approves it in Admin tools.
- *Admins* (table `app_admins`, added in the database) approve teams.

**Event (V2.2.5, before: Schedule).** Everything official about the event, for FRC and
FTC: the matches (with live queue times from Nexus), the teams,
the rankings with a choice of sorting, the playoff alliances and bracket, and the
assignments. A team opens its page: rank, place in the alliance (captain, choice 1,
choice 2), matches and, for Leaders and Strategy, every form sent about it. The bracket
is drawn for 8 alliances in FRC and 4 or 6 in FTC (`lib/models/playoffs.dart`); other
sizes show a list of matches. On a laptop the rankings are a table, and a click on a
header sorts by it (V3).

Every list of matches begins with the next match (V3): practice matches and what
was played are folded above it. On a laptop the matches and the assignments are tables,
red on one side and blue on the other (`lib/widgets/match_list.dart`).

**Strategy (V3).** For Strategy members and Leaders. The pick list also works
without internet, and is sent when there is a connection.
- *Pick list:* the teams we want in our alliance, best first (V3.2). A new list is empty. A tap on a
  team below adds it to our order, which the team then drags into place together, and all of them
  see the changes. A team can have notes and "do not pick". During alliance selection a tap takes a
  team off the list, and *Undo* brings it back.
- *Compare:* teams side by side (V3.2). Everybody chooses what counts, and drags it by importance;
  the app then shows who is 1st, 2nd and 3rd, with a score from 0 to 100.

**Practice competitions (V3).** *Create competition* stands at the top of the list of events, for
Leaders in FRC. A Leader picks a real event (*Select event*) and gets a copy of it, with its teams
and its schedule, or chooses the teams (V3.2). The practice forms are kept under the copy,
so they never mix with the real event. If the event has no matches yet, the app draws
them.

**Data.** Per team: fuel scored in AUTO and Teleop, fuel delivered, climb rate and
level, where the robot collects fuel, defense and driving. Teams are ranked by estimated
points per match. When several scouts scouted the same robot in the same match, that
match counts once, with the median of their answers; a team's numbers are the average
of its matches. Forms can be filtered by who submitted them and by team, and opened
in the form's own layout. Since V3 the numbers come from the questions of the form, so
a new question can have its number here too, and on a laptop the teams are a table that
is sorted by a click on a header.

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
- **Roles:** Scouter, Strategy (V3) and Leader, with their team's codes
  (`ftc_team_codes`). A team from before V3 has no Strategy code until its Leader sets
  one in Leader tools.
- **Screens (V3):** the same as FRC's, in FTC's colors: Home, Scout, Data, Strategy and
  Event.
- **The match form of BIOBUZZ (V3):** `assets/forms/ftc-2026-match-v3.json`
  (forms that were sent with an older version keep its file). The robot is a
  box that is dragged to where it starts: at a wall, on its own side of the field, not
  touching a Garden, a Flower or a parking area (`lib/models/robot_spot.dart`).
- **Super Scouting and pit scouting:** the tabs are there and say "Coming soon", because
  their questions are not made yet. Super Scouting can already be assigned.
- **Data:** only the forms of the own team; there is no all teams' data in FTC.
- **Official numbers:** Event > Rankings also sorts by OPR (and its AUTO and Teleop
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
- **Leader tools:** the team's codes, team members, assignments,
  auto-assign and clearing assignments, like FRC (FTC's own copies of the functions,
  `ftc_leader_*`, and the `ftc_match_assignments` table).
- **Offline:** like FRC. Everything loaded is kept on the device, and
  `assets/offline/ftc_snapshot.json` has the Israeli teams, every Israeli FTC event
  of this season (teams, matches, rankings) and the uploaded team logos, for a phone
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
  - `match13-proxy`: match13 predictions and team ratings, for versions before V3.2.

Main folders:

```
assets/forms    the form files that come with the app
lib/models      forms and their data (match, Super Scouting, pit)
lib/services    database, sync, server calls, assignments, alerts
lib/screens     one home screen per role
lib/widgets     forms, pickers, schedule, data screen, strategy, pit map
test/           unit and widget tests
tool/           deploy and admin scripts, and a copy of the app for one computer
```

### Form files

Since V3 the questions are not in the code but in form files (JSON), one for each form
and season. `lib/models/form_file.dart` reads them.

- The files of the 2026 games come with the app and are version 1:
  `assets/forms/frc-2026-match.json`, `frc-2026-super.json`, `frc-2026-pit.json` and
  `ftc-2026-match.json`.
- Newer versions are made and published in the app. They are kept in the database table
  `scouting_forms` (their pictures in `form_images`) and on every device. A published
  version never changes.
- Every submitted form remembers its version, so it opens with the questions it was
  filled in with. Forms from before V3 still open, and still count in the data.

A question is one of these:

| Kind | How it is answered |
| --- | --- |
| Counter | Big buttons that count up; can count AUTO and Teleop apart |
| Yes or no | Two buttons |
| Rating | From 1 to 5, with words for each level |
| One answer, several answers | A list to choose from |
| Place on the field | A tap on a picture |
| Robot on the field | A box that is dragged on a picture (V3) |
| Number, text | Typed |

Its words are in English and Hebrew. It can also have a hint, points (they add up to the
estimated points of a team), a number on the Data page, and a condition, so it is only
asked after a certain answer to another question. A question of the match form is asked
before, during or after the match.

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
| `MATCH13_API_KEY` | `match13-proxy` (versions before V3.2) | match13 |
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

Without Nexus the app still works; it just has no live times and no pit map.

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

When teams were added to the app's team list, give them codes too. `generate` takes the same
list as the app and makes the missing codes, and `add` writes SQL that adds only the teams
without a code (with `--ftc` for the FTC teams):

```
python tool/team_codes_admin.py generate
python tool/team_codes_admin.py add
```

Do not use `sql` or `push` for this: they also bring back the old code of a team whose Leader
changed it in the app. The files are ignored by git; keep them private.
Leaders can change their own team's codes in the app.

FTC teams have Scouter, Strategy (V3) and Leader codes in `ftc_team_codes`. The same tool makes them
with `--ftc`: `generate --ftc` lists the teams of `assets/ftc_israel_teams.json`, then
`push --ftc` (or `sql --ftc`) sends the codes. It makes the Scouter and Leader codes;
the team's Leader sets the Strategy code in the app.

### 3. Running and building

```
flutter pub get
flutter run                                     # on a connected phone or Windows
flutter test
flutter build apk --release                     # Android
flutter build windows --release                 # Windows
flutter build web --release --no-web-resources-cdn
```

Android releases are signed with the team's own key (V3.1). The key and its
`key.properties` are in the folder `elysium-signing` of the user who builds the releases,
never in this project; `ELYSIUM_SIGNING` can name another folder. Without them
`flutter build apk --release` stops. Keep a backup: without this key nobody can update the
installed apps.

Every push runs the code check, the tests and the database checks on GitHub
(`.github/workflows/tests.yml`).

The website is a Cloudflare Worker (`wrangler.jsonc`). `tool/deploy_web.ps1` builds
the website and deploys it. Build the website with `--no-web-resources-cdn`, so the
copy kept in the browser for offline use is complete.

iPhone builds need a Mac with Xcode (`flutter build ipa`).

### Trying the app without the live database (V3)

`tool/local_server` runs a copy of the whole app on one computer: the website, a local
database made from `supabase_setup.sql`, and pretend people. The live database is never
used. The copy shows a real event, moved in time so that it is being played now. It reads
those matches through the live `tba-proxy`, so it needs internet.

1. The local database is the npm package
   [`@electric-sql/pglite`](https://www.npmjs.com/package/@electric-sql/pglite). Unpack
   it so that the folder `build/pglite/pkg/package` exists.
2. Build the website for the copy, and start it from the project folder (with Node.js):

```
flutter build web --release --no-web-resources-cdn --dart-define=SUPABASE_URL=http://127.0.0.1:8770 --output build/web_v23
node tool/local_server/server.mjs
```

Each address is another person, already logged in: http://127.0.0.1:8770 is a Leader (and
admin), ports 8771 and 8772 are Strategy members, and 8773 is a Scouter. Ports 8774
(Leader), 8775 (Strategy) and 8776 (Scouter) are an FTC team (V3). Everything
starts from the beginning when the program is started again. The pretend forms are read
from `build/preview/forms.json`, which is not in git; without it the event has no forms.
Those of FTC are in `build/preview/ftc_forms.json`.

`node tool/local_server/check_setup.mjs` runs `supabase_setup.sql` twice on such a local
database and checks the functions that V3 added. Run it after changing that file.

### The test app (Android and Windows)

An app with a name and id of its own ("Elysium TEST"), so a phone or a PC can have it next
to the real app. The pretend event and forms are inside the app (`lib/demo`): it never reaches
the server, and a normal build has none of it.

```
bash tool/build_test_app.sh 1
```

The number is that of the test, so this makes `3.3.0-test.1`, in `build/test_app`. The test app
looks for newer test versions on GitHub and offers them; the real app never sees those. How to
publish one: [UPDATING.md](UPDATING.md#releasing-a-test-version).

It opens as `Demo Leader`. The others are `Demo Strategy 1`, `Demo Strategy 2` and
`Demo Scouter`. `FTC Leader`, `FTC Strategy` and `FTC Scouter` are an FTC team, and `Dana` (1690),
`Amit` (5990) and `Maya` (FTC) are Leaders of other teams that share. The password of all of them
is `demo`. What is sent stays on that phone.
The event begins again when the app is opened after more than three hours.
`tool/demo/make_data.mjs` records the pretend data from the local copy,
`tool/demo/make_more.mjs` adds the other teams and FTC (V3.3), and
`tool/demo/compare.dart` compares the answers with the real database functions.

### Updates

Android and Windows look for a newer version in this repository's GitHub releases, and offer
to download and install it. The website compares itself with the `version.json` that is
online, and loads the new version again.

## Changing the app and releasing a version

All steps are in [UPDATING.md](UPDATING.md): where things are in the code, what to check, how
to release, what to do when something goes wrong, and how to prepare a new season.
