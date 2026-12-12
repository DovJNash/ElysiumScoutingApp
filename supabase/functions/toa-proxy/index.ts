// The Orange Alliance (FTC data, https://theorangealliance.org):
// Israeli FTC teams and events (V2.0), and since V2.1 an event's teams,
// matches and rankings for the schedule. The TOA key stays on the
// server (secret TOA_API_KEY); the app only sends which list it wants.

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

// What the app may ask for, as a TOA API path. Nothing else is passed on.
//   teams:  every team of a region             -> /team?region_key=ISR
//   team:   one team by number                 -> /team/13452
//   events: a region's events of a season      -> /event?season_key=2627&region_key=ISR
//   seasons: the list of seasons               -> /seasons
//   event_teams:    an event's teams           -> /event/2627-ISR-CMP/teams
//   event_matches:  an event's matches         -> /event/2627-ISR-CMP/matches
//   event_rankings: an event's rankings        -> /event/2627-ISR-CMP/rankings
const region = /^[A-Z]{2,6}$/;
const season = /^\d{4}$/;
const teamNumber = /^[1-9]\d{0,5}$/;
const eventKey = /^\d{4}-[A-Z]{2,6}-[A-Z0-9]{1,12}$/;
const eventParts: Record<string, string> = {
  event_teams: "teams",
  event_matches: "matches",
  event_rankings: "rankings",
};

function toaPath(body: Record<string, unknown>): string | null {
  switch (body.kind) {
    case "teams": {
      const r = String(body.region ?? "ISR");
      return region.test(r) ? `/team?region_key=${r}&count=500` : null;
    }
    case "team": {
      const n = String(body.team ?? "");
      return teamNumber.test(n) ? `/team/${n}` : null;
    }
    case "events": {
      const r = String(body.region ?? "ISR");
      const s = String(body.season ?? "");
      return region.test(r) && season.test(s)
        ? `/event?season_key=${s}&region_key=${r}`
        : null;
    }
    case "seasons":
      return "/seasons";
    case "event_teams":
    case "event_matches":
    case "event_rankings": {
      const e = String(body.event ?? "");
      return eventKey.test(e) ? `/event/${e}/${eventParts[String(body.kind)]}` : null;
    }
    default:
      return null;
  }
}

// Team and event lists change rarely: one TOA request per 10 minutes.
// Matches and rankings change during an event: once a minute.
const cacheMs = 600_000;
const liveCacheMs = 60_000;
const cache = new Map<string, { at: number; status: number; body: string }>();

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const apiKey = Deno.env.get("TOA_API_KEY") ?? Deno.env.get("toa_api_key");
  if (!apiKey) {
    return jsonResponse({ error: "TOA_API_KEY is not configured" }, 503);
  }

  let body: Record<string, unknown>;
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ error: "Request body must be valid JSON" }, 400);
  }
  const path = body && typeof body === "object" ? toaPath(body) : null;
  if (!path) {
    return jsonResponse({ error: "Unsupported request" }, 400);
  }

  const cached = cache.get(path);
  const maxAge = /\/(matches|rankings)$/.test(path) ? liveCacheMs : cacheMs;
  if (cached && Date.now() - cached.at < maxAge) {
    return new Response(cached.body, {
      status: cached.status,
      headers: corsHeaders,
    });
  }

  try {
    const ask = () =>
      fetch(`https://theorangealliance.org/api${path}`, {
        headers: {
          "X-TOA-Key": apiKey,
          "X-Application-Origin": "elysium1937.scouting.app",
          "Content-Type": "application/json",
        },
      });
    let response = await ask();
    // TOA limits how fast it may be asked: wait a moment and try once more.
    if (response.status === 429) {
      await response.body?.cancel();
      await new Promise((resolve) => setTimeout(resolve, 1500));
      response = await ask();
    }
    const text = await response.text();
    // Only answers are kept, never a refusal or an error.
    if (response.ok) {
      cache.set(path, { at: Date.now(), status: response.status, body: text });
    }
    return new Response(text, { status: response.status, headers: corsHeaders });
  } catch {
    return jsonResponse({ error: "TOA request failed" }, 502);
  }
});
