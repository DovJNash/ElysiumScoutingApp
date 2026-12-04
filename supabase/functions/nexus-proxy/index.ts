// Live match schedule from Nexus (https://frc.nexus): queue and start times
// of the event's matches. The Nexus API key stays on the server
// (secret NEXUS_API_KEY); the app only sends the event key.

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

const allowedEventKey = /^(?:2026|2027)[a-z0-9]{2,16}$/;

// Many phones ask for the same event at once: answer them from one Nexus
// request every 15 seconds.
const cacheMs = 15_000;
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

  const apiKey = Deno.env.get("NEXUS_API_KEY") ?? Deno.env.get("nexus_api_key");
  if (!apiKey) {
    return jsonResponse({ error: "NEXUS_API_KEY is not configured" }, 503);
  }

  let eventKey: unknown;
  try {
    ({ eventKey } = await request.json());
  } catch {
    return jsonResponse({ error: "Request body must be valid JSON" }, 400);
  }
  if (typeof eventKey !== "string" || !allowedEventKey.test(eventKey)) {
    return jsonResponse({ error: "Unsupported event key" }, 400);
  }

  const cached = cache.get(eventKey);
  if (cached && Date.now() - cached.at < cacheMs) {
    return new Response(cached.body, {
      status: cached.status,
      headers: corsHeaders,
    });
  }

  try {
    const response = await fetch(
      `https://frc.nexus/api/v1/event/${eventKey}`,
      { headers: { "Nexus-Api-Key": apiKey } },
    );
    const body = await response.text();
    cache.set(eventKey, { at: Date.now(), status: response.status, body });
    return new Response(body, { status: response.status, headers: corsHeaders });
  } catch {
    return jsonResponse({ error: "Nexus request failed" }, 502);
  }
});
