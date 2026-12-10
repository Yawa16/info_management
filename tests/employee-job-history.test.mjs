import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";

function loadModule(path, dependencies) {
  const source = fs.readFileSync(new URL(path, import.meta.url), "utf8");
  const js = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS },
  }).outputText;
  const exports = {};
  vm.runInNewContext(js, {
    exports,
    require: (name) => {
      if (!(name in dependencies)) throw new Error(`Unexpected dependency: ${name}`);
      return dependencies[name];
    },
    console,
  });
  return exports;
}

function form({
  effectiveDate = "2024-01-01",
  jobCode = "J001",
  departmentCode = "D01",
  salary = "42000.50",
} = {}) {
  const data = new FormData();
  data.set("effectiveDate", effectiveDate);
  data.set("jobCode", jobCode);
  data.set("departmentCode", departmentCode);
  data.set("salary", salary);
  return data;
}

function actionHarness({
  rights = [
    "employee_read",
    "job_history_view",
    "job_history_add",
    "job_history_edit",
    "job_history_delete",
  ],
  rpcError = null,
  history = [],
  role = "user",
  employeeStatus = "Active",
} = {}) {
  const calls = [];
  const client = {
    from: (table) => {
      calls.push({ table });
      const filters = [];
      const query = {
        select: (columns) => {
          calls.push({ select: columns, table });
          return query;
        },
        eq: (column, value) => {
          calls.push({ filter: [column, value], table });
          filters.push([column, value]);
          return query;
        },
        order: (column, options) => {
          calls.push({ order: [column, options] });
          return query;
        },
        maybeSingle: async () => ({
          data: { emp_no: "E-001", status: employeeStatus },
          error: null,
        }),
        overrideTypes: async () => ({
          data: history.filter((row) =>
            filters.every(([column, value]) => column !== "status" || row.status === value),
          ),
          error: null,
        }),
      };
      return query;
    },
    rpc: async (name, args) => {
      calls.push({ name, args });
      return { error: rpcError };
    },
  };
  const dependencies = {
    "next/cache": { revalidatePath: (path) => calls.push({ revalidate: path }) },
    "@/lib/auth/access": {
      requireApprovedUser: async () => ({ user: { id: "actor-id" }, role }),
    },
    "@/lib/auth/permissions": {
      hasRight: async (id, module, action) => {
        calls.push({ id, module, action });
        return rights.includes(action);
      },
    },
    "@/lib/auth/rights-check": {
      isManagerRole: (value) => value === "admin" || value === "superadmin",
    },
    "@/lib/human-resources/employee-job-history-form": {
      validateEmployeeJobHistoryForm: loadModule(
        "../lib/human-resources/employee-job-history-form.ts",
        {},
      ).validateEmployeeJobHistoryForm,
    },
    "@/lib/supabase/admin": { createSupabaseAdminClient: () => client },
  };
  return {
    actions: loadModule("../lib/actions/employee-job-history.ts", dependencies),
    calls,
  };
}

test("Job History form validates required fields, calendar dates, references, and salary", () => {
  const { validateEmployeeJobHistoryForm } = loadModule(
    "../lib/human-resources/employee-job-history-form.ts",
    {},
  );
  assert.deepEqual(
    JSON.parse(JSON.stringify(validateEmployeeJobHistoryForm(form()).values)),
    {
      effectiveDate: "2024-01-01",
      jobCode: "J001",
      departmentCode: "D01",
      salary: 42000.5,
    },
  );
  assert.match(validateEmployeeJobHistoryForm(form({ effectiveDate: "2024-02-30" })).error, /date/i);
  assert.match(validateEmployeeJobHistoryForm(form({ jobCode: "" })).error, /job/i);
  assert.match(validateEmployeeJobHistoryForm(form({ departmentCode: "" })).error, /department/i);
  assert.match(validateEmployeeJobHistoryForm(form({ salary: "-1" })).error, /salary/i);
  assert.match(validateEmployeeJobHistoryForm(form({ salary: "1.234" })).error, /salary/i);
});

test("Job History reads require Employee Read and View Job History before querying", async () => {
  for (const rights of [[], ["job_history_view"], ["employee_read"]]) {
    const { actions, calls } = actionHarness({ rights });
    const result = await actions.loadEmployeeJobHistory("E-001");
    assert.equal(result.status, "error");
    assert.match(result.message, /permission/i);
    assert.equal(Object.hasOwn(result, "rows"), false);
    assert.equal(calls.some((call) => call.table), false);
  }
});

test("unauthorized Job History reads return the authorization failure before validating request keys", async () => {
  const { actions, calls } = actionHarness({ rights: ["employee_read"] });
  const result = await actions.loadEmployeeJobHistory("../salary");

  assert.deepEqual(JSON.parse(JSON.stringify(result)), {
    status: "error",
    message: "You do not have permission to view Job History.",
  });
  assert.equal(calls.some((call) => call.table), false);
});

test("Job History loads active rows in ascending effective-date order for regular users", async () => {
  const history = [{
    effective_date: "2024-01-01",
    job_code: "J001",
    job_desc: "Analyst",
    dept_code: "D01",
    dept_name: "HR",
    salary: 42000,
    status: "Active",
    stamp: "CREATED actor 2024-01-01",
    is_current: true,
  }, {
    effective_date: "2023-01-01",
    job_code: "J002",
    job_desc: "Former role",
    dept_code: "D02",
    dept_name: "Former department",
    salary: 39000,
    status: "Inactive",
    stamp: "UPDATED actor 2024-01-01",
    is_current: false,
  }];
  const { actions, calls } = actionHarness({ history });
  const result = await actions.loadEmployeeJobHistory("E-001");
  assert.equal(result.status, "success");
  assert.deepEqual(JSON.parse(JSON.stringify(result.rows)), [{
    ...history[0],
    stamp: "",
  }]);
  assert.ok(calls.some((call) =>
    call.table === "employee_job_history_management"
    && call.filter?.[0] === "status"
    && call.filter?.[1] === "Active",
  ));
  assert.deepEqual(
    JSON.parse(JSON.stringify(calls.filter((call) => call.order))),
    [
      { order: ["effective_date", { ascending: true }] },
      { order: ["job_code", { ascending: true }] },
    ],
  );
});

