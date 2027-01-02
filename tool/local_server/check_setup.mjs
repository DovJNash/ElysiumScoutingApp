// Runs supabase_setup.sql twice in a new local database (it must be
// rerunnable), then checks the functions since V2.3 with pretend accounts.
//   node tool/local_server/check_setup.mjs
import { openDatabase, rpc, runSetup } from "./db.mjs";

let failed = 0;
const check = (what, ok, more) => {
  if (!ok) failed++;
  const why = ok || more === undefined ? "" : ` → ${JSON.stringify(more).slice(0, 400)}`;
  console.log(`${ok ? "ok  " : "FAIL"} ${what}${why}`);
};

const db = await openDatabase({ setup: null });
for (const run of ["first run", "second run"]) {
  try {
    await runSetup(db);
    check(`supabase_setup.sql, ${run}`, true);
  } catch (e) {
    check(`supabase_setup.sql, ${run}`, false, `${e.message} (at ${e.position})`);
    process.exit(1);
  }
}

// Pretend people of two teams, with a pretend password.
const password = "local-test";
await db.query(
  `insert into public.app_users (id, name, password, role, team_number, team_name) values
   ('admin', 'Admin', $1, 'Leader', 1937, 'Elysium'),
   ('strat', 'Strategy', $1, 'Strategy', 1937, 'Elysium'),
   ('scout', 'Scout', $1, 'Scouter', 1937, 'Elysium'),
   ('other', 'Other', $1, 'Leader', 1690, 'Orbit')`,
  [password],
);
await db.exec("insert into public.app_admins (user_id) values ('admin')");
const as = (user, fn, args = {}) =>
  rpc(db, fn, { p_user_id: user, p_password: password, ...args });

// --- Forms -----------------------------------------------------------------
const form = {
  format: 1, program: "frc", season: 2026, kind: "match", version: 1,
  questions: [{ key: "shot", kind: "counter", en: "Balls shot" }],
};
let r = await as("strat", "scouting_form_publish", { p_body: form, p_base: 1, p_own_team: false });
check("only an admin publishes the shared form", r.body?.code === "42501", r);
r = await as("admin", "scouting_form_publish", { p_body: form, p_base: 1, p_own_team: false });
check("the first published version is 2", r.body?.version === 2 && r.body?.publishedBy === "Admin", r);
r = await as("admin", "scouting_form_publish", { p_body: form, p_base: 1, p_own_team: false });
check("an old version cannot overwrite a newer one", r.body?.code === "PT409", r);
r = await as("admin", "scouting_form_publish", { p_body: { ...form, questions: [] }, p_base: 2, p_own_team: false });
check("the shared form is never empty", r.body?.code === "22023", r);
r = await as("other", "scouting_form_publish", { p_body: form, p_base: 0, p_own_team: true });
check("a Leader publishes their own team's questions", r.body?.version === 1 && r.body?.team === 1690, r);
r = await as("scout", "scouting_forms_get", { p_after: 0 });
check("a team gets the shared form, not another team's questions", r.body?.length === 1 && r.body[0].team === 0, r);
r = await as("scout", "scouting_forms_get", { p_after: r.body[0].id });
check("only newer forms are sent", r.body?.length === 0, r);
r = await rpc(db, "scouting_forms_get", { p_user_id: "scout", p_password: "wrong", p_after: 0 });
check("a wrong password is refused", r.body?.code === "28000", r);

// --- Submitted forms ---------------------------------------------------------
const row = (id, extra = {}) => ({
  ID: id, uniqueKey: id, competition: "2026test", scouterId: "scout", scouterName: "Scout",
  teamNum: 254, matchNum: 1, matchLevel: "qm", matchSet: 1, startPos: "Hub", exitPos: "Moved",
  autoShoot: 5, autoIntake: 0, allianceCount: 0, neutralCount: 0, opponentCount: 0, teleopShoot: 20,
  teleopIntake: 0, robotShowed: true, fuelCountsAreRanges: false, autoCycles: 0, autoFuelsDelivered: 0,
  autoIntakeSpeed: 0, autoPerformance: 0, teleopCanShootMoving: false, teleopCycles: 0,
  teleopFuelsDelivered: 0, teleopIntakeSpeed: 0, teleopAccuracy: 0, teleopPerformance: 0,
  playedDefense: false, defenseRating: 0, dealtWithDefense: false, defenseResilience: 0, climbed: false,
  climbLevel: "", climbTimeSeconds: 0, doingDefence: 0, standDefence: 0, driverSkill: 6, notes: "",
  v4Data: "", durationSeconds: 60, createdAt: "2026-12-07T10:00:00Z", ...extra,
});
r = await as("scout", "submit_scouting", { p_row: row("old1") });
check("a phone with V2.2.5 still submits", r.body === true, r);
const filled = { formRef: "frc-2026-match-v2", answers: "{\"answers\":{}}", extraRef: "t1937", extraAnswers: "secret" };
r = await as("scout", "submit_scouting", { p_row: row("new1", filled) });
check("a V2.3 form is saved", r.body === true, r);
r = await as("scout", "team_scouting_since", { p_since: null });
const mine = r.body?.find((x) => x.ID === "new1");
check("the team gets its own answers back", mine?.formRef === filled.formRef && mine?.extraAnswers === "secret", mine);
r = await as("admin", "all_teams_scouting_since", { p_competition: "2026test", p_since: null });
check("other teams never get the team's own answers",
  r.body?.length === 2 && r.body.every((x) => !("extraAnswers" in x)) && r.body.some((x) => x.formRef === filled.formRef), r);
const saved = async (id) =>
  (await db.query(`select * from public."Scouting" where "ID" = $1`, [id])).rows[0];
r = await as("admin", "leader_edit_form", { p_kind: "match", p_row: row("new1", { notes: "fixed" }) });
let edited = await saved("new1");
check("a V2.2.5 Leader cannot wipe the answers of a V2.3 form",
  r.body?.code === "P0001" && edited.formRef === filled.formRef && edited.extraAnswers === "secret" && edited.notes === "", r);
r = await as("admin", "leader_edit_form", { p_kind: "match", p_row: row("old1", { notes: "fixed" }) });
edited = await saved("old1");
check("a V2.2.5 Leader still corrects a form of V2.2.5",
  r.body === true && !edited.formRef && edited.notes === "fixed" && edited.scouterId === "scout", edited);
r = await as("admin", "leader_edit_form", {
  p_kind: "match", p_row: row("new1", { ...filled, answers: "{\"answers\":{\"shot\":3}}", notes: "fixed", scouterId: "admin" }),
});
edited = await saved("new1");
check("a V2.3 Leader corrects a V2.3 form, and it keeps its scouter",
  r.body === true && edited.answers.includes("shot") && edited.notes === "fixed" && edited.scouterId === "scout", edited);
r = await as("other", "leader_edit_form", { p_kind: "match", p_row: row("new1") });
check("a Leader cannot edit another team's form", r.body?.code === "42501", r);

// --- Pick list ---------------------------------------------------------------
const list = (user, changes = [], since = null) =>
  as(user, "pick_list_sync", { p_competition: "2026test", p_since: since, p_changes: changes });
r = await list("scout");
check("a Scouter does not see the pick list", r.body?.code === "42501", r);
r = await list("strat", [{ robot: 254, position: 1, notes: "fast" }, { robot: 1678, position: 2 }]);
check("Strategy makes the list", r.body?.rows?.length === 2, r);
await list("admin", [{ robot: 254, position: 5 }]);
r = await list("strat", [{ robot: 254, do_not_pick: true }]);
const first = r.body.rows.find((x) => x.robot === 254);
check("changes of two people to one team are merged",
  first.position === 5 && first.do_not_pick && first.notes === "fast", first);
const since = r.body.now;
await db.exec("update public.pick_list set updated_at = updated_at - interval '1 minute'");
r = await list("admin", [], since);
check("only changes are sent", r.body?.rows?.length === 0, r);
r = await list("other");
check("another team has its own list", r.body?.rows?.length === 0, r);

// --- Match plan --------------------------------------------------------------
const plan = (user, body, base, match = "qm12") =>
  as(user, "match_plan_save", { p_competition: "2026test", p_match: match, p_body: body, p_base: base });
r = await plan("scout", { notes: "x" }, 0);
check("a Scouter cannot write the plan", r.body?.code === "42501", r);
r = await plan("strat", { defend: [254], notes: "one" }, 0);
check("a plan is saved", r.body?.version === 1, r);
r = await plan("admin", { notes: "two" }, 1);
check("a plan is changed", r.body?.version === 2 && r.body.plan.notes === "two", r);
r = await plan("strat", { notes: "three" }, 1);
check("a plan somebody changed is not overwritten", r.body?.conflict === true && r.body.plan.notes === "two", r);
r = await as("scout", "match_plans_get", { p_competition: "2026test" });
check("the whole team reads the plan", r.body?.length === 1 && r.body[0].match === "qm12", r);

// --- Pictures ----------------------------------------------------------------
const picture = Buffer.from("x".repeat(300)).toString("base64");
r = await as("admin", "form_image_put", { p_data: picture, p_own_team: false });
const id = r.body;
r = await as("other", "form_image_get", { p_id: id });
check("a picture of the shared form opens for every team", r.body === picture, r);
r = await as("scout", "form_image_put", { p_data: picture, p_own_team: true });
check("a Scouter cannot upload pictures", r.body?.code === "42501", r);

for (let i = 0; i < 31; i++) {
  r = await as("other", "form_image_put", {
    p_data: Buffer.from(`${i}`.padStart(300, "y")).toString("base64"), p_own_team: true,
  });
}
check("a team cannot upload pictures without end", r.body?.code === "54000", r);
r = await as("other", "form_image_put", {
  p_data: Buffer.from("0".padStart(300, "y")).toString("base64"), p_own_team: true,
});
check("a picture it already has is still accepted", typeof r.body === "string", r);

// === V3 =====================================================================
// FTC team 1690 has the number of the FRC team above on purpose.
await db.query(
  `insert into public.ftc_users (id, name, password, role, team_number, team_name) values
   ('f-lead', 'F Leader', $1, 'Leader', 11635, 'Quack'),
   ('f-scout', 'F Scout', $1, 'Scouter', 11635, 'Quack'),
   ('f-other', 'F Other', $1, 'Leader', 1690, 'Same number')`,
  [password],
);
await db.exec(`insert into public.ftc_team_codes (team_number, scouter_code, leader_code) values
  (11635, 'test-s', 'test-l'), (1690, 'test-s2', 'test-l2')`);
