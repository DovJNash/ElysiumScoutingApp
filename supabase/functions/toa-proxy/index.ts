// The Orange Alliance (FTC data, https://theorangealliance.org) for V2.0:
// Israeli FTC teams and events for FTC sign-up. The TOA key stays on the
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
const region = /^[A-Z]{2,6}$/;
const season = /^\d{4}$/;
const teamNumber = /^[1-9]\d{0,5}$/;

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
    default:
      return null;
  }
}

// Team and event lists change rarely: one TOA request per 10 minutes.
const cacheMs = 600_000;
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
  if (cached && Date.now() - cached.at < cacheMs) {
    return new Response(cached.body, {
      status: cached.status,
      headers: corsHeaders,
    });
  }

  try {
    const response = await fetch(`https://theorangealliance.org/api${path}`, {
      headers: {
        "X-TOA-Key": apiKey,
        "X-Application-Origin": "elysium1937.scouting.app",
        "Content-Type": "application/json",
      },
    });
    const text = await response.text();
    cache.set(path, { at: Date.now(), status: response.status, body: text });
    return new Response(text, { status: response.status, headers: corsHeaders });
  } catch {
    return jsonResponse({ error: "TOA request failed" }, 502);
  }
});
