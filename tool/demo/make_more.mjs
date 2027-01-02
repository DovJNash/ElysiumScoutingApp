// Makes lib/demo/pretend_more.dart: what V3.3 adds to the pretend data of the
// test app. Other teams that share their forms and give scouts, and the
// pretend FTC event of the local copy:
//   node tool/demo/make_more.mjs
// It is a file of its own, so the data that installed test apps already count
// on (pretend_data.dart) stays as it is.
import { readFile, writeFile } from "node:fs/promises";

const json = async (file) => JSON.parse(await readFile(file, "utf8"));
const text = await readFile("lib/demo/pretend_data.dart", "utf8");
const data = JSON.parse(text.slice(text.indexOf("r'''") + 4, text.lastIndexOf("'''")));

// --- FRC: 1690 and 5990 share, and give scouts for the shared plan ----------
const names = {
  "o-s1": "Noa", "o-s2": "Yuval", "o-s3": "Shir", "o-s4": "Omer", "o-s5": "Gal", "o-s6": "Lior",
};
const people = [
  { id: "o-leader", name: "Dana", role: "Leader", team: 1690 },
  { id: "q-leader", name: "Amit", role: "Leader", team: 5990 },
  { id: "q-s1", name: "Rotem", role: "Strategy", team: 5990 },
  { id: "q-s2", name: "Tal", role: "Scouter", team: 5990 },
  { id: "q-s3", name: "Ziv", role: "Scouter", team: 5990 },
];

const robots = data.pages[`/event/${data.event}/teams/simple`].map((t) => t.team_number);
/** One of our forms, about another robot, by someone of another team. */
function copy(form, robot, [id, name]) {
  const key = form.ID ? "ID" : "id";
  const mark = `${form[key].slice(0, 1)}-more-${robot}-${id}`;
  return {
    ...form,
    [key]: mark,
    uniqueKey: mark,
    teamNum: robot,
    scouterId: id,
    scouterName: name,
  };
}
const leaders = [["o-leader", "Dana"], ["q-s1", "Rotem"]];
const others = (forms) => {
  const seen = new Set(forms.map((f) => f.teamNum));
  return robots
    .filter((r) => !seen.has(r) && r !== 1937)
    .slice(0, 12)
    .map((r, i) => copy(forms[i % forms.length], r, leaders[i % 2]));
};

// --- FTC: the event of the local copy ----------------------------------------
const event = "2627-ILCMP", ours = 9662, other = 12016, next = 11;
const scout = await json("tool/local_server/ftc_matches.json");
const offline = await json("assets/offline/ftc_snapshot.json");
const name = (number) => offline.teams.find((t) => t.number === number).name;
const quals = new Map(
  scout.matches.filter((m) => m.level === "Quals").map((m) => [m.id, m]),
);
const ftcPeople = [
  { id: "f-leader", name: "FTC Leader", role: "Leader", team: ours },
  { id: "f-strategy", name: "FTC Strategy", role: "Strategy", team: ours },
  { id: "f-scouter", name: "FTC Scouter", role: "Scouter", team: ours },
  { id: "g-leader", name: "Maya", role: "Leader", team: other },
  { id: "g-s1", name: "Ido", role: "Scouter", team: other },
  { id: "g-s2", name: "Roni", role: "Scouter", team: other },
];
const played = [], later = [];
let turn = 0;
for (const f of await json("build/preview/ftc_forms.json")) {
  const at = new Date(Date.parse(quals.get(f.match).started) + 240000).toISOString();
  // The local copy has the Leader scout two robots; here another team does.
  const by = f.by === "f-leader" ? ["g-s1", "g-s2"][turn++ % 2] : f.by;
  const id = `fm-${f.match}-${f.row.teamNum}-${by}`;
  const row = {
    ...f.row,
    ID: id,
    uniqueKey: id,
    competition: event,
    scouterId: by,
    scouterName: ftcPeople.find((p) => p.id === by).name,
    createdAt: at,
    updated_at: at,
  };
  if (f.match < next) played.push(row);
  else later.push({ kind: "match", match: f.match, row });
}
const assignments = [];
for (const [id, m] of quals) {
  const there = m.teams.map((t) => t.team);
  if (id < next || there.includes(ours)) continue;
  for (const [i, who] of ["f-scouter", "f-strategy"].entries()) {
    assignments.push({
      assigned_to: who,
      user_name: ftcPeople.find((p) => p.id === who).name,
      scout_team: ours,
      match_level: "qm",
      set_number: 1,
      match_number: id,
      team_number: there[i],
      kind: "scouting",
      shared: false,
    });
  }
}

const more = {
  names,
  people,
  teams: { 1937: "Elysium", 1690: "Orbit", 5990: "TRIGON" },
  sharing: [1690, 5990],
  pool: ["o-s1", "o-s2", "o-s3", "o-leader", "q-s1", "q-s2", "q-s3"],
  superScouting: others(data.superScouting),
  pit: others(data.pit),
  ftc: {
    event,
    next,
    nextAt: Math.floor(Date.parse(quals.get(next).scheduled) / 1000),
    people: ftcPeople,
    teams: { [ours]: name(ours), [other]: name(other) },
    sharing: [other],
    pool: ["g-s1", "g-s2"],
    scouting: played,
    superScouting: [],
    pit: [],
    later,
    assignments,
    scout: {
      events: offline.events["2027"].map((e) =>
        e.code === "ILCMP" ? { ...e, hasMatches: true } : e
      ),
      teams: scout.teams,
      matches: scout.matches,
    },
  },
};
const out = JSON.stringify(more);
if (out.includes("'''")) throw new Error("the text would end too early");
await writeFile(
  "lib/demo/pretend_more.dart",
  "// Made by tool/demo/make_more.mjs. Pretend forms; do not edit.\n" +
    "// ignore_for_file: lines_longer_than_80_chars\n" +
    `const pretendMoreJson = r'''\n${out}''';\n`,
);
console.log(
  `${more.superScouting.length} super and ${more.pit.length} pit forms of other teams, ` +
    `FTC: ${played.length} forms and ${later.length} later, ${assignments.length} assignments, ` +
    `${Math.round(out.length / 1024)} KB`,
);
