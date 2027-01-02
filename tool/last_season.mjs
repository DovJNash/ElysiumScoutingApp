// Takes last season (FRC 2026 and FTC 2025/26) out of the database (V3.2).
// It is run once, by hand, and is not part of supabase_setup.sql:
//
//   node tool/last_season.mjs backup <file outside this project>
//   node tool/last_season.mjs check  <file>
//   node tool/last_season.mjs delete <file> --yes
//
// "backup" and "check" only read. "delete" checks the file again and removes
// exactly the rows that are in it, all or nothing. The file has names of
// scouts, so it is never kept in the project, which is public.
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const PROJECT = "ohvudupkcdubheylnemo";

// "2026isde1" and "2526-ILCMP". Not the practice copies that Leaders made
// ("2026isde1-practice-..."), nor the FTC season of now ("2627-ILSOM1").
export const LAST = "^(2026[a-z]+[0-9]*|2526-[A-Za-z0-9]+)$";

/** The tables with rows of an event, the ones that point to others first. */
export const TABLES = [
  ['public."Scouting"', "competition"],
  ['public."SuperScouting"', "competition"],
  ["public.pit_scouting", "competition"],
  ["public.robot_photos", "competition"],
  ["public.team_robot_photos", "competition"],
  ["public.match_assignments", "competition_id"],
  ["public.pick_list", "competition_id"],
  ["public.match_plans", "competition_id"],
  ["public.pit_alerts", "competition_id"],
  ["public.event_coordinators", "competition_id"],
  ["public.event_pool", "competition_id"],
  ["public.event_settings", "competition_id"],
  ["public.match_schedules", "competition_id"],
  ["public.competitions", "id"],
  ["public.ftc_scouting", "competition"],
  ["public.ftc_match_assignments", "competition_id"],
  ["public.ftc_pick_list", "competition_id"],
  ["public.ftc_match_plans", "competition_id"],
];

const md5 = (text) => createHash("md5").update(text, "utf8").digest("hex");

/** Rows of last season. A competition a Leader made stays, whatever its id. */
const isLast = (column) =>
  `(t.${column} ~ '${LAST}' and not exists (select 1 from public.competitions made` +
  ` where made.id = t.${column} and coalesce(made.created_by, '') <> ''))`;

/** [query] sends SQL and gives the rows of the answer. */
export async function backup(query) {
  const tables = {};
  for (const [table, column] of TABLES) {
    const rows = await query(
      `select to_jsonb(t)::text as row from ${table} t where ${isLast(column)} order by 1`,
    );
    tables[table] = rows.map((r) => r.row);
  }
  return { madeAt: new Date().toISOString(), last: LAST, tables };
}

/** The number and the content of every table, in the file and now. */
export async function check(query, saved) {
  if (saved.last !== LAST) throw new Error("This file is of another season.");
  const lines = [];
  for (const [table, column] of TABLES) {
    const rows = saved.tables[table];
    if (!Array.isArray(rows)) throw new Error(`The file has no ${table}.`);
    const now = await query(
      `select md5(to_jsonb(t)::text) as sum from ${table} t where ${isLast(column)}`,
    );
    const [{ others }] = await query(
      `select count(*)::int as others from ${table} t where not ${isLast(column)}`,
    );
    const same = now.map((r) => r.sum).sort().join() === rows.map(md5).sort().join();
    lines.push({ table, saved: rows.length, now: now.length, same, others });
  }
  return lines;
}

/** One statement: deletes the saved rows, or changes nothing at all. */
export function deleteStatement(saved) {
  const steps = TABLES.filter(([table]) => saved.tables[table].length).map(([table, column]) => {
    const sums = saved.tables[table].map((row) => `'${md5(row)}'`).join(",");
    const count = saved.tables[table].length;
    return `
  select count(*) into v_before from ${table} t where not ${isLast(column)};
  delete from ${table} t where ${isLast(column)}
    and md5(to_jsonb(t)::text) = any (array[${sums}]);
  get diagnostics v_gone = row_count;
  select count(*) into v_after from ${table} t where not ${isLast(column)};
  if v_gone <> ${count} or v_before <> v_after then
    raise exception 'Nothing was deleted: % rows of ${table.replaceAll('"', "")} are not ${count}', v_gone;
  end if;`;
  });
  return `do $last$
declare
  v_gone bigint;
  v_before bigint;
  v_after bigint;
begin${steps.join("")}
end
$last$;`;
}

export function insideProject(file) {
  const real = (p) => {
    const folder = path.dirname(path.resolve(p));
    return path.join(existsSync(folder) ? realpathSync(folder) : folder, path.basename(p));
  };
  const root = realpathSync(path.resolve(path.dirname(fileURLToPath(import.meta.url)), ".."));
  const from = path.relative(root, real(file));
  return !from.startsWith("..") && !path.isAbsolute(from);
}

// --- The live database, with the Supabase program that is signed in here ------
function live(file) {
  const run = (sql, write) => {
    const sqlFile = `${file}.sql`;
    writeFileSync(sqlFile, sql);
    try {
      const r = spawnSync("supabase", [
        "db", "query", `--remote=${PROJECT}`, write ? "--yes" : "--read-only",
        "--output-format", "json", "--agent", "no", "-f", sqlFile,
      ], { encoding: "utf8", maxBuffer: 1 << 30, shell: process.platform === "win32" });
      if (r.status !== 0) throw new Error(r.stderr || r.stdout || String(r.error));
      return r.stdout;
    } finally {
      rmSync(sqlFile, { force: true });
    }
  };
  return {
    query: async (sql) => {
      const answer = JSON.parse(run(sql, false));
      const rows = Array.isArray(answer) ? answer : answer.rows ?? answer.result ?? answer.data;
      if (!Array.isArray(rows)) throw new Error("The answer of the database was not understood.");
      return rows;
    },
    change: async (sql) => run(sql, true),
  };
}

const show = (lines) =>
  console.table(lines.map((l) => ({ ...l, same: l.same ? "yes" : "NO" })));

async function main([command, file, yes]) {
  if (!["backup", "check", "delete"].includes(command) || !file) {
    throw new Error("node tool/last_season.mjs backup|check|delete <file> [--yes]");
  }
  if (insideProject(file)) throw new Error("Choose a file outside this project: it has names.");
  const db = live(path.resolve(file));
  if (command === "backup") {
    if (existsSync(file)) throw new Error(`${file} is already there. Choose another name.`);
    writeFileSync(file, JSON.stringify(await backup(db.query), null, 1), { flag: "wx" });
  }
  const saved = JSON.parse(readFileSync(file, "utf8"));
  const lines = await check(db.query, saved);
  show(lines);
  if (lines.some((l) => !l.same)) {
    throw new Error("The file is not the same as the database. Make a new backup.");
  }
  if (command !== "delete") return console.log("The file and the database are the same.");
  if (yes !== "--yes") throw new Error("Nothing was deleted. Add --yes to delete these rows.");
  await db.change(deleteStatement(saved));
  const after = await backup(db.query);
  const left = Object.values(after.tables).flat().length;
  console.log(left ? `${left} new rows of last season are there now.` : "Last season is gone.");
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  main(process.argv.slice(2)).catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
}
