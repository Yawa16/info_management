import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";
import { validateJobForm } from "../lib/human-resources/form.ts";

function actionHarness(allowed, { role = "user", rpcError = null } = {}) {
  const calls = [];
  const dependencies = {
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" }, role }) },
    "@/lib/auth/permissions": { hasRight: async (_id, module, action) => {
      calls.push({ module, action });
      return allowed;
    } },
    "@/lib/human-resources/form": { validateJobForm },
    "@/lib/auth/rights-check": { isManagerRole: (value) => value === "admin" || value === "superadmin" },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => ({
      rpc: async (name, args) => { calls.push({ name, args }); return { error: rpcError }; },
    }) },
  };
  const source = fs.readFileSync(new URL("../lib/actions/jobs.ts", import.meta.url), "utf8");
  const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.CommonJS } }).outputText;
  const exports = {};
  vm.runInNewContext(js, {
    exports,
    require: (name) => {
      if (!(name in dependencies)) throw new Error(`Unexpected dependency: ${name}`);
      return dependencies[name];
    },
    console,
  });
  return { saveJob: exports.saveJob, changeJobStatus: exports.changeJobStatus, calls };
}

function validForm() {
  const form = new FormData();
  form.set("code", "J-001");
  form.set("description", "Software Engineer");
  return form;
}

test("server requires the matching Job Add or Edit right", async () => {
  for (const [code, action] of [[null, "job_add"], ["J-001", "job_edit"]]) {
    const { saveJob, calls } = actionHarness(false);
    const result = await saveJob(code, validForm());
    assert.equal(result.status, "error");
    assert.match(result.message, /permission/);
    assert.equal(calls[0].action, action);
    assert.equal(calls.some((call) => call.name), false);
  }
});

test("authorized saves validate fields and pass the actor to the RPC", async () => {
  const { saveJob, calls } = actionHarness(true);
  const result = await saveJob(null, validForm());
  assert.equal(result.status, "success");
  const rpc = calls.find((call) => call.name);
  assert.equal(rpc.name, "save_job_form");
  assert.equal(rpc.args.p_actor_id, "actor-id");
  assert.equal(rpc.args.p_job_code, "J-001");
  assert.equal(rpc.args.p_job_desc, "Software Engineer");
  assert.equal(rpc.args.p_is_edit, false);
  assert.equal(calls.at(-1).revalidate, "/human-resources/jobs");
});

test("invalid fields and attempts to change a job code never reach the database", async () => {
  const invalidForm = actionHarness(true);
  const form = validForm();
  form.set("description", "");
  assert.equal((await invalidForm.saveJob(null, form)).status, "error");
  assert.equal(invalidForm.calls.some((call) => call.name), false);

  const changedCode = actionHarness(true);
  const changedForm = validForm();
  changedForm.set("code", "J-002");
  assert.match((await changedCode.saveJob("J-001", changedForm)).message, /cannot be changed/);
  assert.equal(changedCode.calls.some((call) => call.name), false);

  const edit = actionHarness(true);
  assert.equal((await edit.saveJob("J-001", validForm())).status, "success");
  assert.equal(edit.calls.find((call) => call.name).args.p_is_edit, true);
});

test("delete requires Job Delete and restore requires a manager", async () => {
  const noDelete = actionHarness(false);
  const deniedDelete = await noDelete.changeJobStatus("J-001", "delete");
  assert.match(deniedDelete.message, /permission/);
  assert.equal(noDelete.calls[0].action, "job_delete");
  assert.equal(noDelete.calls.some((call) => call.name), false);

  const regularUser = actionHarness(true);
  const deniedRestore = await regularUser.changeJobStatus("J-001", "restore");
  assert.match(deniedRestore.message, /Admin or Superadmin/);
  assert.equal(regularUser.calls.some((call) => call.name), false);
});

test("authorized status changes use the actor and preserve the requested operation", async () => {
  for (const [role, operation] of [["user", "delete"], ["admin", "restore"], ["superadmin", "restore"]]) {
    const { changeJobStatus, calls } = actionHarness(true, { role });
    const result = await changeJobStatus("J-001", operation);
    assert.equal(result.status, "success");
    const rpc = calls.find((call) => call.name);
    assert.equal(rpc.name, "change_job_status");
    assert.equal(rpc.args.p_actor_id, "actor-id");
    assert.equal(rpc.args.p_job_code, "J-001");
    assert.equal(rpc.args.p_operation, operation);
    assert.equal(calls.at(-1).revalidate, "/human-resources/jobs");
  }
});

test("invalid status actions and database failures are returned without refresh", async () => {
  const invalid = actionHarness(true);
  assert.equal((await invalid.changeJobStatus("", "delete")).status, "error");
  assert.equal((await invalid.changeJobStatus("J-001", "other")).status, "error");
  assert.equal(invalid.calls.some((call) => call.name), false);

  const failure = actionHarness(true, { rpcError: { code: "XX000", message: "database error" } });
  assert.equal((await failure.changeJobStatus("J-001", "delete")).status, "error");
  assert.equal(failure.calls.some((call) => call.revalidate), false);
});