const refused = (r, text) => r.status >= 400 && r.body?.message?.includes(text);
const one = async (sql, values = []) => (await db.query(sql, values)).rows[0];

// --- FTC Strategy role -------------------------------------------------------
const signup = (fn, id, role, code, team = 11635, name = id) =>
  rpc(db, fn, {
    p_id: id, p_name: name, p_password: password, p_role: role, p_code: code,
    p_team_number: team, p_team_name: "Quack",
  });
const codes = (user, strategy, leader = "", scouter = "") =>
  rpc(db, "ftc_leader_update_team_role_codes", {
    p_requester_id: user, p_password: password,
    p_strategy_code: strategy, p_leader_code: leader, p_scouter_code: scouter,
  });
r = await signup("ftc_signup", "f-strat", "Strategy", "");
check("FTC: no Strategy sign-up before the team has a Strategy code", refused(r, "has not set its access codes"), r);
r = await codes("f-lead", "test-l");
check("FTC: the Strategy code must differ from the others", refused(r, "must all be different"), r);
r = await codes("f-lead", "test-t");
check("FTC: a team without a Strategy code sets one", r.body === true, r);
r = await codes("f-lead", "", "", "test-s3");
let row1 = await one("select * from public.ftc_team_codes where team_number = 11635");
check("FTC: an empty code keeps the old one",
  r.body === true && row1.strategy_code === "test-t" && row1.leader_code === "test-l" && row1.scouter_code === "test-s3", row1);
r = await codes("f-scout", "x");
check("FTC: only a Leader changes the codes", refused(r, "Only a Leader"), r);
for (const wrong of ["test-l", "test-s3", null, ""]) {
  r = await signup("ftc_signup", "f-strat", "Strategy", wrong);
  check(`FTC: a wrong Strategy code is refused (${wrong === null ? "null" : `"${wrong}"`})`,
    refused(r, "Invalid team-specific role access code"), r);
}
r = await signup("ftc_signup", "f-strat", "Strategy", "test-t", 11635, "F Strategy");
check("FTC: a Strategy member signs up", r.body?.[0]?.user_role === "Strategy", r);
r = await signup("ftc_signup", "f-scout2", "Scouter", "test-s3", 11635, "F Scout 2");
check("FTC: a Scouter still signs up", r.body?.[0]?.user_role === "Scouter", r);

const assign = (user, to, kind) =>
  rpc(db, "ftc_leader_set_match_assignments", {
    p_requester_id: user, p_password: password, p_competition_id: "2627-ILCMP",
    p_rows: [{ assigned_to: to, match_number: 3, team_number: 9662, kind }],
  });
const assignOne = (user, to, kind) =>
  rpc(db, "ftc_leader_set_match_assignment", {
    p_requester_id: user, p_password: password, p_assigned_to: to, p_competition_id: "2627-ILCMP",
    p_match_level: "qm", p_set_number: 1, p_match_number: 4, p_assigned: true, p_team_number: 9662, p_kind: kind,
  });
for (const kind of ["scouting", "super"]) {
  r = [await assign("f-lead", "f-strat", kind), await assignOne("f-lead", "f-strat", kind)];
  check(`FTC: Strategy gets an assignment (${kind})`, r[0].body === 1 && r[1].body === true, r);
}
r = [await assign("f-lead", "f-scout", "super"), await assignOne("f-lead", "f-scout", "super")];
check("FTC: a Scouter gets no Super Scouting", r.every((x) => refused(x, "Strategy member or a Leader")), r);
r = await assign("f-other", "f-strat", "scouting");
check("FTC: nobody is assigned by another team", refused(r, "from your team"), r);

// --- FTC match forms ---------------------------------------------------------
const columns = async (table) =>
  (await db.query(
    `select column_name, data_type, is_nullable, column_default from information_schema.columns
     where table_schema = 'public' and table_name = $1 order by ordinal_position`, [table])).rows;
r = [await columns("Scouting"), await columns("ftc_scouting")];
check("FTC forms have the columns of FRC's", r[0].length > 40 && JSON.stringify(r[0]) === JSON.stringify(r[1]));
const ftcRow = (id, extra = {}) =>
  row(id, { competition: "2627-ILCMP", scouterId: "f-scout", scouterName: "F Scout", teamNum: 9662, ...filled, ...extra });
const start = (await one("select clock_timestamp()::text as t")).t;
r = await as("f-scout", "ftc_submit_scouting", { p_row: ftcRow("f1") });
check("FTC: a form is saved", r.body === true, r);
r = await as("f-scout", "ftc_submit_scouting", { p_row: ftcRow("f1", { notes: "again" }) });
check("FTC: the same form can arrive twice", r.body === true, r);
r = await as("f-scout", "ftc_submit_scouting", { p_row: ftcRow("f2", { uniqueKey: "f1", notes: "newer" }) });
row1 = (await db.query("select * from public.ftc_scouting")).rows;
check("FTC: a newer form of the same match replaces the old one", row1.length === 1 && row1[0].ID === "f2", row1);
r = await as("f-scout", "ftc_submit_scouting", { p_row: ftcRow("f3", { scouterId: "f-strat" }) });
check("FTC: nobody submits for somebody else", r.body?.code === "42501", r);
r = await as("scout", "ftc_submit_scouting", { p_row: ftcRow("f3", { scouterId: "scout" }) });
check("an FRC account cannot submit an FTC form", r.body?.code === "28000", r);
r = await as("f-scout", "submit_scouting", { p_row: ftcRow("f3") });
check("an FTC account cannot submit an FRC form", r.body?.code === "28000", r);
r = await as("f-strat", "ftc_team_scouting_since", { p_since: null });
check("FTC: the team reads its forms with its own answers",
  r.body?.length === 1 && r.body[0].extraAnswers === "secret" && r.body[0].formRef === filled.formRef, r);
const readAt = r.body[0].updated_at;
r = await as("f-strat", "ftc_team_scouting_since", { p_since: readAt });
check("FTC: only forms that changed are sent", r.body?.length === 0, r);
r = await as("f-strat", "ftc_team_scouting_since", { p_since: null, p_after_at: readAt, p_after_id: "f1" });
check("FTC: the next page starts after the last form", r.body?.length === 1, r);
r = await as("f-strat", "ftc_team_scouting");
check("FTC: all forms at once", r.body?.length === 1, r);
r = [await as("f-other", "ftc_team_scouting_since", { p_since: null }), await as("f-other", "ftc_team_scouting")];
check("FTC: another team sees none of them", r.every((x) => x.body?.length === 0), r);
r = await as("other", "team_scouting_since", { p_since: null });
check("the FRC team with that number sees none of them", r.body?.length === 0, r);
r = await as("f-strat", "ftc_team_super_scouting_since", { p_since: null });
check("FTC: Super Scouting is always empty", r.status === 200 && r.body?.length === 0, r);
r = await as("scout", "ftc_team_super_scouting_since", { p_since: null });
check("an FRC account is refused there too", r.body?.code === "28000", r);

const edit = (user, extra, kind = "match") =>
  as(user, "ftc_leader_edit_form", { p_kind: kind, p_row: ftcRow("f2", { uniqueKey: "f1", ...extra }) });
r = await edit("f-lead", { notes: "fixed", scouterId: "f-lead" });
row1 = await one(`select * from public.ftc_scouting where "ID" = 'f2'`);
check("FTC: a Leader corrects a form, and it keeps its scouter",
  r.body === true && row1.notes === "fixed" && row1.scouterId === "f-scout", row1);
r = await edit("f-lead", { formRef: "" });
check("FTC: an app without form files cannot wipe the answers", r.body?.code === "P0001", r);
r = [await edit("f-strat", {}), await edit("f-other", {})];
check("FTC: only a Leader of the same team corrects a form", r.every((x) => x.body?.code === "42501"), r);
r = await edit("f-lead", {}, "pit");
check("FTC: there are only match forms", refused(r, "Unknown form kind"), r);

const remove = (user, id) =>
  rpc(db, "ftc_delete_scouting_record", { p_record_id: id, p_requester_id: user, p_password: password });
r = [await remove("f-other", "f2"), await remove("f-strat", "f2"), await remove("admin", "f2")];
row1 = await one("select count(*)::int as n from public.ftc_scouting");
check("FTC: others cannot delete a form", r.every((x) => x.body === false) && row1.n === 1, r);
r = await remove("f-lead", "f2");
row1 = await one("select count(*)::int as n from public.ftc_scouting");
check("FTC: a Leader deletes a form of the team", r.body === true && row1.n === 0, r);
r = await as("f-scout", "ftc_team_deleted_forms_since", { p_since: start });
check("FTC: the team's phones hear about it", r.body?.some((x) => x.record_id === "f2" && x.kind === "scouting"), r);
r = [await as("f-other", "ftc_team_deleted_forms_since", { p_since: start }),
  await as("other", "team_deleted_forms_since", { p_since: start })];
check("other teams do not", r.every((x) => x.body?.length === 0), r);
await as("f-scout", "ftc_submit_scouting", { p_row: ftcRow("f4") });
r = await remove("f-scout", "f4");
check("FTC: a scout deletes an own form", r.body === true, r);

await as("f-scout2", "ftc_submit_scouting", { p_row: ftcRow("f5", { scouterId: "f-scout2" }) });
r = await as("f-scout2", "ftc_delete_account");
row1 = await one(`select "scouterId" as id, "scouterName" as name, "uniqueKey" as key
  from public.ftc_scouting where "ID" = 'f5'`);
check("FTC: a deleted account's form stays, without the person",
  r.body === true && row1.id === "deleted:11635" && row1.name === "Deleted account" && row1.key === "deleted:f5", row1);
r = await as("f-lead", "ftc_team_scouting");
check("FTC: the team still gets that form", r.body?.some((x) => x.ID === "f5"), r);
r = await as("f-other", "ftc_team_scouting");
check("FTC: another team does not get it", r.body?.every((x) => x.ID !== "f5"), r);
r = await remove("f-lead", "f5");
row1 = await one("select team_number as team, scouter_id as who from public.ftc_deleted_forms where record_id = 'f5'");
check("FTC: the Leader can delete it, and the team hears it",
  r.body === true && row1.team === 11635 && row1.who === "deleted:11635", row1);