test("regular users cannot load inactive employees; managers can see all history statuses", async () => {
  const restricted = actionHarness({ employeeStatus: "Inactive" });
  assert.equal((await restricted.actions.loadEmployeeJobHistory("E-001")).status, "error");
  assert.equal(
    restricted.calls.some((call) => call.table === "employee_job_history_management"),
    false,
  );

  const history = [{ effective_date: "2023-01-01", status: "Inactive" }];
  const manager = actionHarness({ role: "admin", employeeStatus: "Inactive", history });
  const result = await manager.actions.loadEmployeeJobHistory("E-001");
  assert.equal(result.status, "success");
  assert.deepEqual(JSON.parse(JSON.stringify(result.rows)), history);
  assert.equal(
    manager.calls.some((call) => call.table === "employee_job_history_management"
      && call.filter?.[0] === "status"),
    false,
  );
});

test("Add, Edit, and Delete Job History rights are checked before their RPC", async () => {
  const add = actionHarness({ rights: ["employee_read"] });
  const addResult = await add.actions.saveEmployeeJobHistory("E-001", null, null, form());
  assert.equal(addResult.status, "error");
  assert.match(addResult.message, /permission/i);
  assert.equal(add.calls.some((call) => call.name), false);

  const edit = actionHarness({ rights: ["employee_read", "job_history_add"] });
  const editResult = await edit.actions.saveEmployeeJobHistory("E-001", "J001", "2023-01-01", form());
  assert.equal(editResult.status, "error");
  assert.match(editResult.message, /permission/i);
  assert.equal(edit.calls.some((call) => call.name), false);

  const remove = actionHarness({ rights: ["employee_read"] });
  const deleteResult = await remove.actions.deleteEmployeeJobHistory("E-001", "J001", "2023-01-01");
  assert.equal(deleteResult.status, "error");
  assert.match(deleteResult.message, /permission/i);
  assert.equal(remove.calls.some((call) => call.name), false);
});

test("Authorized add and edit send validated fields and the original composite key", async () => {
  const add = actionHarness();
  assert.equal(
    (await add.actions.saveEmployeeJobHistory("E-001", null, null, form())).status,
    "success",
  );
  assert.deepEqual(
    JSON.parse(JSON.stringify(add.calls.find((call) => call.name))),
    {
      name: "manage_employee_job_history",
      args: {
        p_actor_id: "actor-id",
        p_operation: "add",
        p_emp_no: "E-001",
        p_original_job_code: null,
        p_original_eff_date: null,
        p_job_code: "J001",
        p_dept_code: "D01",
        p_eff_date: "2024-01-01",
        p_salary: 42000.5,
      },
    },
  );

  const edit = actionHarness();
  assert.equal(
    (await edit.actions.saveEmployeeJobHistory("E-001", "J001", "2023-01-01", form())).status,
    "success",
  );
  const editRpc = edit.calls.find((call) => call.name);
  assert.equal(editRpc.args.p_operation, "edit");
  assert.equal(editRpc.args.p_original_job_code, "J001");
  assert.equal(editRpc.args.p_original_eff_date, "2023-01-01");
});

test("Delete Job History calls the database soft-delete operation with its full key", async () => {
  const { actions, calls } = actionHarness();
  assert.equal(
    (await actions.deleteEmployeeJobHistory("E-001", "J001", "2023-01-01")).status,
    "success",
  );
  assert.deepEqual(
    JSON.parse(JSON.stringify(calls.find((call) => call.name))),
    {
      name: "manage_employee_job_history",
      args: {
        p_actor_id: "actor-id",
        p_operation: "delete",
        p_emp_no: "E-001",
        p_original_job_code: "J001",
        p_original_eff_date: "2023-01-01",
        p_job_code: null,
        p_dept_code: null,
        p_eff_date: null,
        p_salary: null,
      },
    },
  );
});

test("Invalid keys, dates, and salary values do not reach the database", async () => {
  const invalidEmployee = actionHarness();
  assert.equal(
    (await invalidEmployee.actions.saveEmployeeJobHistory("bad key", null, null, form())).status,
    "error",
  );
  assert.equal(invalidEmployee.calls.some((call) => call.name), false);

  const invalidOriginalKey = actionHarness();
  assert.equal(
    (await invalidOriginalKey.actions.saveEmployeeJobHistory("E-001", "J001", "2024-02-30", form())).status,
    "error",
  );
  assert.equal(invalidOriginalKey.calls.some((call) => call.name), false);

  const invalidForm = actionHarness();
  assert.equal(
    (await invalidForm.actions.saveEmployeeJobHistory("E-001", null, null, form({ salary: "1.234" }))).status,
    "error",
  );
  assert.equal(invalidForm.calls.some((call) => call.name), false);
});

test("Database failures are reported without a success result or cache refresh", async () => {
  const { actions, calls } = actionHarness({
    rpcError: { code: "P0001", message: "Invalid effective date: it must be on or after the employee hire date." },
  });
  const result = await actions.saveEmployeeJobHistory("E-001", null, null, form());
  assert.equal(result.status, "error");
  assert.match(result.message, /on or after/i);
  assert.equal(calls.some((call) => call.revalidate), false);
});
