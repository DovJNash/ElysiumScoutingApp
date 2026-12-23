// FTCScout (FTC data, https://ftcscout.org) for the app (V2.2): the Israeli
// FTC teams and events, and each event's teams (with their rankings) and
// matches. FTCScout needs no key, but it sends no CORS headers (the website
// could not ask it directly), and its matches carry every scoring detail:
// this function passes on only what the app shows, and shares one answer
// between the phones that ask at the same time.
//
// The app sends { kind, season, code, team }:
//   teams                    the Israeli teams
//   team          team       one team, by number
//   events        season     the Israeli events of a season (2026 = 2026/27)
//   event_teams   season code  an event's teams and their rankings
//   event_matches season code  an event's matches

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

const api = "https://api.ftcscout.org/rest/v1";
const region = "IL";
const eventCode = /^[A-Z0-9]{2,20}$/;

// Lists that rarely change: 10 minutes. An event's teams and matches change
// during the event: 1 minute (FTCScout's own cache is 1 minute too).
const cacheMs: Record<string, number> = {
  teams: 600_000,
  team: 600_000,
  events: 600_000,
  event_teams: 60_000,
  event_matches: 60_000,
};
const cache = new Map<string, { at: number; body: string }>();

type Row = Record<string, unknown>;

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

function team(row: Row) {
  return {
    number: row.number,
    name: row.name,
    city: row.city,
    country: row.country,
    avatar: row.avatar ?? null,
  };
}

function event(row: Row) {
  return {
    season: row.season,
    code: row.code,
    divisionCode: row.divisionCode ?? null,
    name: row.name,
    type: row.type,
    city: row.city,
    country: row.country,
    start: row.start,
    end: row.end,
    hasMatches: row.hasMatches ?? null,
  };
}

// The official numbers of a team that the app shows (V2.2.4): what it adds to
// its alliance (opr), what the robot did itself (…Individual), and its
// alliance's scores without penalties. The names differ between games: hive,
// garden and park are 2026/27; artifacts, pattern and base are 2025/26.
const numbersShown: Record<string, string[]> = {
  opr: [
    "autoPoints",
    "dcPoints",
    "autoHivePoints",
    "dcHivePoints",
    "dcGardenPoints",
    "dcFlowerPoints",
    "autoArtifactPoints",
    "dcArtifactPoints",
    "autoPatternPoints",
    "dcPatternPoints",
  ],
  avg: [
    "totalPointsNp",
    "autoLeavePointsIndividual",
    "autoParkPointsIndividual",
    "dcParkPointsIndividual",
    "dcBasePointsIndividual",
  ],
  min: ["totalPointsNp"],
  max: ["totalPointsNp"],
  dev: ["totalPointsNp"],
};

function numbers(stats: Row) {
  const out: Record<string, Record<string, number>> = {};
  for (const [group, keys] of Object.entries(numbersShown)) {
    const from = (stats[group] ?? null) as Row | null;
    out[group] = {};
    for (const key of keys) {
      const value = from?.[key];
      if (typeof value === "number" && Number.isFinite(value)) {
        out[group][key] = Math.round(value * 100) / 100;
      }
    }
  }
  return out;
}

function eventTeam(row: Row) {
  const stats = (row.stats ?? null) as Row | null;
  const opr = (stats?.opr ?? null) as Row | null;
  return {
    teamNumber: row.teamNumber,
    stats: stats
      ? {
        rank: stats.rank,
        rp: stats.rp,
        tb1: stats.tb1,
        tb2: stats.tb2,
        wins: stats.wins,
        losses: stats.losses,
        ties: stats.ties,
        dqs: stats.dqs,
        played: stats.qualMatchesPlayed,
        opr: opr?.totalPointsNp ?? null,
        numbers: numbers(stats),
      }
      : null,
  };
}

function match(row: Row) {
  const scores = (row.scores ?? null) as Row | null;
  const points = (side: string) =>
    ((scores?.[side] ?? null) as Row | null)?.totalPoints ?? null;
  return {
    id: row.id,
    level: row.tournamentLevel,
    series: row.series,
    played: row.hasBeenPlayed,
    scheduled: row.scheduledStartTime ?? null,
    started: row.actualStartTime ?? null,
    red: points("red"),
    blue: points("blue"),
    teams: ((row.teams ?? []) as Row[]).map((t) => ({
      team: t.teamNumber,
      alliance: t.alliance,
      station: t.station,
      surrogate: t.surrogate ?? false,
      noShow: t.noShow ?? false,
      // Playoffs only: Captain, FirstPick or SecondPick (V2.2.5).
      ...(row.tournamentLevel !== "Quals" && t.allianceRole
        ? { role: t.allianceRole }
        : {}),
    })),
  };
}

function request(body: Row): { path: string; shape: (data: unknown) => unknown } | null {
  const season = Number(body.season);
  const seasonOk = Number.isInteger(season) && season >= 2019 && season <= 2035;
  const code = typeof body.code === "string" ? body.code.toUpperCase() : "";
  const list = (shape: (row: Row) => unknown) => (data: unknown) =>
    Array.isArray(data) ? data.map((row) => shape(row as Row)) : [];
  switch (body.kind) {
    case "teams":
      return { path: `/teams/search?region=${region}&limit=1000`, shape: list(team) };
    case "team": {
      const number = Number(body.team);
      if (!Number.isInteger(number) || number <= 0 || number > 999999) return null;
      return { path: `/teams/${number}`, shape: (data) => team(data as Row) };
    }
    case "events":
      if (!seasonOk) return null;
      return {
        path: `/events/search/${season}?region=${region}&limit=1000`,
        shape: list(event),
      };
    case "event_teams":
    case "event_matches":
      if (!seasonOk || !eventCode.test(code)) return null;
      return body.kind === "event_teams"
        ? { path: `/events/${season}/${code}/teams`, shape: list(eventTeam) }
        : { path: `/events/${season}/${code}/matches`, shape: list(match) };
    default:
      return null;
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }
  let body: Row;
  try {
    body = await req.json();
  } catch {
    return jsonResponse({ error: "Request body must be valid JSON" }, 400);
  }
  const wanted = request(body ?? {});
  if (!wanted) return jsonResponse({ error: "Unsupported request" }, 400);

  const kind = String(body.kind);
  const cached = cache.get(wanted.path);
  if (cached && Date.now() - cached.at < cacheMs[kind]) {
    return new Response(cached.body, { headers: corsHeaders });
  }
  for (let attempt = 0; ; attempt++) {
    try {
      const response = await fetch(`${api}${wanted.path}`, {
        headers: { "User-Agent": "scouting-app (ftcscout-proxy)" },
      });
      if (response.status === 404) {
        return jsonResponse({ error: "Not found" }, 404);
      }
      if (response.status === 429 && attempt === 0) {
        await new Promise((r) => setTimeout(r, 1500));
        continue;
      }
      if (!response.ok) {
        return jsonResponse({ error: `FTCScout answered ${response.status}` }, 502);
      }
      const out = JSON.stringify(wanted.shape(await response.json()));
      // Only good answers are kept.
      cache.set(wanted.path, { at: Date.now(), body: out });
      return new Response(out, { headers: corsHeaders });
    } catch {
      if (attempt === 0) continue;
      return jsonResponse({ error: "FTCScout request failed" }, 502);
    }
  }
});
