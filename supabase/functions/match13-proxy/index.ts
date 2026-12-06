// match13 (https://www.match13.com): team ratings, match predictions and
// event simulations. The match13 API key stays on the server (secret
// MATCH13_API_KEY); the app only sends the event key and what it wants.
//
// match13 allows 60 requests a minute for the whole account, so the answers
// are kept in the match13_cache table: every phone reads the same copy, and
// match13 is asked again only when the copy is a minute old (one caller does
// it, the others get the copy meanwhile).

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

// Israeli events only (event keys like 2026isde1, 2026iscmp).
const allowedEventKey = /^(?:2026|2027)is[a-z0-9]{1,12}$/;
const allowedWhat = new Set(["matches", "teams", "sim"]);

const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
const dbHeaders = {
  apikey: serviceKey,
  Authorization: `Bearer ${serviceKey}`,
  "Content-Type": "application/json",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

type CacheRow = { status: number; body: string; fetched_at: string | null };

async function readCache(path: string): Promise<CacheRow | null> {
  const response = await fetch(
    `${supabaseUrl}/rest/v1/match13_cache?path=eq.${encodeURIComponent(path)}` +
      "&select=status,body,fetched_at",
    { headers: dbHeaders },
  );
  if (!response.ok) return null;
  const rows = (await response.json()) as CacheRow[];
  return rows[0] ?? null;
}

async function claim(path: string): Promise<boolean> {
  const response = await fetch(
    `${supabaseUrl}/rest/v1/rpc/match13_claim_refresh`,
    {
      method: "POST",
      headers: dbHeaders,
      body: JSON.stringify({ p_path: path }),
    },
  );
  if (!response.ok) return false;
  return (await response.json()) === true;
}

async function writeCache(path: string, status: number, body: string) {
  await fetch(`${supabaseUrl}/rest/v1/match13_cache?path=eq.${encodeURIComponent(path)}`, {
    method: "PATCH",
    headers: dbHeaders,
    body: JSON.stringify({
      status,
      body,
      fetched_at: new Date().toISOString(),
    }),
  });
}

function fromCache(row: CacheRow): Response {
  return new Response(row.body || "null", {
    status: row.status === 200 || row.status === 404 ? row.status : 503,
    headers: { ...corsHeaders, "X-Fetched-At": row.fetched_at ?? "" },
  });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "Method not allowed" }, 405);
  }

  const apiKey = Deno.env.get("MATCH13_API_KEY") ?? Deno.env.get("match13_api_key");
  if (!apiKey) {
    return jsonResponse({ error: "MATCH13_API_KEY is not configured" }, 503);
  }

  let eventKey: unknown;
  let what: unknown;
  try {
    ({ eventKey, what } = await request.json());
  } catch {
    return jsonResponse({ error: "Request body must be valid JSON" }, 400);
  }
  if (
    typeof eventKey !== "string" || !allowedEventKey.test(eventKey) ||
    typeof what !== "string" || !allowedWhat.has(what)
  ) {
    return jsonResponse({ error: "Unsupported request" }, 400);
  }
  const path = `/v1/events/${eventKey}/${what}`;

  let cached = await readCache(path);
  const fresh = cached?.fetched_at &&
    Date.now() - Date.parse(cached.fetched_at) < 60_000;
  if (cached && fresh) return fromCache(cached);

  if (!(await claim(path))) {
    // Someone else is asking match13 right now (or the minute's allowance
    // is used up): answer with the copy, or wait a moment for the new one.
    if (cached?.fetched_at) return fromCache(cached);
    await new Promise((resolve) => setTimeout(resolve, 2500));
    cached = await readCache(path);
    if (cached?.fetched_at) return fromCache(cached);
    return jsonResponse({ error: "Busy, try again" }, 503);
  }

  try {
    const response = await fetch(`https://actions.match13.com${path}`, {
      headers: {
        Authorization: `Bearer ${apiKey}`,
        Accept: "application/json",
      },
    });
    const body = response.status === 200 || response.status === 404
      ? await response.text()
      : "";
    if (response.status === 200 || response.status === 404) {
      await writeCache(path, response.status, body);
      return new Response(body || "null", {
        status: response.status,
        headers: corsHeaders,
      });
    }
    // 429 / 5xx: keep the old copy, try again next minute.
    await writeCache(path, cached?.status ?? 503, cached?.body ?? "");
    if (cached?.fetched_at) return fromCache(cached);
    return jsonResponse({ error: "match13 is not available" }, 503);
  } catch {
    if (cached?.fetched_at) return fromCache(cached);
    return jsonResponse({ error: "match13 request failed" }, 502);
  }
});
