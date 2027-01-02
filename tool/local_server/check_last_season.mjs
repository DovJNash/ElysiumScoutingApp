// Tries tool/last_season.mjs on a database that is only on this computer:
//   node tool/local_server/check_last_season.mjs
import { openDatabase } from "./db.mjs";
import { backup, check, deleteStatement, insideProject, TABLES } from "../last_season.mjs";

let failed = 0;
const say = (name, ok, more) => {
  if (!ok) failed++;
  console.log(`${ok ? "ok  " : "FAIL"} ${name}${ok ? "" : ` ${JSON.stringify(more)}`}`);
};
const db = await openDatabase();
const query = async (sql) => (await db.query(sql)).rows;
const LAST = ["2026isde1", "2026isios", "2026iscmp", "2526-ILCMP"];
const KEPT = ["2027isde1", "2627-ILSOM1", "2026isde1-practice-ab12", "2026made", "practice-day"];

// A row in every table for every event, whatever columns the table has.
await db.exec(`insert into public.app_users (id, name, password, role, team_number, team_name)
  values ('u1', 'דנה', 'x', 'Leader', 1937, 'Elysium')`);
await db.exec(`insert into public.ftc_users (id, name, password, role, team_number, team_name)
  values ('u1', 'נועם', 'x', 'Leader', 9662, 'Apollo')`);
const order = [...TABLES].sort(([a], [b]) =>
  (b === "public.competitions") - (a === "public.competitions")
);
let n = 0;
async function add(table, column, event) {
  const name = table.replace("public.", "").replaceAll('"', "");
  const columns = await query(`select column_name as c, data_type as t, column_default as d,
      is_nullable = 'YES' as empty, is_identity = 'YES' as own
    from information_schema.columns where table_schema = 'public' and table_name = '${name}'`);
  const values = {};
  for (const { c, t, d, empty, own } of columns) {
    n++;
    if (c === column) values[c] = `'${event}'`;
    else if (c === "created_by" && name === "competitions") {
      values[c] = KEPT.slice(2).includes(event) ? "'u1'" : "null";
    } else if (["user_id", "assigned_to", "assigned_by"].includes(c)) values[c] = "'u1'";
    else if (c === "mime") values[c] = "'image/png'";
    else if (d !== null || empty || own) continue;
    else if (t === "text") values[c] = `'${c} "${n}" שלום'`;
    else if (t === "ARRAY") values[c] = "'{1,2}'";
    else if (t === "boolean") values[c] = "true";
    else if (t.startsWith("timestamp")) values[c] = "now()";
    else values[c] = String(1 + (n % 5000));
  }
  await db.exec(`insert into ${table} (${Object.keys(values).map((c) => `"${c}"`).join()})
    values (${Object.values(values).join()})`);
}
for (const [table, column] of order) {
  for (const event of [...LAST, ...KEPT]) await add(table, column, event);
}
const count = async (table, column, events) =>
  (await query(`select count(*)::int as n from ${table} where ${column} in (${
    events.map((e) => `'${e}'`).join()
  })`))[0].n;

say("a file in the project is refused",
  insideProject("backup.json") && insideProject("build/x/backup.json") &&
  !insideProject("../backup.json"));

const saved = JSON.parse(JSON.stringify(await backup(query)));
say("every table is saved, only with last season",
  TABLES.every(([t]) => saved.tables[t].length === LAST.length), saved.tables);
let lines = await check(query, saved);
say("the file is the same as the database", lines.every((l) => l.same), lines);
say("the other events are counted", lines.every((l) => l.others === KEPT.length), lines);

// Somebody changes a form after the backup.
await db.exec(`update public."Scouting" set "scouterName" = 'x' where competition = '2026isde1'`);
lines = await check(query, saved);
say("a changed form is noticed", lines.filter((l) => !l.same).length === 1, lines);
let error = "";
await db.exec(deleteStatement(saved)).catch((e) => (error = e.message));
say("and then nothing is deleted", error.includes("Nothing was deleted") &&
  (await count('public."SuperScouting"', "competition", LAST)) === LAST.length, error);

// A phone sends a form of last season after a new backup.
const again = await backup(query);
await add('public."Scouting"', "competition", "2026isios");
say("a form that came later is noticed", (await check(query, again)).some((l) => !l.same));
await db.exec(deleteStatement(again));
for (const [table, column] of TABLES) {
  const left = await count(table, column, LAST), kept = await count(table, column, KEPT);
  const late = table === 'public."Scouting"' ? 1 : 0;
  say(`${table}: last season is gone, the rest is there`,
    left === late && kept === KEPT.length, { left, kept });
}
const told = (await query("select kind, record_id from public.deleted_forms")).length;
say("phones are told about the match and Super forms", told === LAST.length * 2, told);
error = "";
await db.exec(deleteStatement(again)).catch((e) => (error = e.message));
say("a second time deletes nothing", error.includes("Nothing was deleted"), error);

console.log(failed ? `${failed} FAILED` : "ALL OK");
process.exit(failed ? 1 : 0);