// --- FTC pick list and match plan ----------------------------------------------
const ftcList = (user, changes = []) =>
  as(user, "ftc_pick_list_sync", { p_competition: "2627-ILCMP", p_since: null, p_changes: changes });
r = [await ftcList("f-scout"), await ftcList("strat")];
check("FTC: the pick list is not for a Scouter or an FRC account",
  r[0].body?.code === "42501" && r[1].body?.code === "28000", r);
await ftcList("f-strat", [{ robot: 9662, position: 1, notes: "fast" }]);
r = await ftcList("f-lead", [{ robot: 9662, taken: true }]);
check("FTC: changes of two people are merged",
  r.body?.rows?.length === 1 && r.body.rows[0].notes === "fast" && r.body.rows[0].taken === true, r);
r = [await ftcList("f-other"), await as("other", "pick_list_sync", { p_competition: "2627-ILCMP" })];
check("FTC: another team, also FRC's with that number, does not see it", r.every((x) => x.body?.rows?.length === 0), r);
const ftcPlan = (user, notes, base) =>
  as(user, "ftc_match_plan_save", { p_competition: "2627-ILCMP", p_match: "qm3", p_body: { notes }, p_base: base });
r = await ftcPlan("f-scout", "x", 0);
check("FTC: a Scouter cannot write the plan", r.body?.code === "42501", r);
r = await ftcPlan("f-strat", "one", 0);
check("FTC: a plan is saved", r.body?.version === 1 && r.body.match === "qm3", r);
r = await ftcPlan("f-lead", "two", 1);
check("FTC: a plan is changed", r.body?.version === 2 && r.body.plan.notes === "two", r);
r = await ftcPlan("f-strat", "three", 1);
check("FTC: a plan somebody changed is not overwritten", r.body?.conflict === true && r.body.plan.notes === "two", r);
r = [await as("f-scout", "ftc_match_plans_get", { p_competition: "2627-ILCMP" }),
  await as("f-other", "ftc_match_plans_get", { p_competition: "2627-ILCMP" })];
check("FTC: the whole team reads the plan, another team does not", r[0].body?.length === 1 && r[1].body?.length === 0, r);

// --- FTC team questions ----------------------------------------------------------
const ftcForm = { ...form, program: "ftc" };
const publish = (user, body, base, own = true) =>
  as(user, "ftc_scouting_form_publish", { p_body: body, p_base: base, p_own_team: own });
r = [await publish("f-lead", ftcForm, 1, false), await publish("f-lead", ftcForm, 1, null)];
check("FTC: no FTC account publishes the shared form", r.every((x) => x.body?.code === "42501"), r);
r = await as("admin", "scouting_form_publish", { p_body: ftcForm, p_base: 1, p_own_team: false });
const shared = r.body;
check("an admin publishes the shared FTC form", shared?.program === "ftc" && shared?.team === 0, r);
// The form that comes with the app may be newer than what was published.
{
  const pit = { ...ftcForm, kind: "pit" };
  const share = (base) =>
    as("admin", "scouting_form_publish", { p_body: pit, p_base: base, p_own_team: false });
  r = await share(3);
  check("the first published version follows the one in the app", r.body?.version === 4, r);
  r = await share(3);
  check("the same base is refused after that", r.body?.code === "PT409", r);
  r = await share(6);
  check("a newer app can publish over an older version", r.body?.version === 7, r);
  r = await as("other", "scouting_form_publish", { p_body: { ...form, kind: "pit" }, p_base: 2, p_own_team: true });
  check("a team's own questions start at 0 or 1", r.body?.code === "PT409", r);
  await db.exec("delete from public.scouting_forms where kind = 'pit'");
}
r = await publish("f-strat", ftcForm, 0);
check("FTC: only a Leader publishes the team's questions", r.body?.code === "42501", r);
r = await publish("f-lead", form, 0);
check("FTC: a form of FRC is refused", r.body?.code === "22023", r);
r = await publish("f-lead", { ...ftcForm, questions: Array(81).fill(form.questions[0]) }, 0);
check("FTC: at most 80 questions", r.body?.code === "22023", r);
r = await publish("f-lead", ftcForm, 0);
const own = r.body;
check("FTC: a Leader publishes the team's questions",
  own?.version === 1 && own?.team === 11635 && own?.program === "ftc" && own?.id > shared?.id, r);
r = await publish("f-lead", ftcForm, 0);
check("FTC: an old version cannot overwrite a newer one", r.body?.code === "PT409", r);
r = await publish("f-lead", { ...ftcForm, questions: [] }, 1);
check("FTC: a team takes back its questions", r.body?.version === 2, r);
await publish("f-other", ftcForm, 0);
r = await as("other", "scouting_form_publish", { p_body: ftcForm, p_base: 0, p_own_team: true });
r = await as("f-scout", "ftc_scouting_forms_get", { p_after: 0 });
check("FTC: a team gets the shared FTC form and its own, by id",
  r.body?.map((x) => `${x.program} ${x.team} v${x.version}`).join() === "ftc 0 v2,ftc 11635 v1,ftc 11635 v2", r);
r = await as("f-scout", "ftc_scouting_forms_get", { p_after: own.id });
check("FTC: only newer forms are sent", r.body?.length === 1 && r.body[0].version === 2, r);
r = await as("f-other", "ftc_scouting_forms_get", { p_after: shared.id });
check("FTC: what an FRC team publishes never reaches the FTC team with its number", r.body?.length === 1, r);
r = await as("other", "scouting_forms_get", { p_after: 0 });
check("FTC teams' questions never reach the FRC team with that number",
  !r.body?.some((x) => x.publishedBy === "F Other"), r);

const ftcPicture = Buffer.from("z".repeat(300)).toString("base64");
r = await as("f-lead", "ftc_form_image_put", { p_data: ftcPicture, p_own_team: true });
const ftcId = r.body;
r = [await as("f-scout", "ftc_form_image_get", { p_id: ftcId }), await as("f-other", "ftc_form_image_get", { p_id: ftcId }),
  await as("admin", "form_image_get", { p_id: ftcId })];
check("FTC: a team's picture is for that team", r[0].body === ftcPicture && r[1].body === null && r[2].body === null, r);
r = await as("f-other", "ftc_form_image_get", { p_id: id });
check("FTC: a picture of the shared forms opens", r.body === picture, r);
r = [await as("f-scout", "ftc_form_image_put", { p_data: ftcPicture, p_own_team: true }),
  await as("f-lead", "ftc_form_image_put", { p_data: ftcPicture, p_own_team: false })];
check("FTC: only a Leader uploads, and only for the team", r.every((x) => x.body?.code === "42501"), r);

// --- Pictures of the robots --------------------------------------------------------
const photo = (user, extra = {}) =>
  as(user, "robot_photo_put", { p_competition: "2026test", p_team: 254, p_image: picture, p_mime: "image/jpeg", ...extra });
const photos = (user, since = null, competition = "2026test") =>
  as(user, "robot_photos_since", { p_competition: competition, p_since: since });
r = await photo("scout");
const firstAt = r.body;
check("a Scouter adds a picture of a robot", typeof firstAt === "string" && !Number.isNaN(Date.parse(firstAt)), r);
r = await photos("other");
check("every team gets it, without who took it",
  r.body?.length === 1 && Object.keys(r.body[0]).sort().join() === "image,mime,team_number,updated_at" && r.body[0].image === picture, r);
r = await photo("other", { p_image: ftcPicture, p_mime: "image/png" });
r = await photos("scout", firstAt);
check("a new picture replaces the old one", r.body?.length === 1 && r.body[0].image === ftcPicture && r.body[0].mime === "image/png", r);
r = [await photos("scout", r.body[0].updated_at), await photos("scout", null, "2026other")];
check("only newer pictures of that event are sent", r.every((x) => x.body?.length === 0), r);
r = await photo("scout", { p_mime: "image/svg+xml" });
check("other kinds of files are refused", refused(r, "JPEG, PNG or WebP"), r);
r = await photo("scout", { p_mime: null });
check("a picture without a kind is refused", refused(r, "JPEG, PNG or WebP"), r);
r = await photo("scout", { p_team: 118, p_image: "A".repeat(500000) });
check("a picture of 500000 characters is accepted", r.status === 200, r.status);
r = await photo("scout", { p_team: 119, p_image: "A".repeat(500001) });
check("a bigger one is refused", refused(r, "too big"), r);
r = [await photo("scout", { p_image: "<script>" }), await photo("scout", { p_image: null }), await photo("scout", { p_image: "" })];
check("something that is not a picture is refused", r.every((x) => refused(x, "Invalid picture")), r);
r = [await photo("scout", { p_team: 0 }), await photo("scout", { p_competition: " " })];
check("a picture needs a team and an event", r.every((x) => refused(x, "Choose an event")), r);
r = [await photo("f-lead"), await photos("f-lead")];
check("robot pictures are for FRC accounts", r.every((x) => x.body?.code === "28000"), r);

// --- Sign-up with Google --------------------------------------------------------------
const google = (n) => `00000000-0000-4000-8000-00000000000${n}`;
await db.exec(`insert into public.team_role_codes (team_number, strategy_code, leader_code, scouter_code)
  values (1937, 'test-t', 'test-l', 'test-s')
  on conflict (team_number) do update set strategy_code = 'test-t', leader_code = 'test-l', scouter_code = 'test-s'`);
// Joining an FRC team with a password needs the code of the role.
const joinFrc = (id, role, code) => rpc(db, "app_signup",
  { p_id: id, p_name: `Join ${id}`, p_password: "test-pass", p_role: role, p_code: code, p_team_number: 1937, p_team_name: "Team" });
