// A copy of the whole app that runs only on this computer: the website build,
// a local database made from supabase_setup.sql, and pretend accounts. The
// live database is never used. Only public match data is read from outside.
//
//   node tool/local_server/server.mjs
//
// Each port is another pretend person, so they can be tried side by side:
//   8770 Leader (admin)   8771 and 8772 Strategy   8773 Scouter
//   8774 FTC Leader       8775 FTC Strategy        8776 FTC Scouter
//
// To check this program while another copy is in use, give the website folder
// and another first port: server.mjs build/web_v23 8870. Only for requests:
// the website is built for port 8770, so its pages would use the other copy.
//
// The FRC event is a real one, moved in time so that it is being played now.
// The FTC event is a pretend one, made from the FTC data that comes with the
// app (assets/offline/ftc_snapshot.json) and the matches of last season in
// ftc_matches.json: nothing is asked for it outside.
// Everything starts again from the beginning when this program is restarted.
import http from "node:http";
import { readFile } from "node:fs/promises";
import path from "node:path";
import { openDatabase, rpc } from "./db.mjs";
import { pretendData, pretendFtc } from "./pretend.mjs";

// The matches are those of a real event, played last season.
const EVENT = "2027iscmp", REAL = "2026iscmp";
const TEAM = 1937;
// Our match that starts soon after the program starts.
const NEXT = 37;
const NEXT_IN_MINUTES = 12;

// The championship of 2026/27, which has not been played yet, with the teams
// and matches of a division of last season's.
const FTC = { season: 2026, code: "ILCMP", key: "2627-ILCMP" };
const FTC_TEAM = 9662;
const FTC_NEXT = 11;

const root = path.resolve(process.argv[2] ?? "build/web_v23");
const first = Number(process.argv[3] ?? 8770);
const password = "local-test";
const people = {
  [first]: { id: "p-leader", name: "Demo Leader", role: "Leader" },
  [first + 1]: { id: "p-strategy1", name: "Demo Strategy 1", role: "Strategy" },
  [first + 2]: { id: "p-strategy2", name: "Demo Strategy 2", role: "Strategy" },
  [first + 3]: { id: "p-scouter", name: "Demo Scouter", role: "Scouter" },
  [first + 4]: { id: "f-leader", name: "FTC Leader", role: "Leader", ftc: true },
  [first + 5]: { id: "f-strategy", name: "FTC Strategy", role: "Strategy", ftc: true },
  [first + 6]: { id: "f-scouter", name: "FTC Scouter", role: "Scouter", ftc: true },
};

// A website that was built without the address of this copy would use the
// live database, so it is never served here.
const website = await readFile(path.join(root, "main.dart.js"), "utf8");
if (!website.includes("http://127.0.0.1:8770")) {
  console.error(
    `${root} was not built for the local copy. README.md has the command.`,
  );
  process.exit(1);
}

// --- Public match data, moved to now ---------------------------------------
const config = await readFile("lib/config/supabase_config.dart", "utf8");
const live = config.match(/defaultValue: '(https:[^']+)'/)[1];
const key = config.match(/defaultValue: '(sb_publishable[^']+)'/)[1];
const answers = new Map();

