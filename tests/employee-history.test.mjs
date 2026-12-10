import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import vm from "node:vm";
import ts from "typescript";

function loadModule(path, deps) {
  const source = fs.readFileSync(new URL(path, import.meta.url), "utf8");
  const js = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS },
  }).outputText;
  const exports = {};
  vm.runInNewContext(js, {
    exports,
    require: (name) => {
      if (!(name in deps)) throw new Error(`Unexpected dependency: ${name}`);
      return deps[name];
    },
    console,
  });
  return exports;
}

function form(effectiveDate = "2026-12-01", salary = "42000.50") {
  const data = new FormData();
  data.set("effectiveDate", effectiveDate);
  data.set("jobCode", "MGR");
  data.set("departmentCode", "HR");
  data.set("salary", salary);
  return data;
}

function actionDependencies(overrides = {}) {
  return {
    "next/cache": { revalidatePath: (path) => overrides.revalidated?.push(path) },
    "@/lib/auth/access": {
      requireApprovedUser: async () => ({ user: { id: "actor-id" } }),
    },
    "@/lib/auth/permissions": { hasRight: async () => true },
    "@/lib/supabase/admin": {
      createSupabaseAdminClient: () => ({
        rpc: async (name, args) => {
          overrides.calls?.push({ name, args });
          return { error: overrides.rpcError ?? null };
        },
      }),
    },
    "@/lib/audit/stamps": {
      formatAuditStamp: (stamp) => stamp,
      loadStampActorNames: async () => new Map(),
    },
    "@/lib/human-resources/display-codes": {
      loadHrDisplayCodes: async () => new Map(),
    },
    "@/lib/human-resources/employee-history-form": {
      validateEmployeeHistoryForm: loadModule(
        "../lib/human-resources/employee-history-form.ts",
        {},
      ).validateEmployeeHistoryForm,
    },
    ...overrides.dependencies,
  };
}

test("Employee Job History form validates dates, references, and salary", () => {
  const { validateEmployeeHistoryForm } = loadModule(
    "../lib/human-resources/employee-history-form.ts",
    {},
  );
  assert.deepEqual(
    JSON.parse(JSON.stringify(validateEmployeeHistoryForm(form()).values)),
    {
      effectiveDate: "2026-12-01",
      jobCode: "MGR",
      departmentCode: "HR",
      salary: 42000.5,
    },
  );
  assert.match(validateEmployeeHistoryForm(form("2026-02-30")).error, /effective date/i);
  assert.match(validateEmployeeHistoryForm(form("2026-12-01", "-1")).error, /salary/i);
});

test("existing HR keys resolve to stable display codes without changing source keys", async () => {
  const { loadHrDisplayCodes } = loadModule("../lib/human-resources/display-codes.ts", {});
  const query = {
    select: (columns) => {
      assert.equal(columns, "source_code,display_code");
      return query;
    },
    eq: (column, value) => {
      assert.equal(column, "entity");
      assert.equal(value, "job");
      return query;
    },
    in: (column, values) => {
      assert.equal(column, "source_code");
      assert.equal(JSON.stringify(values), JSON.stringify(["ACT", "MGR"]));
      return query;
    },
    overrideTypes: () => Promise.resolve({
      data: [
        { source_code: "ACT", display_code: "J-001" },
        { source_code: "MGR", display_code: "J-002" },
      ],
      error: null,
    }),
  };
  const client = { from: (table) => {
    assert.equal(table, "hr_display_codes");
    return query;
  } };

  const codes = await loadHrDisplayCodes(client, "job", ["ACT", "MGR", "ACT"]);

  assert.equal(codes.get("ACT"), "J-001");
  assert.equal(codes.get("MGR"), "J-002");
});

test("viewing Job History requires its read right before database access", async () => {
  let databaseCreated = false;
  const dependencies = actionDependencies({
    dependencies: {
      "@/lib/auth/permissions": { hasRight: async () => false },
      "@/lib/supabase/admin": {
        createSupabaseAdminClient: () => {
          databaseCreated = true;
          throw new Error("Database should not be created");
        },
      },
    },
  });
  const actions = loadModule("../lib/actions/employee-history.ts", dependencies);

  const result = await actions.getEmployeeHistory("E-001");

  assert.equal(result.status, "error");
  assert.match(result.message, /permission/i);
  assert.equal(databaseCreated, false);
});

test("adding Job History sends validated fields and the server actor to the RPC", async () => {
  const calls = [];
  const revalidated = [];
  const actions = loadModule(
    "../lib/actions/employee-history.ts",
    actionDependencies({ calls, revalidated }),
  );

  const result = await actions.saveEmployeeHistory("E-001", null, form());

  assert.equal(result.status, "success");
  assert.deepEqual(JSON.parse(JSON.stringify(calls)), [{
    name: "save_employee_job_history",
    args: {
      p_actor_id: "actor-id",
      p_emp_no: "E-001",
      p_original_eff_date: null,
      p_eff_date: "2026-12-01",
      p_job_code: "MGR",
      p_dept_code: "HR",
      p_salary: 42000.5,
      p_is_edit: false,
    },
  }]);
  assert.deepEqual(revalidated, ["/human-resources/employees"]);
});

test("deleting Job History uses the soft-delete RPC", async () => {
  const calls = [];
  const actions = loadModule(
    "../lib/actions/employee-history.ts",
    actionDependencies({ calls }),
  );

  const result = await actions.deleteEmployeeHistory("E-001", "2026-11-15");

  assert.equal(result.status, "success");
  assert.deepEqual(JSON.parse(JSON.stringify(calls)), [{
    name: "soft_delete_employee_job_history",
    args: {
      p_actor_id: "actor-id",
      p_emp_no: "E-001",
      p_eff_date: "2026-11-15",
    },
  }]);
});

test("invalid Job History values do not reach the database", async () => {
  const calls = [];
  const actions = loadModule(
    "../lib/actions/employee-history.ts",
    actionDependencies({ calls }),
  );

  const result = await actions.saveEmployeeHistory("E-001", "2026-02-30", form());

  assert.equal(result.status, "error");
  assert.match(result.message, /original effective date/i);
  assert.equal(calls.length, 0);
});