for (const role of ["Leader", "Strategy"]) {
  for (const code of [null, "", "wrong", "test-s"]) {
    r = await joinFrc(`no-${role}`, role, code);
    check(`app_signup: no ${role} with ${code === null ? "a null code" : `"${code}"`}`, refused(r, "Invalid team-specific"), r);
  }
}
await db.exec("update public.team_role_codes set leader_code = '' where team_number = 1937");
r = [await joinFrc("no-empty", "Leader", ""), await joinFrc("no-empty", "Leader", null)];
await db.exec("update public.team_role_codes set leader_code = 'test-l' where team_number = 1937");
check("app_signup: an empty team code lets nobody in", r.every((x) => refused(x, "Invalid team-specific")), r);
r = [await joinFrc("yes-l", "Leader", "test-l"), await joinFrc("yes-t", "Strategy", "test-t")];
check("app_signup: the right code still works", r.every((x) => x.status === 200), r);
await db.exec("delete from public.app_users where id in ('yes-l', 'yes-t')");
for (const [program, table, team] of [["app", "app_users", 1937], ["ftc", "ftc_users", 11635]]) {
  const fn = `${program}_google_signup`;
  const scouterCode = program === "ftc" ? "test-s3" : "test-s";
  const other = program === "ftc" ? "app" : "ftc";
  const g = google(program === "ftc" ? 2 : 1), g2 = google(program === "ftc" ? 4 : 3);
  const join = (sub, extra = {}) =>
    rpc(db, fn, { p_name: `G ${program}`, p_role: "Strategy", p_team_number: team, p_team_name: "Team", p_code: "test-t", ...extra }, sub);
  const count = async () => (await one(`select count(*)::int as n from public.${table}`)).n;
  const before = await count();
  r = await join(null);
  check(`${fn}: refused without a Google sign-in`, r.status >= 400 && r.body?.code === "42501", r);
  for (const code of ["wrong", "", null, scouterCode, "test-l"]) {
    r = await join(g, { p_code: code });
    check(`${fn}: a wrong code is refused (${code === null ? "null" : `"${code}"`})`, refused(r, "Invalid team-specific"), r);
  }
  r = await join(g, { p_role: "Leader", p_code: null });
  check(`${fn}: no Leader without the code`, refused(r, "Invalid team-specific"), r);
  r = [await join(g, { p_name: "  " }), await join(g, { p_name: null })];
  check(`${fn}: a name is needed`, r.every((x) => refused(x, "Name cannot be empty")), r);
  r = [await join(g, { p_name: "F LEADER" }), await join(g, { p_name: "scout" })];
  check(`${fn}: a name of FRC or FTC is taken`, r.every((x) => refused(x, "already taken")), r);
  r = [await join(g, { p_team_number: null }), await join(g, { p_team_name: null }), await join(g, { p_team_number: 99 })];
  check(`${fn}: a team with codes is needed`, r.every((x) => x.status >= 400), r);
  check(`${fn}: the refusals left nothing behind`, (await count()) === before);
  r = await join(g);
  const joined = r.body?.[0];
  const login = (await rpc(db, `${program}_google_login`, {}, g)).body?.[0];
  check(`${fn}: the answer is that of a Google login`,
    joined?.user_role === "Strategy" && joined?.team_number === team && joined?.session_token?.length === 64 &&
      JSON.stringify(Object.keys(joined)) === JSON.stringify(Object.keys(login)) && login.user_id === joined.user_id, r);
  row1 = await one(`select * from public.${table} where id = $1`, [joined?.user_id]);
  check(`${fn}: linked, with a long password that is not the token`,
    row1?.google_sub === g && row1.password.length === 64 && row1.password !== joined.session_token, row1 && { sub: row1.google_sub });
  const readFn = program === "ftc" ? "ftc_team_scouting" : "team_scouting";
  r = await rpc(db, readFn, { p_user_id: joined?.user_id, p_password: joined?.session_token });
  check(`${fn}: the session token works like a password`, r.status === 200, r);
  r = [await join(g, { p_name: "G again" }),
    await rpc(db, `${other}_google_signup`, { p_name: "G again", p_role: "Scouter", p_team_number: team, p_team_name: "Team", p_code: "x" }, g)];
  check(`${fn}: one account for each Google account, FRC or FTC`, r.every((x) => refused(x, "Log in with Google instead")), r);
  r = await join(g2, { p_name: `g ${program}` });
  check(`${fn}: another Google account cannot take the name`, refused(r, "already taken"), r);
}

// --- Shared scouting by choice (V3.2) ----------------------------------------------------
{
  const ev = "2027share";
  const send = (user, id) => as(user, "submit_scouting", { p_row: row(id, { competition: ev, scouterId: user, scouterName: user }) });
  for (const id of ["sh1", "sh2", "sh3", "sh4"]) await send("scout", id);
  for (const id of ["ot1", "ot2", "ot3", "ot4"]) await send("other", id);
  await db.query("delete from public.app_admins where user_id = 'other'");
  const sharing = async (user) => (await as(user, "network_status", { p_competition: ev })).body;
  const all = (user) => as(user, "all_teams_scouting_since", { p_competition: ev, p_since: null });
  r = await sharing("admin");
  check("a team that was not asked has no answer, and stays as it was", r.sharing === null && r.data_open === true, r);
  r = await all("other");
  check("until then teams get each other's match forms", r.body?.length === 8, r);
  r = [await as("scout", "team_sharing_set", { p_shared: false }), await as("strat", "team_sharing_set", { p_shared: true })];
  check("only a Leader answers for the team", r.every((x) => x.body?.code === "42501"), r);
  r = await as("admin", "team_sharing_set", { p_shared: null });
  check("an empty answer is refused", r.body?.code === "22023", r);
  r = await as("admin", "team_sharing_set", { p_shared: true });
  check("a Leader says Yes", r.body === true && (await sharing("scout")).sharing === true && (await all("admin")).body?.length === 8, r);
  await as("scout", "robot_photo_put", { p_competition: ev, p_team: 254, p_image: picture, p_mime: "image/jpeg" });
  await as("other", "robot_photo_put", { p_competition: ev, p_team: 118, p_image: picture, p_mime: "image/jpeg" });
  const robots = async (user) =>
    (await as(user, "robot_photos_since", { p_competition: ev, p_since: null })).body.map((x) => x.team_number);
  check("sharing teams see each other's robot pictures", (await robots("other")).length === 2 && (await robots("strat")).length === 2);

  await db.query(`insert into public.match_assignments (competition_id, assigned_to, assigned_by, match_level, set_number, match_number, team_number, kind)
    values ($1, 'other', 'other', 'qm', 1, 1, 254, 'scouting'), ($1, 'scout', 'admin', 'qm', 1, 1, 118, 'scouting')`, [ev]);
  const jobs = async (user) => (await as(user, "team_assignment_overview", { p_competition_id: ev })).body?.length;
  const counted = async (user) => (await rpc(db, "leader_event_assignments", { p_requester_id: user, p_password: password, p_competition_id: ev })).body?.length;
  check("an admin does not get the own assignments of other teams", (await jobs("admin")) === 1, await jobs("admin"));

  r = await as("other", "team_sharing_set", { p_shared: false });
  check("a Leader says No", r.body === false && (await sharing("other")).sharing === false, r);
  r = await all("other");
  check("a private team gets no data of other teams", r.body?.code === "42501" && /does not take part/.test(r.body.message), r);
  r = await as("other", "all_teams_scouting", { p_competition: ev });
  check("also not in an older app", r.body?.code === "42501", r);
  r = [(await all("admin")).body, (await as("admin", "all_teams_scouting", { p_competition: ev })).body];
  check("other teams get nothing of a private team", r.every((x) => x?.length === 4 && x.every((f) => f.scoutingTeam === 1937)), r);
  check("nor its assignments, and it sees only its own", (await jobs("admin")) === 1 && (await jobs("other")) === 1, [await jobs("admin"), await jobs("other")]);
  check("nor the number of its scouts", (await counted("admin")) === 1 && (await counted("other")) === 1, [await counted("admin"), await counted("other")]);
  check("its robot pictures are its own", (await robots("other")).join() === "118" && (await robots("strat")).join() === "254", [await robots("other"), await robots("strat")]);
  await as("other", "robot_photo_put", { p_competition: ev, p_team: 254, p_image: ftcPicture, p_mime: "image/png" });
  r = [await as("other", "robot_photos_since", { p_competition: ev, p_since: null }), await as("scout", "robot_photos_since", { p_competition: ev, p_since: null })];
  check("a private picture does not replace the shared one",
    r[0].body?.length === 2 && r[0].body.at(-1).image === ftcPicture && r[1].body?.length === 1 && r[1].body[0].image === picture, r);
  r = (await as("other", "team_scouting_since", { p_since: null })).body;
  check("a private team still has its own forms", ["ot1", "ot2", "ot3", "ot4"].every((id) => r?.some((f) => f.ID === id)), r?.length);
  // An admin turns it on again: after a No the app of the team has nothing about it.
  r = [await as("other", "admin_private_teams"), await as("other", "admin_team_sharing_on", { p_team: 254 }),
    await as("strat", "admin_private_teams"), await as("strat", "admin_team_sharing_on", { p_team: 254 })];
  check("only an admin sees the teams that said No and turns one on", r.every((x) => x.body?.code === "42501"), r);
  const otherTeam = (await one("select team_number as n from public.app_users where id = 'other'")).n;
  r = (await as("admin", "admin_private_teams")).body;
  check("an admin sees the team that said No, with its name", r?.length === 1 && r[0].team_number === otherTeam && !!r[0].team_name, r);
  r = [await as("admin", "admin_team_sharing_on", { p_team: 9999 }), await as("admin", "admin_team_sharing_on", { p_team: null })];
  check("a team that gave no answer is left for its Leader", r.every((x) => x.body?.code === "P0002")
    && (await one("select count(*)::int as n from public.team_sharing where team_number = 9999")).n === 0, r);
  r = await as("admin", "admin_team_sharing_on", { p_team: otherTeam });
  check("an admin turns shared scouting on for the team", r.body === true && (await sharing("other")).sharing === true
    && (await all("other")).body?.length === 8 && (await all("admin")).body?.length === 8, r);
  check("then it is not in the list anymore", (await as("admin", "admin_private_teams")).body?.length === 0);
  await as("other", "team_sharing_set", { p_shared: false });
  check("its Leader can still say No again", (await sharing("other")).sharing === false);
  await as("other", "team_sharing_set", { p_shared: true });
  check("the answer can be changed", (await all("other")).body?.length === 8 && (await robots("other")).filter((n) => n === 254).length === 2);
}

