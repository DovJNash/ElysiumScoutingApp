// A Postgres database that runs only on this computer (PGlite), set up with
// the app's real supabase_setup.sql. It answers database functions the way
// Supabase does. Never connects to the live project.
import { readFile } from "node:fs/promises";
import path from "node:path";
import { pathToFileURL } from "node:url";

// Not part of the app or of git: https://www.npmjs.com/package/@electric-sql/pglite
const pglite = path.resolve("build/pglite/pkg/package/dist");
const load = (file) => import(pathToFileURL(path.join(pglite, file)).href);

// What a Supabase project has before the setup file runs.
const prelude = `
  create role anon nologin;
  create role authenticated nologin;
  create role service_role nologin bypassrls;
  grant usage on schema public to anon, authenticated, service_role;
  create schema if not exists auth;
  create or replace function auth.uid() returns uuid language sql stable as
    $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  create or replace function auth.jwt() returns jsonb language sql stable as
    $$ select '{}'::jsonb $$;
  grant usage on schema auth to anon, authenticated, service_role;
  create schema if not exists extensions;
  create extension if not exists pgcrypto with schema extensions;
  create extension if not exists "uuid-ossp" with schema extensions;
  create publication supabase_realtime;
  set search_path = "$user", public, extensions;
`;

export async function openDatabase({ setup = "supabase_setup.sql" } = {}) {
  const { PGlite } = await load("index.js");
  const { pgcrypto } = await load("contrib/pgcrypto.js");
  const { uuid_ossp } = await load("contrib/uuid_ossp.js");
  const db = await PGlite.create({ extensions: { pgcrypto, uuid_ossp } });
  await db.exec(prelude);
  if (setup) await runSetup(db, setup);
  return db;
}

export async function runSetup(db, file = "supabase_setup.sql") {
  await db.exec(await readFile(file, "utf8"));
}

// One call at a time: PGlite is a single connection.
let queue = Promise.resolve();
const functions = new Map();

async function describe(db, name) {
  if (!functions.has(name)) {
    const { rows } = await db.query(
      `select p.proretset as set, p.prorettype = 'void'::regtype as void,
              coalesce(p.proargnames, '{}') as names,
              coalesce(p.proargmodes::text[], '{}') as modes,
              array(select format_type(t, null)
                    from unnest(p.proargtypes) with ordinality a(t, i)
                    order by i) as types
       from pg_proc p join pg_namespace n on n.oid = p.pronamespace
       where n.nspname = 'public' and p.proname = $1`,
      [name],
    );
    functions.set(name, rows);
  }
  return functions.get(name);
}

const httpStatus = { "28000": 403, "42501": 401, PT409: 409, "54000": 413, P0002: 500 };

async function call(db, name, args, google) {
  const given = Object.keys(args);
  const found = (await describe(db, name))
    .map((f) => {
      const names = f.names.filter((_, i) =>
        !f.modes.length || "ibv".includes(f.modes[i])
      );
      return { ...f, input: names.map((n, i) => [n, f.types[i]]) };
    })
    .find((f) => given.every((k) => f.input.some(([n]) => n === k)));
  if (!found) {
    return {
      status: 404,
      body: {
        code: "PGRST202",
        message: `Could not find the function public.${name}`,
      },
    };
  }
  const values = [];
  const parts = [];
  for (const key of given) {
    const type = found.input.find(([n]) => n === key)[1];
    const value = args[key];
    const list = type.endsWith("[]");
    if (value === null || value === undefined) values.push(null);
    else if (type === "jsonb" || type === "json") {
      values.push(JSON.stringify(value));
    } else values.push(list ? value : String(value));
    const cast = list ? type : `text::${type}`;
    parts.push(`"${key}" => $${values.length}::${cast}`);
  }
  const fn = `public."${name}"(${parts.join(", ")})`;
  const sql = found.set
    ? `select coalesce(json_agg(t), '[]'::json)::text as r from ${fn} t`
    : found.void
    ? `select ${fn}::text as r`
    : `select to_json(${fn})::text as r`;
  try {
    return await db.transaction(async (tx) => {
      await tx.exec(`set local role ${google ? "authenticated" : "anon"}`);
      if (google) {
        await tx.query("select set_config('request.jwt.claim.sub', $1, true)", [google]);
      }
      const { rows } = await tx.query(sql, values);
      if (found.void) return { status: 204 };
      return { status: 200, body: JSON.parse(rows[0].r ?? "null") };
    });
  } catch (e) {
    return {
      status: httpStatus[e.code] ?? 400,
      body: {
        code: e.code ?? "XX000",
        message: e.message,
        details: e.detail ?? null,
        hint: e.hint ?? null,
      },
    };
  }
}

/** Like POST /rest/v1/rpc/<name>: { status, body } (no body for void).
 *  [google]: the id (a uuid) of a pretend Google sign-in on the device. */
export function rpc(db, name, args = {}, google = null) {
  const result = queue.then(() => call(db, name, args ?? {}, google));
  queue = result.catch(() => {});
  return result;
}
