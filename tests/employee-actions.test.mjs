import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";
import { validateEmployeeForm } from "../lib/human-resources/employee-form.ts";

function actionHarness(allowed, {
  rpcError = null,
  canViewHistory = true,
  currentSalary = 45000.5,
} = {}) {
  const calls = [];
  const client = {
    from: (table) => ({
      select: (columns) => {
        calls.push({ table, columns });
        return {
          single: async () => {
            return {
              data: {
                emp_no_max_length: 5,
                first_name_max_length: 15,
                last_name_max_length: 15,
              },
              error: null,
            };
          },
          eq: (column, value) => ({
            maybeSingle: async () => {
              calls.push({ table, filter: [column, value] });
              return { data: { salary: currentSalary }, error: null };
            },
          }),
        };
      },
    }),
    rpc: async (name, args) => {
      calls.push({ name, args });
      return { error: rpcError };
    },
  };
  const dependencies = {
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": { requireApprovedUser: async () => ({ user: { id: "actor-id" } }) },
    "@/lib/auth/permissions": {
      hasRight: async (id, module, action) => {
        calls.push({ id, module, action });
        return action === "job_history_view" ? canViewHistory : allowed;
      },
    },
    "@/lib/auth/rights-check": {
      isManagerRole: (role) => role === "admin" || role === "superadmin",
    },
    "@/lib/human-resources/employee-form": { validateEmployeeForm },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => client },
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
  return { saveEmployee: exports.saveEmployee, calls };
}

function validForm() {
  const form = new FormData();
  form.set("employeeNo", "E1234");
  form.set("firstName", "Ada");
  form.set("lastName", "Lovelace");
  form.set("gender", "F");
  form.set("birthDate", "1990-01-01");
  form.set("hireDate", "2020-01-01");
  form.set("separationDate", "");
  form.set("jobCode", "J001");
  form.set("departmentCode", "D01");
  form.set("effectiveDate", "2020-01-01");
  form.set("salary", "45000.50");
  return form;
}

test("Employee Add and Edit rights are checked before reading form data or calling the RPC", async () => {
  for (const [employeeNo, action] of [[null, "employee_add"], ["E1234", "employee_edit"]]) {
    const harness = actionHarness(false);
    const result = await harness.saveEmployee(employeeNo, validForm());
    assert.equal(result.status, "error");
    assert.match(result.message, /permission/);
    assert.equal(harness.calls[0].action, action);
    assert.equal(harness.calls.some((call) => call.name), false);
  }
});

test("authorized creation sends only validated employee and assignment fields", async () => {
  const harness = actionHarness(true);
  const result = await harness.saveEmployee(null, validForm());
  assert.equal(result.status, "success");
  const rpc = harness.calls.find((call) => call.name);
  assert.equal(rpc.name, "save_employee_form");
  assert.deepEqual(
    { ...rpc.args },
    {
      p_actor_id: "actor-id",
      p_emp_no: "E1234",
      p_first_name: "Ada",
      p_last_name: "Lovelace",
      p_gender: "F",
      p_birth_date: "1990-01-01",
      p_hire_date: "2020-01-01",
      p_sep_date: null,
      p_job_code: "J001",
      p_dept_code: "D01",
      p_eff_date: "2020-01-01",
      p_salary: 45000.5,
      p_is_edit: false,
    },
  );
  assert.equal(harness.calls.at(-1).revalidate, "/human-resources/employees");
});

test("invalid values and attempts to change an employee number do not reach the RPC", async () => {
  const missingSalary = actionHarness(true);
  const formWithNoSalary = validForm();
  formWithNoSalary.set("salary", "");
  assert.match((await missingSalary.saveEmployee(null, formWithNoSalary)).message, /Salary is required/);
  assert.equal(missingSalary.calls.some((call) => call.name), false);

  const changedNo = actionHarness(true);
  const changed = validForm();
  changed.set("employeeNo", "E9999");
  assert.match((await changedNo.saveEmployee("E1234", changed)).message, /cannot be changed/);
  assert.equal(changedNo.calls.some((call) => call.name), false);

  const edit = actionHarness(true);
  assert.equal((await edit.saveEmployee("E1234", validForm())).status, "success");
  assert.equal(edit.calls.find((call) => call.name).args.p_is_edit, true);
});

test("employee edits without View Job History preserve the current salary server-side", async () => {
  const harness = actionHarness(true, { canViewHistory: false });
  const form = validForm();
  form.set("salary", "");

  const result = await harness.saveEmployee("E1234", form);
  assert.equal(result.status, "success");
  const rpc = harness.calls.find((call) => call.name);
  assert.equal(rpc.args.p_salary, 45000.5);
  assert.ok(harness.calls.some((call) =>
    call.table === "employee_form_current_assignments"
    && call.columns === "salary",
  ));
});

test("database failures are surfaced without reporting success or refreshing", async () => {
  const harness = actionHarness(true, {
    rpcError: { code: "23503", message: "Invalid Job or Department: select active records." },
  });
  const result = await harness.saveEmployee(null, validForm());
  assert.equal(result.status, "error");
  assert.match(result.message, /active Job and Department/);
  assert.equal(harness.calls.some((call) => call.revalidate), false);
});

test("duplicate JobHistory effective dates are not reported as duplicate employee numbers", async () => {
  const harness = actionHarness(true, {
    rpcError: { code: "23505", message: 'duplicate key violates unique constraint "jobhistory_pkey"' },
  });
  const result = await harness.saveEmployee(null, validForm());
  assert.equal(result.status, "error");
  assert.match(result.message, /JobHistory assignment already exists/);
});
