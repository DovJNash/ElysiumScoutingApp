# Updating the app

How to change the app and get a new version to everyone without losing a form.
What the app does and how to set it up is in [README.md](README.md).

## Never do these

- **Never delete submitted forms**, also not old or test ones. All of them are real data.
- **Never run `supabase_reset.sql`** on the live database. It deletes every table.
- **Never lose the Android signing key** (the folder `elysium-signing` with
  `elysium-release.jks` and `key.properties`). Without it nobody can update the installed
  Android apps. Keep a private backup, and never put it in this project.
- **Never change the Android ID** `com.elysium1937.scouting`. Phones would see a different app.
- **Never commit** `.env`, `*.private.*` files, API keys, passwords or team codes. This
  repository is public. Also leave out `supabase/.temp/`, `.claude/` and the generated plugin
  files in `linux/`, `macos/` and `windows/`.

## Making a change

1. Start from the newest `main`, on a branch of its own.
2. Make the change. These are the usual places:

   | To change | Go to |
   | --- | --- |
   | The questions of a form | In the app, with the form editor (no new version needed) |
   | The FTC match form of every team | A new file in `assets/forms` with the next `version`, and its name in `bundled` in `lib/services/form_library.dart`. Never change the old file: the submitted forms need it to open |
   | Any text, or its Hebrew | `lib/services/locale_service.dart` |
   | Colors, fonts, the version on screen | `lib/theme/elysium_theme.dart` |
   | A page | `lib/screens` and `lib/widgets` |
   | Saving on the device, sending | `lib/services/local_db_*.dart`, `lib/services/sync_service.dart` |
   | The database | `supabase_setup.sql` |
   | Data from Blue Alliance, FTCScout, Nexus | `supabase/functions` |

3. Write a test for it in `test/`, or in `tool/local_server/check_setup.mjs` for the database.
4. Run the checks below, then try it in the local copy.

**Texts.** Every English text needs a Hebrew one that fits everybody (no male or female form).
Search for the English text first: the same key twice breaks the build. Fixed words: מנהל is
Leader, אדמין is admin. Game and match words (Fuel, Climb, Teleop, Playoffs...) stay in English in
Hebrew too: the list is in `lib/services/game_words.dart`, and a test checks it.

**Database.** `supabase_setup.sql` is one file that must be safe to run again and again. People
use older versions for weeks, so do not remove or rename a function or a column that those
versions still use. FTC has its own tables and functions (`ftc_` and then the FRC name):
change both.

**Saving.** Only say "saved" after the device really kept the form. On Windows `setString`
answers `false` when it fails and does not throw, so check its answer.

## Checking it

```
flutter analyze --no-fatal-infos lib test
flutter test
node tool/local_server/check_setup.mjs
```