// --- Closed tables and helpers ------------------------------------------------------------
const closed = [];
for (const table of ["ftc_scouting", "ftc_deleted_forms", "ftc_pick_list", "ftc_match_plans", "ftc_scouting_forms",
  "ftc_form_images", "robot_photos", "team_robot_photos", "team_sharing"]) {
  const t = await one(
    `select relrowsecurity as rls, has_table_privilege('anon', oid, 'select,insert,update,delete') as anon,
            has_table_privilege('authenticated', oid, 'select,insert,update,delete') as auth
     from pg_class where oid = $1::regclass`, [`public.${table}`]);
  if (!t.rls || t.anon || t.auth) closed.push(table);
}
check("nobody reads the new tables directly", closed.length === 0, closed);
r = await db.query(
  `select p.proname from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and (p.proname like 'ftc\\_%' or p.proname like 'robot\\_photo%' or p.proname like '%google\\_signup')
     and p.proname <> 'ftc_match_plan_json'
     and (not p.prosecdef or not coalesce(p.proconfig::text, '') like '%search_path=public%')`);
check("the FTC, picture and Google functions have a fixed search path", r.rows.length === 0, r.rows);

// --- V3.1: a deleted account keeps its forms -------------------------------------------------
await db.query(
  `insert into public.app_users (id, name, password, role, team_number, team_name) values
   ('leaver', 'Leaver', $1, 'Scouter', 1937, 'Elysium'),
   ('helper', 'Helper', $1, 'Scouter', 1937, 'Elysium'),
   ('lead2', 'Lead Two', $1, 'Leader', 1937, 'Elysium')`, [password]);
const mineOf = (who, id, more = {}) => {
  const out = { ...row(id), ...more, scouterId: who, scouterName: who };
  out.uniqueKey = `2026gone_${id}_${who}`;
  out.competition = "2026gone";
  return out;
};
const teamForms = async (user, kind = "team_scouting") =>
  ((await as(user, kind)).body ?? []).map((x) => x.ID ?? x.id);
for (const id of ["g1", "g2", "g3"]) {
  r = await as("leaver", "submit_scouting", { p_row: mineOf("leaver", id) });
  check(`the leaving scout submits ${id}`, !r.body?.code, r);
}
for (const [fn, who] of [["submit_scouting", "helper"]]) {
  await as(who, fn, { p_row: mineOf(who, "h1") });
}
const superRow = { ID: "gs", uniqueKey: "2026gone_gs_leaver", competition: "2026gone",
  scouterId: "leaver", scouterName: "leaver" };
const pitRow = { id: "gp", uniqueKey: "2026gone_gp_leaver", competition: "2026gone",
  scouterId: "leaver", scouterName: "leaver" };
const fill = async (table, given) => {
  // Only the columns that must have a value.
  const need = (await db.query(
    `select column_name as c, data_type as t from information_schema.columns
     where table_schema = 'public' and table_name = $1 and is_nullable = 'NO' and column_default is null`, [table])).rows;
  const out = { ...given };
  for (const { c, t } of need) {
    if (c in out) continue;
    out[c] = /int|numeric|double|real/.test(t) ? 1 : t === "boolean" ? false
      : /json/.test(t) ? {} : /time/.test(t) ? new Date().toISOString() : t === "ARRAY" ? [] : "x";
  }
  const names = Object.keys(out).map((c) => `"${c}"`).join(", ");
  await db.query(`insert into public."${table}" (${names})
    select ${names} from jsonb_populate_record(null::public."${table}", $1::jsonb)`, [JSON.stringify(out)]);
};
await fill("SuperScouting", superRow);
await fill("pit_scouting", pitRow);
const sharedBy = async (user) =>
  (await as(user, "all_teams_scouting_since", { p_competition: "2026gone", p_since: null })).body;
await db.query("insert into public.app_admins (user_id) values ('other') on conflict do nothing");
const sharedNow = await sharedBy("other");
check("shared forms hold no scout id at all",
  sharedNow?.length === 4 && !/leaver|helper/i.test(JSON.stringify(sharedNow)), sharedNow);
check("a shared form's key is the form's own id", sharedNow?.every((x) => x.uniqueKey === x.ID), sharedNow);
const old = (await as("other", "all_teams_scouting", { p_competition: "2026gone" })).body;
check("the older shared list holds no scout id either",
  old?.length === 4 && !/leaver|helper/i.test(JSON.stringify(old)), old);
const ownShared = await sharedBy("admin");
check("a team still knows its own keys, so its forms count once",
  ownShared?.length === 4 && ownShared.some((x) => x.uniqueKey === "2026gone_h1_helper"), ownShared);
const beforeLeave = (await db.query("select clock_timestamp()::text as t")).rows[0].t;
const teamCount = async () =>
  (await one("select public.network_team_forms(1937, '2026gone') as n")).n;
const countedBefore = await teamCount();
r = await as("leaver", "profile_delete_account");
check("the account is deleted", r.body === true && !(await one("select 1 as x from public.app_users where id = 'leaver'")), r);
const kept = (await db.query(`select "ID" as id, "scouterId" as who, "scouterName" as name, "uniqueKey" as key
  from public."Scouting" where competition = '2026gone' order by 1`)).rows;
check("its 3 match forms are still there, without the person",
  kept.length === 4 && kept.filter((x) => x.who === "deleted:1937" && x.name === "Deleted account").length === 3 &&
  !/leaver/i.test(JSON.stringify(kept)), kept);
r = [await teamForms("admin"), await teamForms("admin", "team_super_scouting"), await teamForms("admin", "team_pit_scouting")];
check("the team still gets its match, Super and pit forms",
  ["g1", "g2", "g3"].every((x) => r[0].includes(x)) && r[1].includes("gs") && r[2].includes("gp"), r);
r = await as("admin", "team_scouting_since", { p_since: beforeLeave });
check("other phones of the team hear about the change",
  ["g1", "g2", "g3"].every((x) => r.body?.some((f) => f.ID === x)), r);
check("another team does not get them as its own", !(await teamForms("other")).includes("g1"));
check("the forms still count for the team at the event", (await teamCount()) === countedBefore && countedBefore === 4, countedBefore);
r = await sharedBy("other");
check("other teams still get them as forms of team 1937",
  r?.length === 4 && r.every((x) => x.scouterName === "Team 1937") && !/deleted/i.test(JSON.stringify(r)), r);
r = await as("admin", "leader_edit_form", { p_kind: "match", p_row: mineOf("leaver", "g1", { notes: "from an old phone" }) });
row1 = await one(`select "scouterId" as who, "uniqueKey" as key, notes from public."Scouting" where "ID" = 'g1'`);
check("a Leader's edit from an old phone does not bring the person back",
  r.body === true && row1.who === "deleted:1937" && row1.key === "deleted:g1" && row1.notes === "from an old phone", [r, row1]);
const del = (user, id) => rpc(db, "delete_scouting_record", { p_record_id: id, p_requester_id: user, p_password: password });
r = [await del("other", "g2"), await del("helper", "g2"), await del("admin", "g2")];
row1 = await one("select team_number as team from public.deleted_forms where record_id = 'g2'");
check("only the team's own Leader can delete such a form",
  r[0].body === false && r[1].body === false && r[2].body === true && row1?.team === 1937, [r, row1]);
let refusedId = null;
try {
  await db.query(`insert into public.app_users (id, name, password, role, team_number, team_name)
    values ('deleted:1937', 'Sneaky', 'x', 'Scouter', 1690, 'Orbit')`);
} catch (e) { refusedId = e.message; }
check("nobody can sign up as a team's deleted account", /not_reserved/.test(refusedId ?? ""), refusedId);

// --- V3.1: a forgotten password --------------------------------------------------------------
const code = (user, member, fn = "leader_password_code") => as(user, fn, { p_member_id: member });
const useCode = (name, value, next) =>
  rpc(db, "password_code_use", { p_name: name, p_code: value, p_new_password: next });
const canLogin = async (name, pass, fn = "app_login") =>
  ((await rpc(db, fn, { p_name: name, p_password: pass })).body ?? []).length === 1;
r = [await code("helper", "scout"), await code("other", "helper"), await code("admin", "lead2")];
check("no code from a Scouter, from another team, or from a Leader for a Leader",
  r[0].body?.code === "42501" && r[1].body?.code === "P0002" && r[2].body?.code === "42501", r);
r = await code("admin", "helper");
const first31 = r.body;
check("a Leader gets a code of 8 digits", /^\d{8}$/.test(first31 ?? ""), r);
row1 = await one("select code_hash as h from public.password_codes where user_id = 'helper'");
check("only the code's hash is saved", row1.h.length === 64 && !row1.h.includes(first31), row1);
const other8 = first31 === "00000000" ? "00000001" : "00000000";
r = [await useCode("Helper", first31, "abc"), await useCode("Helper", other8, "new-pass"), await useCode("Nobody", first31, "new-pass")];
check("a short password, a wrong code and an unknown name are refused",
  r[0].body === "short" && r[1].body === "wrong" && r[2].body === "wrong", r);
await db.query("insert into public.app_sessions (token, user_id) values ('helper-token', 'helper')");
r = await useCode(" helper ", `${first31.slice(0, 4)} ${first31.slice(4)}`, "new-pass");
check("the code sets the new password, also typed with a space",
  r.body === "ok" && (await canLogin("Helper", "new-pass")) && !(await canLogin("Helper", password)), r);
check("the other devices of that account are signed out",
  !(await one("select 1 as x from public.app_sessions where user_id = 'helper'")));
check("a code works once", (await useCode("Helper", first31, "again-pass")).body === "wrong");
const second = (await code("admin", "helper")).body;
for (let i = 0; i < 5; i++) await useCode("Helper", second === "11111111" ? "22222222" : "11111111", "new-pass2");
check("after five wrong tries the right code is refused too",
  (await useCode("Helper", second, "new-pass2")).body === "wrong");
const third = (await code("admin", "helper")).body;
check("a new code works again", (await useCode("Helper", third, "new-pass3")).body === "ok");
const late = (await code("admin", "helper")).body;
await db.query("update public.password_codes set expires_at = now() - interval '1 second'");
check("a code stops working after its hour", (await useCode("Helper", late, "new-pass4")).body === "wrong");
r = [await as("lead2", "admin_leaders"), await as("admin", "admin_leaders")];
check("the list of Leaders is only for admins, with FRC and FTC",
  r[0].body?.code === "42501" && r[1].body?.some((x) => x.user_id === "lead2" && x.program === "frc") &&
  r[1].body?.some((x) => x.user_id === "f-lead" && x.program === "ftc") && !r[1].body?.some((x) => x.user_id === "scout"), r);
