import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";

function actionHarness({ role = "user", allowed = true, rpcError = null } = {}) {
  const calls = [];
  const dependencies = {
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": {
      requireApprovedUser: async () => ({ user: { id: "actor-id" }, role }),
    },
    "@/lib/auth/permissions": {
      hasRight: async (id, module, action) => {
        calls.push({ id, module, action });
        return allowed;
      },
    },
    "@/lib/auth/rights-check": {
      isManagerRole: (candidate) => candidate === "admin" || candidate === "superadmin",
    },
    "@/lib/human-resources/employee-form": { validateEmployeeForm: () => ({ values: {} }) },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => ({
        rpc: async (name, args) => {
          calls.push({ name, args });
          return { error: rpcError };
        },
      }),
    },
  };
  const source = fs.readFileSync(new URL("../lib/actions/employees.ts", import.meta.url), "utf8");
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
  return { deleteEmployee: exports.deleteEmployee, restoreEmployee: exports.restoreEmployee, calls };
}

test("delete requires the Employee Delete right and rejects invalid employee numbers", async () => {
  const noRight = actionHarness({ allowed: false });
  const denied = await noRight.deleteEmployee("E1234");
  assert.equal(denied.status, "error");
  assert.match(denied.message, /permission/);
  assert.equal(noRight.calls[0].action, "employee_delete");
  assert.equal(noRight.calls.some((call) => call.name), false);

  const invalid = actionHarness();
  assert.equal((await invalid.deleteEmployee("E1234; DROP")).status, "error");
  assert.equal(invalid.calls.some((call) => call.name), false);
});

test("authorized delete calls only the soft-delete RPC and refreshes the employee views", async () => {
  const { deleteEmployee, calls } = actionHarness({ role: "user" });
  const result = await deleteEmployee("e1234");
  assert.equal(result.status, "success");
  const rpc = calls.find((call) => call.name);
  assert.equal(rpc.name, "soft_delete_employee");
  assert.equal(rpc.args.p_actor_id, "actor-id");
  assert.equal(rpc.args.p_emp_no, "E1234");
  assert.deepEqual(calls.slice(-2), [
    { revalidate: "/human-resources" },
    { revalidate: "/human-resources/employees" },
  ]);
});

test("restore is manager-only in the server action", async () => {
  const regularUser = actionHarness({ role: "user" });
  const denied = await regularUser.restoreEmployee("E1234");
  assert.equal(denied.status, "error");
  assert.match(denied.message, /Admin or Superadmin/);
  assert.equal(regularUser.calls.some((call) => call.name), false);

  for (const role of ["admin", "superadmin"]) {
    const { restoreEmployee, calls } = actionHarness({ role });
    const result = await restoreEmployee("e1234");
    assert.equal(result.status, "success");
    const rpc = calls.find((call) => call.name);
    assert.equal(rpc.name, "restore_employee");
    assert.equal(rpc.args.p_actor_id, "actor-id");
    assert.equal(rpc.args.p_emp_no, "E1234");
  }
});

test("database status errors are surfaced without reporting success or refreshing", async () => {
  const { deleteEmployee, calls } = actionHarness({
    role: "admin",
    rpcError: { code: "P0001", message: "Employee not found or already inactive." },
  });
  const result = await deleteEmployee("E1234");
  assert.equal(result.status, "error");
  assert.match(result.message, /no longer active/);
  assert.equal(calls.some((call) => call.revalidate), false);
});