GitHub runs the same three on every push. Then look at the change in the local copy, which
has pretend people and never touches the live database
([how to start it](README.md#trying-the-app-without-the-live-database-v3)). Look at a phone
width and a wide window, in Hebrew and English, light and dark.

If Windows says "Access denied" or "failed to delete a directory", the `build` folder is
marked read-only. This clears it:

```
attrib -R "build\*" /S /D
```

## Releasing a version

The order matters: **database, website, GitHub**. The Android and Windows apps look for updates
on GitHub, so publishing there offers the version to everyone at once. Do not release during an
event.

1. **Version.** Change `version:` in `pubspec.yaml` (also add 1 to the number after the `+`) and
   `Elysium.version` in `lib/theme/elysium_theme.dart`. Say what is new in the README.
2. **FTC offline data.** `python -I tool/ftc_offline_snapshot.py`, and look at what changed.
   New teams in the app's list need codes: see "Team access codes" in the README.
3. **Check** everything (above), commit, push to `main`, and wait for the green mark on GitHub.
4. **Database**, if `supabase_setup.sql` changed. Write down how many forms and accounts there
   are, run the file, and compare: no form may be missing. Deploy changed functions of
   `supabase/functions` now too.
5. **Build** from that same commit:

   ```
   flutter build apk --release
   flutter build windows --release
   flutter build web --release --no-web-resources-cdn
   ```

6. **Check the files.**
   - The APK has the ID `com.elysium1937.scouting`, the new version, and a certificate SHA-256
     that starts with `947d7e54` (`apksigner verify --print-certs`).
   - The Windows folder has `msvcp140.dll`, `vcruntime140.dll` and `vcruntime140_1.dll`. The
     build does not add them, and a PC without them cannot open the app.
7. **Website.** Deploy the build you just checked with `npx wrangler deploy`. Then its
   `version.json` shows the new version. (`tool/deploy_web.ps1` also works, but builds again.)
8. **GitHub release**, not a pre-release, with a tag like `v3.1.0`. The app finds its file by the
   end of the name, so keep these names:
   - `ElysiumScoutingApp-v3.1.0.apk`
   - `ElysiumScoutingApp-v3.1.0-windows-x64.zip`
   - `ElysiumScoutingApp-v3.1.0-web.zip`
9. **Try it.** Update a phone and a PC from the version before, and check that you are still
   signed in and the old forms are there.

The repository has to stay public: the apps read its releases without a login.

### Releasing a test version

The test app stands next to the real one and has pretend data, so nothing here touches the
database or the website.

1. Check everything, and commit and push the branch of the new version (not to `main`).
2. `bash tool/build_test_app.sh 1`, with the next number each time.
3. Publish it as a **pre-release**. That is what keeps it away from the real app:

   ```
   gh release create v3.2.0-test.1 --prerelease --target v3.2 --title "Elysium TEST: V3.2 test 1" --notes "..." \
     build/test_app/ElysiumScoutingApp-v3.2.0-test.1.apk \
     build/test_app/ElysiumScoutingApp-v3.2.0-test.1-windows-x64.zip
   ```

4. Check that `gh release list` still shows the real version as Latest. Installed test apps offer
   the new test by themselves.

### If something is wrong

- **Android and Windows** do not go back to a lower version. Fix it and release a higher one,
  for example 3.1.1.
- **Website:** `npx wrangler rollback` brings back the version before.
- **Database:** better fix it and run the file again than go back. Going from V3.1 back to the
  file of V3.0.0 keeps every form, but hides those of deleted accounts until the V3.1 file runs
  again, and deleting an account then deletes its forms.

### Notes for single versions

- **V3.3:** run the whole `supabase_setup.sql` before anybody gets the app. Windows apps up to V3.2
  update with their old script, which can stop at black windows: tell people with a PC to download
  the zip by hand that one time.
- **V3.1:** functions changed in many places, so run the whole `supabase_setup.sql`. Android has
  a new ID and key, so V3.1 is installed as a new app next to the old one. Everyone first sends
  the waiting forms in the old app, then installs V3.1, signs in, and removes the old app.
- **V3:** needs everything from the heading "V2.3: forms for any game" to the end of
  `supabase_setup.sql`. An older database takes the new forms without an error, but loses a
  team's own questions and turns "Didn't see" into 0.

## A new season

**The forms of a new game need no new version of the app.** An admin publishes them:

1. Write the questions in a list like `tool/forms/frc-2027-starter.txt` (its first lines explain
   the format), or change that one. It has English and Hebrew side by side.
2. Check it. This prints the line of every mistake, and else writes the three form files to
   `build/forms`:

   ```
   flutter test tool/make_forms.dart --dart-define=LIST=tool/forms/frc-2027-starter.txt
   ```

3. In the app: Scouting forms, "Every team", the season, and "Load from file" for Match, Super
   and Pit, with the list or a form file. It opens as a draft. Pictures of the field are chosen and
   marked there.
4. Look at it, change what is needed, and press Publish. Every phone gets it. Forms that were
   already sent stay as they were.

Until a form is published for the new game, its events use the questions of the last one.

**The app itself**, once a year:

1. Put the new year instead of the old one in these places (`test/v320_season_test.dart` prints
   the ones that were forgotten):
   - `CompetitionRepository.seasons` and the other years in `lib/models/team_model.dart`
   - `season` in `lib/config/supabase_config.dart` (the team logos)
   - the years in `lib/services/ftc_data_service.dart` and `lib/screens/auth_screen.dart`, and
     the texts with a year in `lib/services/locale_service.dart`
   - `SEASONS` in `tool/ftc_offline_snapshot.py`, and the events in `assets/offline`
   - `allowedEventKey` in the functions `match13-proxy` and `nexus-proxy`. `tba-proxy` allows
     the years up to 2029.
2. Keep the form files of older seasons. The submitted forms need them to open.
3. The FRC match form of 2026 has pages of its own (`isFrc2026Match`). A new game does not get
   them; it is shown from its form file.