const adminCode = (user, program, member) =>
  as(user, "admin_password_code", { p_program: program, p_member_id: member });
r = [await adminCode("lead2", "frc", "other"), await adminCode("scout", "frc", "other"),
  await adminCode("admin", "frc", "nobody"), await adminCode("admin", "ftc", "scout")];
check("only an admin creates codes for Leaders, and only for an account of that program",
  r[0].body?.code === "42501" && r[1].body?.code === "42501" &&
  r[2].body?.code === "P0002" && r[3].body?.code === "P0002", r);
r = [await adminCode("admin", "frc", "scout"), await adminCode("admin", "frc", "other"),
  await adminCode("admin", "ftc", "f-scout")];
check("an admin creates a code for a scout, a Leader and an FTC scout",
  r.every((x) => /^\d{8}$/.test(x.body ?? "")), r);
r = await code("other", "scout");
check("a Leader still gets no code for another team", r.body?.code === "P0002", r);
r = await adminCode("admin", "ftc", "f-lead");
const ftcName = (await one("select name from public.ftc_users where id = 'f-lead'")).name;
check("an admin's code works for an FTC Leader",
  (await useCode(ftcName, r.body, "ftc-pass")).body === "ok" && (await canLogin(ftcName, "ftc-pass", "app_login_any")), r);
await db.query("update public.ftc_users set password = $1 where id = 'f-lead'", [password]);
r = [await code("f-lead", "f-scout", "ftc_leader_password_code"), await code("f-other", "f-scout", "ftc_leader_password_code")];
check("an FTC Leader makes codes for the own team only",
  /^\d{8}$/.test(r[0].body ?? "") && r[1].body?.code === "P0002", r);
row1 = await one(`select c.relrowsecurity as rls, has_table_privilege('anon', c.oid, 'select,insert,update,delete') as anon,
  has_function_privilege('anon', 'public.password_code_new(text, text)', 'execute') as make
  from pg_class c where c.oid = 'public.password_codes'::regclass`);
check("nobody reads the codes or makes one directly", row1.rls && !row1.anon && !row1.make, row1);

// --- V3.2: English names -------------------------------------------------------------------
const loginAny = async (name, pass) =>
  (await rpc(db, "app_login_any", { p_name: name, p_password: pass })).body ?? [];
const rename = (user, program, member, name) =>
  as(user, "admin_rename", { p_program: program, p_member_id: member, p_name: name });
const englishOnly = (user, on) => as(user, "admin_english_names", { p_on: on });
const options = async () => (await rpc(db, "app_options")).body;
row1 = await one(`select public.is_english_name('Dana 12') as a, public.is_english_name('O''Neil-Cohen (2)') as b,
  public.is_english_name('דנה') as c, public.is_english_name('Dana ד') as d, public.is_english_name('  ') as e,
  public.is_english_name(null) as f, public.is_english_name(E'Da\nna') as g, public.is_english_name('José') as h`);
check("an English name has only printable ASCII, and is not empty",
  row1.a && row1.b && !row1.c && !row1.d && !row1.e && !row1.f && !row1.g && !row1.h, row1);
// The app sends the text "null" for a call without parameters; Supabase takes it as none.
const noParameters = await rpc(db, "app_options", null).catch((e) => ({ status: 500, body: String(e) }));
check("a call whose body is null counts as a call without parameters",
  noParameters.status === 200 && noParameters.body?.english_names === false, noParameters);
check("English names are off until an admin turns them on", (await options())?.english_names === false, await options());
await db.query(
  `insert into public.app_users (id, name, password, role, team_number, team_name)
   values ('he1', 'דנה', $1, 'Scouter', 1937, 'Elysium')`, [password]);
await db.query(
  `insert into public.ftc_users (id, name, password, role, team_number, team_name)
   values ('he2', 'גיל', $1, 'Scouter', 9662, 'Apollo')`, [password]);
await db.query("insert into public.app_sessions (token, user_id) values ('he1-token', 'he1')");
r = [await loginAny("דנה", password), await loginAny("גיל", password)];
check("a Hebrew name logs in, FRC and FTC", r[0][0]?.user_id === "he1" && r[1][0]?.user_id === "he2", r);
for (const who of ["lead2", "scout"]) {
  r = [await as(who, "admin_accounts"), await rename(who, "frc", "he1", "Dana"), await englishOnly(who, false)];
  check(`${who} is no admin: no list, no renaming, no switch`, r.every((x) => x.body?.code === "42501"), r);
}
r = await as("f-lead", "admin_accounts");
check("an FTC Leader is no admin either", r.body?.code === "28000", r);
r = (await as("admin", "admin_accounts")).body;
const counts = await one(`select (select count(*) from public.app_users)::int as frc, (select count(*) from public.ftc_users)::int as ftc`);
check("an admin gets every account of FRC and FTC, with team and role",
  r.length === counts.frc + counts.ftc &&
  r.some((x) => x.program === "frc" && x.user_id === "he1" && x.user_name === "דנה" && x.team_number === 1937 && x.user_role === "Scouter") &&
  r.some((x) => x.program === "ftc" && x.user_id === "he2" && x.team_number === 9662) &&
  r.some((x) => x.user_id === "admin"), r);
check("the list has no passwords", !JSON.stringify(r).includes(password));
r = await englishOnly("admin", true);
check("the switch is refused while a Hebrew name is left", r.body?.code === "P0001" && !(await options()).english_names, r);
r = [await rename("admin", "frc", "he1", "admin"), await rename("admin", "frc", "he1", ftcName.toUpperCase()),
  await rename("admin", "ftc", "he2", "Admin"), await rename("admin", "ftc", "he2", ftcName)];
check("a taken name is refused, in the same program and in the other",
  r.every((x) => /already taken/.test(x.body?.message ?? "")), r);
r = [await rename("admin", "frc", "he1", "דנה כהן"), await rename("admin", "frc", "he1", " "),
  await rename("admin", "ftc", "he1", "Dana"), await rename("admin", "frc", "nobody", "Dana")];
check("no Hebrew, no empty name, and no unknown account",
  r[0].body?.code === "22023" && r[1].body?.code === "22023" && r[2].body?.code === "P0002" && r[3].body?.code === "P0002", r);
r = await rename("admin", "frc", "he1", " Dana ");
check("an admin renames an FRC account", r.body === "Dana", r);
r = [await loginAny("dana", password), await loginAny("דנה", password)];
check("the person logs in with the new name and the old password",
  r[0][0]?.user_id === "he1" && r[1].length === 0, r);
r = [await as("he1", "account_name"), await rpc(db, "account_name", { p_user_id: "he1", p_password: "he1-token" }),
  await rpc(db, "account_name", { p_user_id: "he1", p_password: "wrong" })];
check("open sign-ins keep working and hear the new name",
  r[0].body === "Dana" && r[1].body === "Dana" && r[2].body?.code === "28000", r);
r = await englishOnly("admin", true);
check("the switch is refused for an FTC name too", r.body?.code === "P0001" && !(await options()).english_names, r);
r = [await rename("admin", "ftc", "he2", "Gil 2"), await as("he2", "ftc_account_name")];
check("an admin renames an FTC account", r[0].body === "Gil 2" && r[1].body === "Gil 2", r);
r = await englishOnly("admin", true);
check("without Hebrew names the switch turns on", r.body === true && (await options()).english_names === true, r);
const whyNot = async (sql) => {
  try { await db.query(sql); return ""; } catch (e) { return e.message; }
};
await db.query("insert into public.team_catalog (team_number, team_name) values (4590, 'Test') on conflict do nothing");
await db.query(`insert into public.team_role_codes (team_number, strategy_code, leader_code, scouter_code) values (4590, 'st-test', 'le-test', 'sc-test')
  on conflict (team_number) do update set scouter_code = 'sc-test'`);
await db.query(`insert into public.ftc_team_codes (team_number, scouter_code) values (9662, 'sc-test')
  on conflict (team_number) do update set scouter_code = 'sc-test'`);
const signUp = (fn, id, name, team) => rpc(db, fn, { p_id: id, p_name: name, p_password: "סיסמה-1",
  p_role: "Scouter", p_code: "sc-test", p_team_number: team, p_team_name: "Test" });
r = [await signUp("app_signup", "n1", "נועם", 4590), await signUp("ftc_signup", "n2", "נועם", 9662),
  await rpc(db, "profile_update", { p_user_id: "he1", p_current_password: password, p_new_name: "דנה", p_new_password: password }),
  await rpc(db, "ftc_profile_update", { p_user_id: "he2", p_current_password: password, p_new_name: "גיל", p_new_password: password })];
check("then the server refuses Hebrew names, in a sign-up and in the profile",
  r.every((x) => x.body?.code === "22023" && /English/.test(x.body.message)), r);
r = [await signUp("app_signup", "n1", "Noam", 4590), await signUp("ftc_signup", "n2", "Noam F", 9662)];
check("an English name signs up, and the password may still be Hebrew",
  r[0].body?.[0]?.user_name === "Noam" && r[1].body?.[0]?.user_name === "Noam F" &&
  (await loginAny("Noam", "סיסמה-1")).length === 1, r);
check("no other way in either", /English/.test(await whyNot(
  "update public.app_users set name = 'דנה' where id = 'he1'")));
r = [await as("lead2", "admin_leaders"), await as("admin", "admin_leaders")];
check("admin_leaders answers older apps as before",
  r[0].body?.code === "42501" && r[1].body?.length > 0 &&
  r[1].body.every((x) => Object.keys(x).sort().join() === "program,team_number,user_id,user_name") &&
  !r[1].body.some((x) => ["he1", "he2", "admin"].includes(x.user_id)), r);
row1 = await one(`select c.relrowsecurity as rls, has_table_privilege('anon', c.oid, 'select,insert,update,delete') as anon,
  has_function_privilege('anon', 'public.app_options()', 'execute') as options
  from pg_class c where c.oid = 'public.app_settings'::regclass`);
check("nobody writes the switch directly, and everybody can read it", row1.rls && !row1.anon && row1.options, row1);

