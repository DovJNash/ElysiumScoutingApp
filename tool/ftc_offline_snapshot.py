"""Builds assets/offline/toa_snapshot.json (V2.1): the Israeli FTC events of
every season the app shows, with each event's teams, matches and rankings,
as The Orange Alliance sends them, and the FTC team logos Leaders uploaded.
The app reads it when it is offline and this device has no saved copy, so
FTC works on a phone that was never online.

It asks the app's own toa-proxy server function (the TOA key stays on the
server), slowly, because TOA refuses requests that come too fast.

    python -I tool/ftc_offline_snapshot.py

Run it before building a release, so the bundle is up to date.
"""

import json
import pathlib
import sys
import time
import urllib.error
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "offline" / "toa_snapshot.json"
PROXY = "https://ohvudupkcdubheylnemo.supabase.co/functions/v1/toa-proxy"
# The app's public (publishable) key, the same one the app ships with.
KEY = "sb_publishable_AHhfmLXxTMUmnJnuqEHk6A_A2Xv7-Gk"
# The app's seasons (CompetitionRepository.seasons): 2026 = 2025/26, 2027 = 2026/27.
SEASONS = {2026: "2526", 2027: "2627"}


def ask(body, tries=6):
    data = json.dumps(body).encode()
    for attempt in range(tries):
        request = urllib.request.Request(
            PROXY,
            data=data,
            headers={"apikey": KEY, "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(request, timeout=40) as response:
                time.sleep(1.2)
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as error:
            if error.code == 429 and attempt < tries - 1:
                time.sleep(5 + attempt * 5)
                continue
            raise
    raise RuntimeError("unreachable")


def team_logos():
    """The uploaded FTC team logos ({team: base64 PNG}), as the app reads them."""
    request = urllib.request.Request(
        PROXY.replace("/functions/v1/toa-proxy", "/rest/v1/rpc/ftc_team_logos"),
        data=b"{}",
        headers={"apikey": KEY, "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=40) as response:
        rows = json.loads(response.read().decode("utf-8"))
    return {str(r["team_number"]): r["image"] for r in rows if r.get("image")}


def main():
    snapshot = {
        "source": "The Orange Alliance (theorangealliance.org), via toa-proxy",
        "built": time.strftime("%Y-%m-%d"),
        "events": {},
        "event_teams": {},
        "event_matches": {},
        "event_rankings": {},
        "logos": team_logos(),
    }
    print(f"{len(snapshot['logos'])} team logos", flush=True)
    for year, season in SEASONS.items():
        events = ask({"kind": "events", "region": "ISR", "season": season})
        if not isinstance(events, list):
            sys.exit(f"Events of {season} failed: {events}")
        snapshot["events"][str(year)] = events
        print(f"{season}: {len(events)} events", flush=True)
        for event in events:
            key = event["event_key"]
            for kind in ("event_teams", "event_matches", "event_rankings"):
                rows = ask({"kind": kind, "event": key})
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
