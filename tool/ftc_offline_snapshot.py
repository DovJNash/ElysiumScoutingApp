"""Builds assets/offline/ftc_snapshot.json (V2.2): the FTC data the app has
built in, from FTCScout (https://ftcscout.org): the Israeli teams, the
Israeli FTC events of every season the app shows, each event's teams (with
their rankings) and matches, the FTC team logos Leaders uploaded, and the
teams' own FIRST logos from FTCScout.
The app reads it when it is offline and this device has no saved copy, so
FTC works on a phone that was never online.

It asks the app's own ftcscout-proxy server function, so the bundle has
exactly what the app gets online.

    python -I tool/ftc_offline_snapshot.py

Run it before building a release, so the bundle is up to date.
"""

import base64
import json
import pathlib
import re
import sys
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "offline" / "ftc_snapshot.json"
FUNCTIONS = "https://ohvudupkcdubheylnemo.supabase.co/functions/v1"
PROXY = f"{FUNCTIONS}/ftcscout-proxy"
REST = "https://ohvudupkcdubheylnemo.supabase.co/rest/v1"
# The app's public (publishable) key, the same one the app ships with.
KEY = "sb_publishable_AHhfmLXxTMUmnJnuqEHk6A_A2Xv7-Gk"
# The app's seasons (CompetitionRepository.seasons): 2026 = 2025/26, 2027 =
# 2026/27. FTCScout numbers a season by the year it starts.
SEASONS = (2026, 2027)
# Event types that are not competitions (the app leaves them out too).
NOT_COMPETITIONS = {
    "Kickoff",
    "Workshop",
    "DemoExhibition",
    "VolunteerSignup",
    "InnovationChallenge",
}
HEADERS = {
    "apikey": KEY,
    "Authorization": f"Bearer {KEY}",
    "Content-Type": "application/json",
}


def ask(body, tries=5):
    data = json.dumps(body).encode()
    for attempt in range(tries):
        request = urllib.request.Request(PROXY, data=data, headers=HEADERS)
        try:
            with urllib.request.urlopen(request, timeout=40) as response:
                time.sleep(0.3)
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as error:
            if error.code == 404:
                return []
            if error.code in (429, 502) and attempt < tries - 1:
                time.sleep(3 + attempt * 3)
                continue
            raise
    raise RuntimeError("unreachable")


def event_key(season, code):
    """The app's key: (2026, "ILSOM1") -> "2627-ILSOM1"."""
    return f"{season % 100:02d}{(season + 1) % 100:02d}-{code.upper()}"


def team_logos():
    """The uploaded FTC team logos ({team: base64 PNG}), as the app reads them."""
    request = urllib.request.Request(
        f"{REST}/rpc/ftc_team_logos", data=b"{}", headers=HEADERS
    )
    with urllib.request.urlopen(request, timeout=40) as response:
        rows = json.loads(response.read().decode("utf-8"))
    return {str(r["team_number"]): r["image"] for r in rows if r.get("image")}


def scout_logos(teams):
    """The teams' FIRST logos from FTCScout ({team: base64 PNG})."""
    logos = {}
    for team in teams:
        url = team.get("avatar") or ""
        if not url.startswith("https://cdn.ftcscout.org/"):
            continue
        request = urllib.request.Request(url, headers={"User-Agent": "scouting-app"})
        try:
            with urllib.request.urlopen(request, timeout=40) as response:
                image = response.read(200_000)
        except urllib.error.URLError as error:
            print(f"  logo of {team['number']} failed: {error}", flush=True)
            continue
        if image.startswith(b"\x89PNG"):
            logos[str(team["number"])] = base64.b64encode(image).decode()
        else:
            print(f"  logo of {team['number']} is not a PNG", flush=True)
    return logos


OFFICIAL_LOGOS = "https://ftc-scoring.firstinspires.org/avatars/composed"
LOGO_IMAGES = "https://cdn.ftcscout.org/avatars"
ISRAEL_TEAMS = ROOT / "assets" / "ftc_israel_teams.json"


def official_logos(known):
    """Logos of the season's Israeli teams that are not in FTCScout's list of
    teams ({team: base64 PNG}). The FTC Events site says which logo each team
    has; FTCScout keeps the pictures. [known]: teams with a logo."""
    israeli = {
        t["number"] for t in json.loads(ISRAEL_TEAMS.read_text("utf-8"))["teams"]
    }

    def get(url):
        request = urllib.request.Request(url, headers={"User-Agent": "scouting-app"})
        with urllib.request.urlopen(request, timeout=40) as response:
            return response.read(3_000_000)

    logos = {}
    try:
        css = get(f"{OFFICIAL_LOGOS}/{SEASONS[-1]}.css").decode("utf-8")
    except (urllib.error.URLError, UnicodeDecodeError) as error:
        print(f"  official logos failed: {error}", flush=True)
        return logos
    for match in re.finditer(r"/avatars/composed/((\d+)_[0-9a-f-]+)", css):
        team = int(match.group(2))
        if team not in israeli or str(team) in known:
            continue
        try:
            image = get(f"{LOGO_IMAGES}/{match.group(1)}.png")
        except urllib.error.URLError as error:
            print(f"  official logo of {team} failed: {error}", flush=True)
            continue
        if image.startswith(b"\x89PNG") and len(image) < 200_000:
            logos[str(team)] = base64.b64encode(image).decode()
        else:
            print(f"  official logo of {team} is not a PNG", flush=True)
    print(f"{len(logos)} more logos from the FTC Events site", flush=True)
    return logos


def main():
    teams = ask({"kind": "teams"})
    if not isinstance(teams, list) or not teams:
        sys.exit(f"Teams failed: {teams}")
    snapshot = {
        "source": "FTCScout (ftcscout.org), via ftcscout-proxy",
        "built": time.strftime("%Y-%m-%d"),
        "teams": teams,
        "events": {},
        "event_teams": {},
        "event_matches": {},
        "logos": team_logos(),
        "scout_logos": scout_logos(teams),
    }
    snapshot["scout_logos"].update(official_logos(snapshot["scout_logos"]))
    print(
        f"{len(teams)} teams, {len(snapshot['logos'])} uploaded logos, "
        f"{len(snapshot['scout_logos'])} FTCScout logos",
        flush=True,
    )
    for year in SEASONS:
        season = year - 1
        events = ask({"kind": "events", "season": season})
        if not isinstance(events, list):
            sys.exit(f"Events of {season} failed: {events}")
        snapshot["events"][str(year)] = events
        competitions = [e for e in events if e.get("type") not in NOT_COMPETITIONS]
        print(f"{season}/{(season + 1) % 100}: {len(competitions)} events", flush=True)
        for event in competitions:
            key = event_key(season, event["code"])
            for kind in ("event_teams", "event_matches"):
                rows = ask({"kind": kind, "season": season, "code": event["code"]})
                if not isinstance(rows, list):
                    sys.exit(f"{kind} of {key} failed: {rows}")
                if rows:
                    snapshot[kind][key] = rows
            print(
                f"  {key}: {len(snapshot['event_teams'].get(key, []))} teams, "
                f"{len(snapshot['event_matches'].get(key, []))} matches",
                flush=True,
            )
    OUT.write_text(
        json.dumps(snapshot, ensure_ascii=False, separators=(",", ":")),
        encoding="utf-8",
    )
    print(f"Wrote {OUT.relative_to(ROOT)} ({OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