// --- V3.3: scouting an event together --------------------------------------------------------
// The same for FRC and FTC. Team A makes the plan; B shares all, C only what V3.2
// asked, D said No, and E gave no answer.
for (const program of ["frc", "ftc"]) {
  const ftc = program === "ftc";
  const users = ftc ? "ftc_users" : "app_users", jobsTable = ftc ? "ftc_match_assignments" : "match_assignments";
  const formTable = ftc ? "ftc_scouting" : "Scouting", ev = ftc ? "2627-SHARE" : "2027together";
  const say = (what) => `${program.toUpperCase()}: ${what}`;
  const id = (team, role) => `${program}-${team}-${role}`;
  const fn = (name) => (ftc ? "ftc_" : "") + name;
  const teams = { A: 7001, B: 7002, C: 7003, D: 7004, E: 7005 };
  for (const [team, number] of Object.entries(teams)) {
    for (const [who, role] of [["lead", "Leader"], ["strat", "Strategy"], ["s1", "Scouter"], ["s2", "Scouter"]]) {
      await db.query(`insert into public.${users} (id, name, password, role, team_number, team_name) values ($1, $2, $3, $4, $5, $6)`,
        [id(team, who), `First${team}${who} Family${program}`, password, role, number, `Team${team}`]);
    }
  }
  const send = (team, who, n, more = {}) => as(id(team, who), fn("submit_scouting"), {
    p_row: row(`${program}${team}${who}${n}`, { competition: ev, matchNum: n, scouterId: id(team, who),
      scouterName: `First${team}${who} Family${program}`, uniqueKey: `${ev}_${n}_${id(team, who)}`, ...filled, ...more }),
  });
  for (const team of "ABCDE") for (let n = 1; n <= 4; n++) await send(team, "s1", n, { notes: `note of ${team}` });
  const answer = (team, yes, who = "lead") => as(id(team, who), fn("team_sharing_answer"), { p_shared: yes });
  r = [await answer("A", true, "s1"), await answer("A", true, "strat"), await answer("A", null)];
  check(say("only a Leader answers, with Yes or No"), r.every((x) => x.status >= 400), r);
  for (const team of "AB") await answer(team, true);
  await answer("D", false);
  await db.query(`insert into public.${fn("team_sharing")} (team_number, shared, level, decided_by) values ($1, true, 1, 'x')`, [teams.C]);
  const status = async (team, who = "lead") => (await as(id(team, who), fn("network_status"), { p_competition: ev })).body;
  r = [];
  for (const team of "ABCDE") r.push(await status(team));
  check(say("the app hears which question was answered"),
    r.map((x) => `${x.sharing}/${x.sharing_level}/${x.data_open}`).join() === "true/2/true,true/2/true,true/1/true,false/0/false,null/null/true", r);
  check(say("an account that is not on the admin list is no admin"), r.every((x) => x.admin === false && x.coordinator === false), r);

  const forms = (team, kind = "match", more = {}, who = "s1") =>
    as(id(team, who), fn("shared_forms_since"), { p_competition: ev, p_kind: kind, ...more });
  const from = (r, team) => (r.body ?? []).filter((x) => x.scoutingTeam === teams[team]);
  r = await forms("A");
  check(say("a sharing team gets the match forms of all but the team that said No"),
    "ABCE".split("").every((t) => from(r, t).length === 4) && r.body.length === 16, r);
  check(say("first names only between teams that share all"),
    from(r, "B").every((x) => x.scouterName === "FirstBs1, 7002") && from(r, "C").every((x) => x.scouterName === "Team 7003") &&
    from(r, "E").every((x) => x.scouterName === "Team 7005"), r.body?.map((x) => x.scouterName));
  const clean = (x) => !/Family|-s1|-s2|-lead|-strat/.test(JSON.stringify(x));
  check(say("no account id, family name or own question of another team"),
    r.body.every((x) => !("extraRef" in x) && !("extraAnswers" in x)) &&
    r.body.filter((x) => x.scoutingTeam !== teams.A).every(clean), from(r, "B")[0]);
  check(say("the notes come along"), from(r, "B").every((x) => x.notes === "note of B"));
  for (const team of "CE") {
    r = await forms(team);
    check(say(`team ${team} gets no name at all`), r.body?.length === 16 && r.body.every((x) => /^Team \d+$/.test(x.scouterName)), r);
  }
  r = [await forms("D"), await as(id("D", "s1"), fn("shared_forms_changes"), { p_competition: ev, p_since: null }),
    await as(id("D", "lead"), fn("shared_plan_get"), { p_competition: ev }),
    await as(id("D", "lead"), fn("leader_set_event_pool"), { p_competition: ev, p_user_ids: [id("D", "s1")] })];
  check(say("the team that said No gets nothing"), r.every((x) => x.body?.code === "42501"), r);
  r = [await forms("A", "nothing"), await forms("A", null)];
  check(say("an unknown kind is refused"), r.every((x) => x.body?.code === "22023"), r);
  const page = [await forms("A", "match", { p_limit: 10 })];
  const last = page[0].body.at(-1);
  page.push(await forms("A", "match", { p_limit: 10, p_after_at: last.updated_at, p_after_id: last.ID }));
  check(say("the forms come page by page"), page[0].body.length === 10 && page[1].body.length === 6 &&
    new Set(page.flatMap((x) => x.body.map((f) => f.ID))).size === 16, page.map((x) => x.body?.length));
  const beforeAt = (await one("select clock_timestamp()::text as t")).t;
  const changes = async (team = "A", since = beforeAt) =>
    (await as(id(team, "s1"), fn("shared_forms_changes"), { p_competition: ev, p_since: since })).body;
  const state = (await changes()).state;
  await send("B", "s1", 1, { notes: "sent again", ID: `${program}Bagain` });
  r = await forms("A", "match", { p_since: last.updated_at });
  const again = from(r, "B").find((x) => x.notes === "sent again");
  const firstOne = page.flatMap((x) => x.body).find((x) => x.ID === `${program}Bs11`);
  check(say("a form that was sent again has the mark of the one before"), !!again && again.uniqueKey === firstOne.uniqueKey && again.ID !== firstOne.ID, r);
  check(say("and the one before is gone"), (await changes()).match?.join() === `${program}Bs11`, await changes());
  await as(id("B", "lead"), fn("leader_edit_form"), { p_kind: "match", p_row: row(`${program}Bs12`, { competition: ev, matchNum: 2,
    scouterId: id("B", "s1"), uniqueKey: `${ev}_2_${id("B", "s1")}`, ...filled, notes: "corrected" }) });
  r = [await changes(), (await forms("A", "match", { p_since: last.updated_at })).body];
  check(say("a corrected form is not gone"), !r[0].match.includes(`${program}Bs12`) && r[1].some((x) => x.notes === "corrected"), r);
  check(say("the mark of the answers is the same until a team answers"), (await changes()).state === state);

  // Super and pit forms.
  if (ftc) {
    r = [await forms("A", "super"), await forms("A", "pit")];
    check(say("there are only match forms"), r.every((x) => x.body?.code === "22023"), r);
  } else {
    for (const team of "ABCDE") {
      const own = { competition: ev, scouterId: id(team, "strat"), scouterName: `First${team}strat Familyfrc`, extraAnswers: "secret" };
      await fill("SuperScouting", { ...own, ID: `sup${team}`, uniqueKey: `${ev}_sup_${id(team, "strat")}` });
      await fill("pit_scouting", { ...own, id: `pit${team}`, uniqueKey: `${ev}_pit_${id(team, "strat")}` });
    }
    for (const kind of ["super", "pit"]) {
      r = await forms("A", kind);
      check(say(`${kind}: only between teams that share all, with first names`),
        r.body?.map((x) => x.scouterName).sort().join("; ") === "FirstAstrat, 7001; FirstBstrat, 7002" &&
        from(r, "B").every(clean) && r.body.every((x) => !("extraAnswers" in x)), r);
      r = [await forms("C", kind), await forms("E", kind), await forms("D", kind)];
      check(say(`${kind}: not for the others`), r.every((x) => x.body?.code === "42501"), r);
      const at = (await forms("A", kind)).body.at(-1).updated_at;
      check(say(`${kind}: only forms that changed`), (await forms("A", kind, { p_since: at })).body?.length === 0);
    }
    await db.query(`delete from public."SuperScouting" where "ID" = 'supB'`);
    check(say("a deleted Super form is gone"), (await changes()).super?.join() === "supB");
  }

  // Coordinators.
  const setCoordinator = (who, member, on, competition = ev) => as(who, "admin_coordinator_set",
    { p_program: program, p_competition: competition, p_member_id: member, p_on: on });
  const coordinators = (who) => as(who, "admin_coordinators", { p_program: program, p_competition: ev });
  r = [await setCoordinator("scout", id("A", "lead"), true), await coordinators("scout"), await setCoordinator("f-lead", id("A", "lead"), true)];
  check(say("only an admin names coordinators"), r.every((x) => x.status >= 400), r);
  r = [];
  for (const who of [id("A", "s1"), id("C", "lead"), id("D", "lead"), id("E", "lead"), "nobody"]) r.push(await setCoordinator("admin", who, true));
  check(say("only a Leader of a team that shares all can be one"), r.every((x) => x.body?.code === "42501"), r);
  check(say("a coordinator is named for an event"), (await setCoordinator("admin", id("A", "lead"), true, " ")).body?.code === "22023");
  r = [await setCoordinator("admin", id("A", "lead"), true), await coordinators("admin")];
  check(say("an admin names a coordinator"), r[0].body === true &&
    r[1].body?.filter((x) => x.team_number > 7000).map((x) => `${x.team_number}${x.coordinator}`).join() === "7001true,7002false", r);
  check(say("the app hears it, for this event only"), (await status("A")).coordinator === true && (await status("B")).coordinator === false &&
    (await as(id("A", "lead"), fn("network_status"), { p_competition: "elsewhere" })).body.coordinator === false);

  // The shared plan.
  const getPlan = (team, who = "lead") => as(id(team, who), fn("shared_plan_get"), { p_competition: ev });
  const give = (team, ids, who = "lead") => as(id(team, who), fn("leader_set_event_pool"), { p_competition: ev, p_user_ids: ids });
  r = [await getPlan("A", "s1"), await getPlan("B", "strat"), await getPlan("C"), await getPlan("E")];
  check(say("only Leaders of teams that share all see the plan"), r.every((x) => x.body?.code === "42501"), r);
  r = [await give("A", [id("A", "s1")], "s1"), await give("B", [id("A", "s1")]), await give("C", [id("C", "s1")])];
  check(say("only a Leader gives scouts, of the own team, when it shares all"), r.every((x) => x.status >= 400), r);
  r = [await give("A", [id("A", "s1"), id("A", "strat")]), await give("B", [id("B", "s1"), id("B", "s2")])];
  check(say("teams give scouts"), r.every((x) => x.body === 2), r);
  const ownJob = (team, who, match, robot = 999) => 
    rpc(db, fn("leader_set_match_assignments"), { p_requester_id: id(team, "lead"), p_password: password, p_competition_id: ev,
      p_rows: [{ assigned_to: id(team, who), match_number: match, team_number: robot }] });
  await ownJob("B", "s1", 5);
  r = (await getPlan("A")).body;
  const person = (name) => r.pool.find((x) => x.user_name === name)?.user_id;
  check(say("the coordinator gets the scouts with first names"), r.coordinator && r.pool.map((x) => `${x.user_name} ${x.scout_team}`).join() ===
    "FirstAs1 7001,FirstAstrat 7001,FirstBs1 7002,FirstBs2 7002" && clean(r.pool), r.pool);
  check(say("and when they are busy, without the robot"), r.busy.length === 1 && r.busy[0].assigned_to === person("FirstBs1") &&
    r.busy[0].match_number === 5 && !("team_number" in r.busy[0]), r.busy);
  check(say("a Leader sees which scouts the own team gives"), r.mine.join() === [id("A", "s1"), id("A", "strat")].sort().join(), r.mine);
  const b1 = person("FirstBs1"), b2 = person("FirstBs2"), a1 = person("FirstAs1"), aStrat = person("FirstAstrat");
  const save = (rows, clear = [], who = id("A", "lead")) => as(who, fn("coordinator_save_shared_plan"), { p_competition: ev, p_clear: clear, p_rows: rows });
  const job = (who, match, robot, more = {}) => ({ assigned_to: who, match_level: "qm", set_number: 1, match_number: match, team_number: robot, ...more });
  r = [await save([job(b1, 1, 254)], [], id("B", "lead")), await save([job("nobody", 1, 254)]), await save([job(b1, 0, 254)]),
    await save([job(b1, 1, 254, { kind: "super" })]), await save([job(b1, 1, 254), job("nobody", 1, 118)])];
  check(say("a plan of somebody else, or with a wrong row, is refused"), r.every((x) => x.status >= 400) &&
    (await getPlan("A")).body.plan.length === 0, r);
  r = await save([job(b1, 1, 254), job(b2, 1, 118), job(a1, 1, 1690), job(aStrat, 2, 254), job(b1, 5, 254)]);
  check(say("the own assignment of a team stays, and the answer counts what was saved"), r.body === 4, r);
  r = (await getPlan("B")).body;
  check(say("every Leader sees the whole plan, with first names"), r.plan.map((x) => `${x.match_number} ${x.user_name} ${x.scout_team} ${x.team_number}`).join() ===
    "1 FirstAs1 7001 1690,1 FirstBs1 7002 254,1 FirstBs2 7002 118,2 FirstAstrat 7001 254" && clean(r.plan) &&
    r.coordinator === false && r.pool === null && r.busy === null && r.coordinators.map((x) => x.name + x.team).join() === "FirstAlead7001", r);
  const myJobs = async (team, who) => (await as(id(team, who), fn("my_match_assignments"))).body.map((x) => `${x.match_number}:${x.team_number}`).sort().join();
  check(say("a scout finds it in the normal list"), (await myJobs("B", "s1")) === "1:254,5:999", await myJobs("B", "s1"));
  await ownJob("B", "s1", 1, 888);
  r = [await myJobs("B", "s1"), (await save([job(b1, 1, 254)])).body, await myJobs("B", "s1")];
  check(say("the own assignment of a team replaces the shared one"), r.join("|") === "1:888,5:999|0|1:888,5:999", r);
  r = [(await save([job(b2, 1, 2056)], ["qm_1_1"])).body, (await getPlan("A")).body.plan.map((x) => `${x.match_number}:${x.team_number}`).join(), await myJobs("B", "s1")];
  check(say("a match is planned again, and own assignments are not cleared"), r.join("|") === "1|1:2056,2:254|1:888,5:999", r);
  await give("B", [id("B", "s1")]);
  check(say("a scout who is not given anymore leaves the plan"), (await getPlan("A")).body.plan.length === 1 && (await myJobs("B", "s2")) === "");
  await give("B", [id("B", "s1"), id("B", "s2")]);
  await save([job(b2, 3, 254)]);
  r = [(await answer("B", false)).body, await getPlan("A"), await myJobs("B", "s2"), await myJobs("B", "s1"), (await changes()).state !== state];
  check(say("a team that says No leaves the plan and keeps its own assignments"), r[0] === false &&
    r[1].body.plan.every((x) => x.scout_team === 7001) && r[1].body.pool.every((x) => x.scout_team === 7001) &&
    r[2] === "" && r[3] === "1:888,5:999" && r[4], r);
  check(say("and its forms are not sent anymore"), from(await forms("A"), "B").length === 0);
  await answer("B", true);
  check(say("after a new Yes it has to give its scouts again"), (await getPlan("B")).body.mine.length === 0);
  await answer("A", false);
  r = [await status("A"), await save([])];
  check(say("a coordinator whose team says No makes no plan"), r[1].body?.code === "42501" && (await getPlan("B")).body.coordinators.length === 0, r);
  await answer("A", true);
  r = [await setCoordinator("admin", id("A", "lead"), false), await status("A")];
  check(say("an admin takes it back"), r[0].body === false && r[1].coordinator === false, r);

  // An admin turns sharing on again: what V3.2 asked, not more.
  await answer("B", false);
  const list = ftc ? "admin_ftc_private_teams" : "admin_private_teams", on = ftc ? "admin_ftc_sharing_on" : "admin_team_sharing_on";
  r = [await as("scout", list), await as("scout", on, { p_team: teams.B }), await as("admin", on, { p_team: teams.E })];
  check(say("only an admin, and only a team that answered"), r.every((x) => x.status >= 400), r);
  r = (await as("admin", list)).body;
  check(say("an admin sees the teams that said No"), r.filter((x) => x.team_number > 7000).map((x) => `${x.team_number}${x.team_name}`).join() === "7002TeamB,7004TeamD", r);
  r = [(await as("admin", on, { p_team: teams.B })).body, await status("B")];
  check(say("turned on by an admin: without the names, Super, pit and the plan"), r[0] === true && r[1].sharing === true && r[1].sharing_level === 1 &&
    (await getPlan("B")).body?.code === "42501" && from(await forms("A"), "B").every((x) => x.scouterName === "Team 7002"), r);
  if (!ftc) {
    await answer("B", true);
    await as(id("B", "lead"), "team_sharing_set", { p_shared: true });
    check(say("an older app's Yes does not take back the newer one"), (await status("B")).sharing_level === 2);
    await as(id("B", "lead"), "team_sharing_set", { p_shared: false });
    await as(id("B", "lead"), "team_sharing_set", { p_shared: true });
    check(say("an older app's Yes after a No is the old one"), (await status("B")).sharing_level === 1);
  }
  row1 = await one(`select count(*)::int as n from public."${formTable}" where competition = $1`, [ev]);
  check(say("no form was lost on the way"), row1.n === 20, row1);
  check(say("nor an own assignment"), (await one(`select count(*)::int as n from public.${jobsTable} where competition_id = $1 and not shared`, [ev])).n === 2);
}
// FTC accounts can choose their id: that of an FRC admin gives nothing.
await db.query(`insert into public.ftc_users (id, name, password, role, team_number, team_name) values ('admin', 'Not An Admin', $1, 'Leader', 7002, 'TeamB')`, [password]);
r = (await as("admin", "ftc_network_status", { p_competition: "2627-SHARE" })).body;
check("FTC: an account with the id of an admin is not one", r.admin === false && r.coordinator === false, r);
await db.query("delete from public.ftc_users where id = 'admin'");
row1 = (await db.query(`select p.proname as name from pg_proc p where p.pronamespace = 'public'::regnamespace
  and has_function_privilege('anon', p.oid, 'execute')
  and p.proname = any($1)`, [["shared_kinds", "shared_forms_check", "first_name", "shared_person", "team_shares_all", "team_sharing_left",
  "network_makes_plan", "ftc_shared_kinds", "ftc_network_is_admin", "ftc_network_is_coordinator", "ftc_network_team_forms",
  "ftc_team_is_private", "ftc_team_shares_all", "ftc_team_sharing_left", "ftc_network_data_open", "ftc_network_makes_plan", "ftc_shared_forms_check"]])).rows;
