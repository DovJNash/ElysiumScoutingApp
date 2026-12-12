// Live match schedule from Nexus (https://frc.nexus): queue and start times
// of the event's matches, and (V1.5) the event's pit map and pit addresses.
// The Nexus API key stays on the server (secret NEXUS_API_KEY); the app only
// sends the event key and what it wants: "status" (default), "map" or
// "pits".
//
// V2.1: FTC too (https://ftc.nexus, secret NEXUS_FTC_API_KEY), when the app
// sends program "ftc". FTC can also ask for "events" (no event key): the
// events Nexus has, to find the Israeli ones.

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

const allowedEventKey = /^(?:2026|2027)[a-z0-9]{2,16}$/;
const allowedFtcEventKey = /^[A-Za-z0-9-]{3,32}$/;

// Many phones ask for the same event at once: answer them from one Nexus
// request every 15 seconds (the pit map and addresses rarely change: every
// 5 minutes).
const cacheMs: Record<string, number> = {
  status: 15_000,
  map: 300_000,
  pits: 300_000,
  events: 600_000,
};
const nexusPath: Record<string, string> = {
  status: "",
  map: "/map",
  pits: "/pits",
  events: "",
};
const ftcOnly = new Set(["events"]);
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

  let eventKey: unknown;
  let kind: unknown;
  let program: unknown;
  try {
    ({ eventKey, kind, program } = await request.json());
  } catch {
    return jsonResponse({ error: "Request body must be valid JSON" }, 400);
  }
  const ftc = program === "ftc";
  const secret = ftc ? "NEXUS_FTC_API_KEY" : "NEXUS_API_KEY";
  const apiKey = Deno.env.get(secret) ??
    (ftc ? undefined : Deno.env.get("nexus_api_key"));
  if (!apiKey) {
    return jsonResponse({ error: `${secret} is not configured` }, 503);
  }
  kind = kind ?? "status";
  if (
    typeof kind !== "string" || !Object.hasOwn(nexusPath, kind) ||
    (!ftc && ftcOnly.has(kind))
  ) {
    return jsonResponse({ error: "Unsupported request" }, 400);
  }
  if (kind === "events") {
    eventKey = "";
  } else if (
    typeof eventKey !== "string" ||
    !(ftc ? allowedFtcEventKey : allowedEventKey).test(eventKey)
  ) {
    return jsonResponse({ error: "Unsupported event key" }, 400);
  }

  const cacheKey = `${ftc ? "ftc" : "frc"}:${kind}:${eventKey}`;
  const cached = cache.get(cacheKey);
  if (cached && Date.now() - cached.at < cacheMs[kind]) {
    return new Response(cached.body, {
      status: cached.status,
      headers: corsHeaders,
    });
  }

  try {
    const host = ftc ? "https://ftc.nexus" : "https://frc.nexus";
    const url = kind === "events"
      ? `${host}/api/v1/events`
      : `${host}/api/v1/event/${eventKey}${nexusPath[kind]}`;
    const response = await fetch(url, {
      headers: { "Nexus-Api-Key": apiKey },
    });
    const body = await response.text();
    cache.set(cacheKey, { at: Date.now(), status: response.status, body });
    return new Response(body, { status: response.status, headers: corsHeaders });
  } catch {
    return jsonResponse({ error: "Nexus request failed" }, 502);
  }
});
