// Pretend people, forms, assignments, a pick list and a match plan for the
// local copy (see server.mjs). The forms are in build/preview/forms.json,
// made with the app's own code; without that file the event starts empty.
import { readFile } from "node:fs/promises";

/** Teams nobody scouted yet, so the Leader's home has something. */
const UNSCOUTED = 3;
/** Teams on the pick list. */
const PICKS = 24;
/** The pretend Scouter's matches start here. */
const FROM = 30;
/** The pretend Scouter still has to send the forms from here on. */
const OPEN = 35;
/** An event of the year after the pretend one, open to every Israeli team. */
const NEXT_YEAR = "2027iscmp";
/** Matches of other scouts whose form did not arrive. */
const LATE = { "p-s2": [35], "p-s4": [28, 33] };

export async function pretendData(
  { db, rpc, people, password, event, team, matchesNow },
) {
  const scouts = [1, 2, 3, 4, 5, 6, 7].map((n) => ({
    id: `p-s${n}`,
    name: `Demo Scout ${n}`,
    role: "Scouter",
    team,
  }));
  const others = [1, 2, 3, 4, 5, 6].map((n) => ({
    id: `o-s${n}`,
    name: `Other Scout ${n}`,
    role: "Scouter",
    team: 1690,
  }));
  for (const p of [...people, ...scouts, ...others]) {
    await db.query(
      `insert into public.app_users (id, name, password, role, team_number, team_name)
       values ($1, $2, $3, $4, $5, $6)`,
      [p.id, p.name, password, p.role, p.team ?? team, p.team === 1690 ? "Orbit" : "Elysium"],
    );
  }
  const leader = people.find((p) => p.role === "Leader").id;
  const strategy = people.find((p) => p.role === "Strategy").id;
  const scouter = people.find((p) => p.role === "Scouter");
  await db.query("insert into public.app_admins (user_id) values ($1)", [leader]);

  const as = async (user, fn, args) => {
    const r = await rpc(db, fn, { p_user_id: user, p_password: password, ...args });
    if (r.status >= 300) console.error(fn, r.body);
    return r.body;
  };

  const quals = matchesNow()
    .filter((m) => m.comp_level === "qm")
    .sort((a, b) => a.match_number - b.match_number);
  const robots = (m) =>
    ["red", "blue"].flatMap((c) =>
      m.alliances[c].team_keys.map((k) => Number(k.slice(3)))
    );
  const next = quals.find((m) => !m.actual_time && robots(m).includes(team));

  // The other teams, those of the best alliances first.
  const scored = new Map();
  for (const m of quals.filter((m) => m.actual_time)) {
    for (const c of ["red", "blue"]) {
      for (const k of m.alliances[c].team_keys) {
        const t = Number(k.slice(3));
        scored.set(t, [...(scored.get(t) ?? []), m.alliances[c].score]);
      }
    }
  }
  const mean = (l) => l.reduce((a, b) => a + b, 0) / l.length;
  const order = [...scored]
    .filter(([t]) => t !== team)
    .sort((a, b) => mean(b[1]) - mean(a[1]))
    .map(([t]) => t);
  // The teams nobody scouts: none of the pick list or of our next match,
  // where Strategy needs the numbers.
  const hidden = new Set(
    order
      .slice(PICKS)
      .filter((t) => !next || !robots(next).includes(t))
      .slice(0, UNSCOUTED),
  );

  // Who scouts what: one scout per robot; the pretend Scouter takes the
  // first robot in the later matches. Nobody gets the hidden teams, or those
  // forms would be missing too; only the pretend Scouter has some to come.
  const rows = [];
  for (const m of quals) {
    robots(m).forEach((robot, i) => {
      if (robot === team) return;
      const by = i === 0 && m.match_number >= FROM ? scouter.id : `p-s${i + 1}`;
      if (hidden.has(robot) && (by !== scouter.id || m.actual_time)) return;
      rows.push({
        assigned_to: by,
        kind: "scouting",
        match_level: "qm",
        set_number: 1,
        match_number: m.match_number,
        team_number: robot,
      });
    });
  }
  const assigned = await rpc(db, "leader_set_match_assignments", {
    p_requester_id: leader,
    p_password: password,
    p_competition_id: event,
    p_rows: rows,
  });
  if (assigned.status >= 300) console.error("assignments", assigned.body);

  // --- Forms: those of the matches that are over, more as time passes -------
  let forms = [];
  try {
    forms = JSON.parse(await readFile("build/preview/forms.json", "utf8"));
  } catch {
    console.log("No pretend forms (build/preview/forms.json).");
  }
  // Forms that did not arrive: the Leader sees who they are missing from.
  const missing = (f) =>
    LATE[f.by]?.includes(f.match) ||
    (f.kind === "match" && f.by.startsWith("p-") && f.robot === 0 &&
      f.match >= OPEN);
  forms = forms.filter((f) =>
    f.row.teamNum !== team && !hidden.has(f.row.teamNum) && !missing(f)
  );
  const sent = new Set();
  const table = { match: "submit_scouting", super: "submit_super_scouting", pit: "submit_pit_scouting" };
  async function send() {
    const over = new Map(
      matchesNow()
        .filter((m) => m.comp_level === "qm" && m.actual_time)
        .map((m) => [m.match_number, m.actual_time]),
    );
    for (const [i, f] of forms.entries()) {
      const at = over.get(f.match);
      if (!at || sent.has(i)) continue;
      sent.add(i);
      const row = {
        ...f.row,
        competition: event,
        createdAt: new Date((at + 240) * 1000).toISOString(),
      };
      let by = f.by;
      if (f.kind === "match" && f.robot === 0 && f.match >= FROM && f.by === "p-s1") {
        by = scouter.id;
        row.scouterId = scouter.id;
        row.scouterName = scouter.name;
      }
      await as(by, table[f.kind], { p_row: row });
    }
  }
  await send();
  setInterval(() => send().catch((e) => console.error(e.message)), 30000).unref();

  // A few forms of an event next year, for the lists that have a year switch.
  const nextYear = forms.filter((f) =>
    f.kind === "match" && f.by.startsWith("p-") && f.match <= 3
  );
  for (const f of nextYear) {
    await as(f.by, table.match, {
      p_row: {
        ...f.row,
        ID: `next-${f.row.ID}`,
        uniqueKey: `next-${f.row.uniqueKey}`,
        competition: NEXT_YEAR,
      },
    });
  }

  // --- A pick list and a plan for our next match ------------------------------
  await as(strategy, "pick_list_sync", {
    p_competition: event,
    p_since: null,
    p_changes: order.slice(0, PICKS).map((robot, i) => ({
      robot,
      position: i + 1,
      ...(i === 1 ? { notes: "Talk to them about the climb." } : {}),
      ...(i === 4 ? { notes: "לבדוק אם המאסף תוקן." } : {}),
      ...(i === 7 ? { do_not_pick: true } : {}),
    })),
  });
  if (next) {
    await as(strategy, "match_plan_save", {
      p_competition: event,
      p_match: `qm${next.match_number}`,
      p_body: {
        text: "Autonomous: we start next to the Hub, the others from the trenches.\n" +
          "Teleop: one robot collects from the neutral zone all the time.\n" +
          "Climb with 25 seconds left.",
      },
      p_base: 0,
    });
  }
  console.log(
    `${sent.size} pretend forms and ${nextYear.length} of next year, ` +
      `${rows.length} assignments`,
  );
}