check("nobody calls the helpers directly", row1.length === 0, row1);
row1 = [];
for (const table of ["ftc_team_sharing", "ftc_event_coordinators", "ftc_event_pool"]) {
  const t = await one(`select relrowsecurity as rls, has_table_privilege('anon', oid, 'select,insert,update,delete') as anon
    from pg_class where oid = $1::regclass`, [`public.${table}`]);
  if (!t.rls || t.anon) row1.push(table);
}
check("nobody reads the FTC sharing tables directly", row1.length === 0, row1);

// --- A third run, now with data ------------------------------------------------------------
const everything = async () => {
  const tables = (await db.query(
    "select tablename as t from pg_tables where schemaname = 'public' order by 1")).rows;
  const all = {};
  for (const { t } of tables) {
    all[t] = (await db.query(`select md5(coalesce(string_agg(x::text, '|' order by x::text), '')) as h from public."${t}" x`)).rows[0].h;
  }
  return all;
};
const was = await everything();
try {
  await runSetup(db);
  const is = await everything();
  const changed = Object.keys(is).filter((t) => is[t] !== was[t]);
  check("running the setup again changes no row", changed.length === 0, changed);
  check("the switch stays on", (await options()).english_names === true);
  r = await englishOnly("admin", false);
  check("an admin can turn it off again", r.body === false && (await options()).english_names === false, r);
} catch (e) {
  check("running the setup again changes no row", false, e.message);
}

console.log(failed ? `${failed} FAILED` : "ALL OK");
process.exit(failed ? 1 : 0);