async function tba(where) {
  if (!answers.has(where)) {
    const r = await fetch(`${live}/functions/v1/tba-proxy`, {
      method: "POST",
      headers: {
        apikey: key,
        Authorization: `Bearer ${key}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ path: where.replace(EVENT, REAL) }),
      signal: AbortSignal.timeout(25000),
    });
    const text = (await r.text()).replaceAll(REAL, EVENT);
    if (!r.ok) return { status: r.status, body: text };
    answers.set(where, text);
  }
  return { status: 200, body: answers.get(where) };
}

const started = Date.now() / 1000;
const all = JSON.parse((await tba(`/event/${EVENT}/matches/simple`)).body);
const next = all.find((m) => m.comp_level === "qm" && m.match_number === NEXT);
const shift = Math.round(started + NEXT_IN_MINUTES * 60 - next.time);
const move = (t) => (t ? t + shift : t);
const day = (date) =>
  new Date(Date.parse(date) + Math.round(shift / 86400) * 86400000)
    .toISOString()
    .slice(0, 10);

/** The matches as the site would show them at this moment. */
function matchesNow() {
  const now = Date.now() / 1000;
  const isQual = (m) => m.comp_level === "qm";
  const over = (m) =>
    (isQual(m) ? m.time : m.actual_time ?? m.time) + shift + 180 < now;
  const qualsOver = all.every((m) => !isQual(m) || over(m));
  return all
    .filter((m) => isQual(m) || qualsOver)
    .map((m) => {
      const moved = {
        ...m,
        time: move(m.time),
        predicted_time: move(m.time),
        actual_time: move(m.time),
      };
      if (over(m)) return moved;
      const empty = (a) => ({ ...a, score: -1 });
      return {
        ...moved,
        actual_time: null,
        winning_alliance: "",
        alliances: {
          red: empty(m.alliances.red),
          blue: empty(m.alliances.blue),
        },
      };
    });
}

async function publicData(where) {
  if (where === `/event/${EVENT}/matches/simple`) {
    return { status: 200, body: JSON.stringify(matchesNow()) };
  }
  if (where === `/event/${EVENT}/alliances`) {
    const quals = matchesNow().filter((m) => m.comp_level === "qm");
    if (quals.some((m) => !m.actual_time)) return { status: 200, body: "[]" };
  }
  const answer = await tba(where);
  if (
    answer.status === 200 &&
    (where === "/events/2027/simple" || where === "/district/2027isr/events/simple")
  ) {
    // The dates of the real event, moved to now.
    const real = JSON.parse((await tba("/events/2026/simple")).body)
      .find((e) => e.key === EVENT);
    const events = JSON.parse(answer.body).map((e) =>
      e.key === EVENT
        ? { ...e, start_date: day(real.start_date), end_date: day(real.end_date) }
        : e
    );
    return { status: 200, body: JSON.stringify(events) };
  }
  // The practice matches come in a list of their own.
  if (
    answer.status === 200 && where === `/event/${EVENT}/matches/practice/simple`
  ) {
    const practice = JSON.parse(answer.body).map((m) => ({
      ...m,
      time: move(m.time),
      predicted_time: move(m.predicted_time),
      actual_time: move(m.actual_time),
    }));
    return { status: 200, body: JSON.stringify(practice) };
  }
  return answer;
}

// --- The pretend FTC event --------------------------------------------------
const ftcData = JSON.parse(await readFile("assets/offline/ftc_snapshot.json", "utf8"));
const ftcOld = JSON.parse(
  await readFile(new URL("ftc_matches.json", import.meta.url), "utf8"),
);
const ftcAll = ftcOld.matches;
const ftcTeamName = ftcData.teams.find((t) => t.number === FTC_TEAM).name;
const ftcNext = ftcAll.find((m) => m.level === "Quals" && m.id === FTC_NEXT);
const ftcShift = started * 1000 + NEXT_IN_MINUTES * 60000 - Date.parse(ftcNext.scheduled);
const ftcMove = (t) => (t ? new Date(Date.parse(t) + ftcShift).toISOString() : t);

/** The FTC matches as FTCScout would show them at this moment. */
function ftcMatchesNow() {
  const isQual = (m) => m.level === "Quals";
  const over = (m) => Date.parse(m.started) + ftcShift + 180000 < Date.now();
  const qualsOver = ftcAll.every((m) => !isQual(m) || over(m));
  return ftcAll
    .filter((m) => isQual(m) || qualsOver)
    .map((m) => {
      const moved = { ...m, scheduled: ftcMove(m.scheduled), started: ftcMove(m.started) };
      return over(m)
        ? moved
        : { ...moved, played: false, started: null, red: null, blue: null };
    });
}

/** Answers like the ftcscout-proxy function. */
function ftcPublicData({ kind, season, code, team }) {
  if (kind === "teams") return ftcData.teams;
  if (kind === "team") return ftcData.teams.find((t) => t.number === team) ?? null;
  if (kind === "events") {
    const today = new Date(started * 1000).toISOString().slice(0, 10);
    return (ftcData.events[season + 1] ?? []).map((e) =>
      e.season === FTC.season && e.code === FTC.code
        ? { ...e, start: today, end: today, hasMatches: true }
        : e
    );
  }
  const two = (year) => String(year % 100).padStart(2, "0");
  const key = `${two(season)}${two(season + 1)}-${code}`;
  if (kind === "event_teams") {
    return key === FTC.key ? ftcOld.teams : ftcData.event_teams[key] ?? [];
  }
  if (kind === "event_matches") {
    return key === FTC.key ? ftcMatchesNow() : ftcData.event_matches[key] ?? [];
  }
  return [];
}

// --- The database -----------------------------------------------------------
const db = await openDatabase();
await pretendData({
  db,
  rpc,
  people: Object.values(people).filter((p) => !p.ftc),
  password,
  event: EVENT,
  team: TEAM,
  matchesNow,
});
await pretendFtc({
  db,
  rpc,
  people: Object.values(people).filter((p) => p.ftc),
  password,
  event: FTC.key,
  team: FTC_TEAM,
  teamName: ftcTeamName,
  matchesNow: ftcMatchesNow,
});

// --- The website --------------------------------------------------------------
const types = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript",
  ".mjs": "text/javascript",
  ".json": "application/json",
  ".wasm": "application/wasm",
  ".png": "image/png",
  ".svg": "image/svg+xml",
  ".css": "text/css",
  ".ttf": "font/ttf",
  ".otf": "font/otf",
};

/** Signs the pretend person of this port in before the app starts. */
function signedIn(html, port) {
  const p = people[port];
  const saved = {
    // The app keeps the account per project; here that is "127".
    current_frc_user_v3_127: JSON.stringify({
      id: p.id,
      name: p.name,
      role: p.role,
      teamNumber: p.ftc ? FTC_TEAM : TEAM,
      teamName: p.ftc ? ftcTeamName : "Elysium",
      program: p.ftc ? "ftc" : "frc",
    }),
    elysium_offline_credentials: JSON.stringify({
      [p.name.toLowerCase()]: password,
    }),
    elysium_current_event_id: p.ftc ? FTC.key : EVENT,
    elysium_current_event_year: 2027,
  };
  const lines = Object.entries(saved).map(([k, v]) =>
    `if (!localStorage.getItem("flutter.${k}"))` +
    ` localStorage.setItem("flutter.${k}", ${JSON.stringify(JSON.stringify(v))});`
  );
  return html.replace("<head>", `<head><script>${lines.join("\n")}</script>`);
}

async function bodyOf(req) {
  const parts = [];
  for await (const part of req) parts.push(part);
  return JSON.parse(Buffer.concat(parts).toString("utf8") || "{}");
}

/** For checks only: how many requests of each kind were answered. */
const asked = {};
let offline = false;

/** A browser that was here before this start drops what it kept of the
 *  pretend data. */
function forgetOld(req, port) {
  const name = `start${port}`, start = Math.round(started);
  const cookies = (req.headers.cookie ?? "").split(/;\s*/);
  if (cookies.includes(`${name}=${start}`)) return {};
  // First an empty page: the app of before is still open in the tab and would
  // write its forms back.
  const closed = cookies.includes(`${name}=closing-${start}`);
  return {
    close: !closed,
    headers: {
      "Clear-Site-Data": '"storage"',
      "Set-Cookie": `${name}=${closed ? "" : "closing-"}${start}; Path=/; SameSite=Lax`,
    },
  };
}

function answer(port) {
  return async (req, res) => {
    const url = new URL(req.url, `http://127.0.0.1:${port}`);
    const send = (status, type, body, more = {}) => {
      res.writeHead(status, {
        ...more,
        "Content-Type": type,
        "Cache-Control": "no-store",
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "*, authorization",
        "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
      });
      res.end(body);
    };
    try {
      if (req.method === "OPTIONS") return send(200, "text/plain", "ok");
      if (url.pathname === "/__asked") {
        return send(200, "application/json", JSON.stringify(asked));
      }
      if (url.pathname === "/__offline") {
        offline = url.searchParams.get("on") === "1";
        return send(200, "text/plain", String(offline));
      }
      const [, fn] = url.pathname.match(/^\/rest\/v1\/rpc\/(\w+)$/) ?? [];
      const [, proxy] = url.pathname.match(/^\/functions\/v1\/([\w-]+)$/) ?? [];
      if (fn || proxy) {
        asked[fn ?? proxy] = (asked[fn ?? proxy] ?? 0) + 1;
        if (offline) return req.socket.destroy();
      }
      if (fn) {
        const r = await rpc(db, fn, await bodyOf(req));
        return send(
          r.status,
          "application/json",
          r.body === undefined ? "" : JSON.stringify(r.body),
        );
      }
      if (proxy === "tba-proxy") {
        const { path: where } = await bodyOf(req);
        const r = await publicData(where);
        return send(r.status, "application/json", r.body);
      }
      if (proxy === "ftcscout-proxy") {
        const r = ftcPublicData(await bodyOf(req));
        return send(200, "application/json", JSON.stringify(r));
      }
      if (proxy || req.method !== "GET") {
        return send(404, "application/json", '{"error":"Not in the local copy"}');
      }
      const name = url.pathname === "/"
        ? "index.html"
        : decodeURIComponent(url.pathname);
      const file = path.join(root, name);
      if (!file.startsWith(root + path.sep)) return send(403, "text/plain", "");
      // Always the newest build: no copy of an older one in the browser.
      if (name.endsWith("flutter_service_worker.js")) {
        return send(404, "text/plain", "");
      }
      const body = await readFile(file);
      if (name === "index.html") {
        const page = signedIn(body.toString("utf8"), port);
        const { close, headers } = forgetOld(req, port);
        return close
          ? send(
            200,
            types[".html"],
            '<!DOCTYPE html><meta http-equiv="refresh" content="0">',
            headers,
          )
          : send(200, types[".html"], page, headers);
      }
      return send(
        200,
        types[path.extname(file)] ?? "application/octet-stream",
        body,
      );
    } catch (e) {
      if (e.code !== "ENOENT") console.error(url.pathname, e.message);
      return send(e.code === "ENOENT" ? 404 : 500, "text/plain", "");
    }
  };
}

for (const port of Object.keys(people)) {
  http.createServer(answer(Number(port))).listen(Number(port), "127.0.0.1");
}
console.log(
  "Local copy: " +
    Object.entries(people)
      .map(([port, p]) => `${p.name} http://127.0.0.1:${port}`)
      .join("   "),
);