/** The pretend FTC people (ports 8774 to 8776) and who scouts what. */
export async function pretendFtc(
  { db, rpc, people, password, event, team, teamName, matchesNow },
) {
  for (const p of people) {
    await db.query(
      `insert into public.ftc_users (id, name, password, role, team_number, team_name)
       values ($1, $2, $3, $4, $5, $6)`,
      [p.id, p.name, password, p.role, team, teamName],
    );
  }
  const by = (role) => people.find((p) => p.role === role).id;

  // From our next matches on: the Scouter and the Strategy member each watch
  // a robot, in the matches our own team does not play.
  const rows = [];
  for (const m of matchesNow().filter((m) => m.level === "Quals" && !m.played)) {
    const robots = m.teams.map((t) => t.team);
    if (robots.includes(team)) continue;
    for (const [i, role] of ["Scouter", "Strategy"].entries()) {
      rows.push({
        assigned_to: by(role),
        kind: "scouting",
        match_level: "qm",
        set_number: 1,
        match_number: m.id,
        team_number: robots[i],
      });
    }
  }
  const assigned = await rpc(db, "ftc_leader_set_match_assignments", {
    p_requester_id: by("Leader"),
    p_password: password,
    p_competition_id: event,
    p_rows: rows,
  });
  if (assigned.status >= 300) console.error("FTC assignments", assigned.body);
  await ftcForms({ db, rpc, password, event, matchesNow });
  console.log(`FTC ${event}: team ${team}, ${rows.length} assignments`);
}

/** The pretend FTC match forms (build/preview/ftc_forms.json), each sent when
 * its match is over. */
async function ftcForms({ db, rpc, password, event, matchesNow }) {
  let forms = [];
  try {
    forms = JSON.parse(await readFile("build/preview/ftc_forms.json", "utf8"));
  } catch {
    console.log("no pretend FTC forms (build/preview/ftc_forms.json)");
  }
  const sent = new Set();
  async function send() {
    const over = new Map(
      matchesNow()
        .filter((m) => m.level === "Quals" && m.played)
        .map((m) => [m.id, Date.parse(m.started)]),
    );
    for (const [i, f] of forms.entries()) {
      const at = over.get(f.match);
      if (!at || sent.has(i)) continue;
      sent.add(i);
      const answer = await rpc(db, "ftc_submit_scouting", {
        p_user_id: f.by,
        p_password: password,
        p_row: {
          ...f.row,
          competition: event,
          createdAt: new Date(at + 240000).toISOString(),
        },
      });
      if (answer.status >= 300) console.error("FTC form", answer.body);
    }
  }
  await send();
  setInterval(() => send().catch((e) => console.error(e.message)), 30000).unref();
  console.log(`${sent.size} pretend FTC forms`);
}
