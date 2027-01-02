// Makes lib/demo/pretend_data.dart: the pretend event and forms inside the
// test app (lib/demo/main.dart). First start a fresh local copy, then at once:
//   node tool/local_server/server.mjs build/web_v23 8870
//   node tool/demo/make_data.mjs http://127.0.0.1:8870
import { readFile, writeFile } from "node:fs/promises";

const from = process.argv[2];
// The matches are those of a real event, played last season.
const EVENT = "2027iscmp", REAL = "2026iscmp";
const NEXT = 37;
const SCOUTER = { id: "p-scouter", name: "Demo Scouter" };

async function post(url, body, headers = {}) {
  const r = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(30000),
  });
  if (!r.ok) throw new Error(`${url} ${JSON.stringify(body)}: ${r.status}`);
  return r.json();
}
const rpc = (fn, user, args = {}) =>
  post(`${from}/rest/v1/rpc/${fn}`, {
    p_user_id: user,
    p_password: "local-test",
    ...args,
  });

// --- Public match data: the whole event, not only what is over in the copy ---
const config = await readFile("lib/config/supabase_config.dart", "utf8");
const live = config.match(/defaultValue: '(https:[^']+)'/)[1];
const key = config.match(/defaultValue: '(sb_publishable[^']+)'/)[1];
const tba = (path) =>
  post(`${live}/functions/v1/tba-proxy`, { path }, {
    apikey: key,
    Authorization: `Bearer ${key}`,
  });
const pages = {};
for (const path of ["matches/simple", "matches/practice/simple", "rankings", "alliances"]) {
  pages[`/event/${EVENT}/${path}`] = JSON.parse(
    JSON.stringify(await tba(`/event/${REAL}/${path}`)).replaceAll(REAL, EVENT),
  );
}
const real = (await tba("/events/2026/simple")).find((e) => e.key === REAL);
const dates = (events) =>
  events.map((e) =>
    e.key === EVENT ? { ...e, start_date: real.start_date, end_date: real.end_date } : e
  );
for (const year of [2027]) {
  const events = dates(await tba(`/events/${year}/simple`))
    .filter((e) => e.country === "Israel");
  pages[`/events/${year}/simple`] = events;
  for (const path of [`/district/${year}isr/events/simple`, `/district/${year}isr/teams/simple`]) {
    pages[path] = dates(await tba(path).catch(() => []));
  }
  for (const e of events) {
    pages[`/event/${e.key}/teams/simple`] = await tba(`/event/${e.key === EVENT ? REAL : e.key}/teams/simple`)
      .catch(() => []);
  }
}

// --- What the copy has ---------------------------------------------------------
const shown = await post(`${from}/functions/v1/tba-proxy`, {
  path: `/event/${EVENT}/matches/simple`,
});
const quals = shown.filter((m) => m.comp_level === "qm");
const over = new Set(quals.filter((m) => m.actual_time).map((m) => m.match_number));
const nextAt = quals.find((m) => m.match_number === NEXT).time;
if (over.has(NEXT - 1)) throw new Error("Start the copy again first.");

const all = { p_since: null };
const scouting = [
  ...await rpc("team_scouting_since", "p-leader", all),
  ...await rpc("team_scouting_since", "o-s1", all),
];
const superScouting = await rpc("team_super_scouting_since", "p-leader", all);
const pit = await rpc("team_pit_scouting", "p-leader");

// The forms of the matches to come, with the same exceptions as in the copy.
const forms = JSON.parse(await readFile("build/preview/forms.json", "utf8"));
const known = new Set(scouting.map((r) => r.teamNum));
const later = forms
  .filter((f) =>
    f.kind !== "pit" && f.match && !over.has(f.match) && known.has(f.row.teamNum) &&
    !(f.kind === "match" && f.by.startsWith("p-") && f.robot === 0)
  )
  .map((f) => ({
    kind: f.kind,
    match: f.match,
    row: { ...f.row, competition: EVENT, scouterId: f.by },
  }));

const data = {
  event: EVENT,
  next: NEXT,
  nextAt,
  people: [
    { id: "p-leader", name: "Demo Leader", role: "Leader", team: 1937 },
    { id: "p-strategy1", name: "Demo Strategy 1", role: "Strategy", team: 1937 },
    { id: "p-strategy2", name: "Demo Strategy 2", role: "Strategy", team: 1937 },
    { ...SCOUTER, role: "Scouter", team: 1937 },
    ...[1, 2, 3, 4, 5, 6, 7].map((n) => (
      { id: `p-s${n}`, name: `Demo Scout ${n}`, role: "Scouter", team: 1937 }
    )),
    ...[1, 2, 3, 4, 5, 6].map((n) => (
      { id: `o-s${n}`, name: `Other Scout ${n}`, role: "Scouter", team: 1690 }
    )),
  ],
  scouting,
  superScouting,
  pit,
  later,
  assignments: await rpc("team_assignment_overview", "p-leader", {
    p_competition_id: EVENT,
  }),
  pickList: (await rpc("pick_list_sync", "p-strategy1", {
    p_competition: EVENT,
    p_since: null,
    p_changes: [],
  })).rows,
  plans: await rpc("match_plans_get", "p-leader", { p_competition: EVENT }),
  pages,
};
const text = JSON.stringify(data);
if (text.includes("'''")) throw new Error("The data has ''' in it.");
await writeFile(
  "lib/demo/pretend_data.dart",
  "// Made by tool/demo/make_data.mjs. Pretend forms; do not edit.\n" +
    "// ignore_for_file: lines_longer_than_80_chars\n" +
    `const pretendDataJson = r'''${text}''';\n`,
);
console.log(
  `${Math.round(text.length / 1024)} KB: ${scouting.length} match, ` +
    `${superScouting.length} super, ${pit.length} pit, ${later.length} later, ` +
    `${data.assignments.length} assignments, ${Object.keys(pages).length} pages`,
);
