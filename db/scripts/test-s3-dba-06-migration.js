const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {
  assertDevelopmentDatabase,
  createClient,
  repoRoot,
} = require("./lib");
const { safeErrorMessage } = require("./backup-restore-lib");

const migrationPath = path.join(
  repoRoot,
  "db",
  "migrations",
  "20261210100000_s3_dba_06_hr_indexes.sql",
);

async function hasLeadingIndex(client, relation, columns, method, options = {}) {
  const result = await client.query(
    `
      SELECT EXISTS (
        SELECT 1
        FROM pg_index AS index_row
        JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
        JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
        WHERE index_row.indrelid = to_regclass($1)
          AND index_row.indisvalid
          AND access_method.amname = $2
          AND ($4::boolean OR index_row.indpred IS NULL)
          AND ($5::boolean = false OR index_row.indisunique)
          AND index_row.indnkeyatts >= cardinality($3::text[])
          AND ($7::boolean = false OR index_row.indnkeyatts = cardinality($3::text[]))
          AND NOT EXISTS (
            SELECT 1
            FROM unnest($3::text[]) WITH ORDINALITY AS expected(column_name, key_position)
            LEFT JOIN LATERAL unnest(index_row.indkey) WITH ORDINALITY AS actual(attnum, key_position)
              ON actual.key_position = expected.key_position
            LEFT JOIN pg_attribute AS attribute
              ON attribute.attrelid = index_row.indrelid
             AND attribute.attnum = actual.attnum
            WHERE attribute.attname IS DISTINCT FROM expected.column_name
          )
          AND (
            $6::boolean = false OR EXISTS (
              SELECT 1
              FROM unnest(index_row.indclass) WITH ORDINALITY AS operator(operator_oid, key_position)
              JOIN pg_opclass AS operator_class ON operator_class.oid = operator.operator_oid
              WHERE operator.key_position = 1
                AND operator_class.opcname = 'gin_trgm_ops'
            )
          )
      ) AS found
    `,
    [
      `public.${relation}`,
      method,
      columns,
      options.allowPartial || false,
      options.unique || false,
      options.trigram || false,
      options.exact || false,
    ],
  );
  return result.rows[0].found;
}

async function columnExists(client, table, column) {
  const result = await client.query(
    `SELECT data_type FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = $1 AND column_name = $2`,
    [table, column],
  );
  return result.rows[0]?.data_type || null;
}

async function assertMigrationIndexes(client) {
  const legacyEmployee = (await columnExists(client, "employee", "empno")) !== null;
  const legacyJob = (await columnExists(client, "job", "jobcode")) !== null;
  const legacyDepartment = (await columnExists(client, "department", "deptcode")) !== null;
  const legacyHistory = (await columnExists(client, "jobhistory", "empno")) !== null;

  const employeeCode = legacyEmployee ? "empno" : "emp_no";
  const employeeFirstName = legacyEmployee ? "firstname" : "first_name";
  const employeeLastName = legacyEmployee ? "lastname" : "last_name";
  const historyEmployee = legacyHistory ? "empno" : "emp_no";
  const historyJob = legacyHistory ? "jobcode" : "job_code";
  const historyDepartment = legacyHistory ? "deptcode" : "dept_code";
  const historyEffectiveDate = legacyHistory ? "effdate" : "eff_date";

  for (const column of [historyEmployee, historyJob, historyDepartment]) {
    assert.ok(
      await hasLeadingIndex(client, "jobhistory", [column], "btree"),
      `Missing foreign-key index on jobhistory.${column}`,
    );
  }
  assert.ok(
    await hasLeadingIndex(
      client,
      "jobhistory",
      [historyEmployee, historyEffectiveDate],
      "btree",
      { allowPartial: true, unique: true, exact: true },
    ),
    "Missing unique employee/effective-date current-assignment index",
  );
  assert.ok(
    await hasLeadingIndex(client, "profiles", ["empno"], "btree", {
      unique: true,
      exact: true,
    }),
    "Missing unique profiles.empno account link",
  );
  const currentAssignmentIndex = await client.query(`
    SELECT index_relation.relname AS index_name,
           pg_get_indexdef(index_relation.oid) AS definition
    FROM pg_class AS index_relation
    WHERE index_relation.oid = to_regclass('public.jobhistory_active_employee_effective_date_uidx')
  `);
  assert.match(
    currentAssignmentIndex.rows[0]?.definition || "",
    new RegExp(`${historyEffectiveDate}\\s+DESC`, "i"),
    "Current-assignment unique index must order effective date descending",
  );
  const searchPlan = await client.query(`
    EXPLAIN
    SELECT emp_no
    FROM public.employee_management
    WHERE
        emp_no ILIKE '%S3-DBA-06%'
        OR last_name ILIKE '%S3-DBA-06%'
        OR first_name ILIKE '%S3-DBA-06%'
        OR gender_search ILIKE '%S3-DBA-06%'
  `);
  const searchPlanText = searchPlan.rows.map((row) => row["QUERY PLAN"]).join("\n");
  assert.equal(
    (searchPlanText.match(/Bitmap Index Scan/g) || []).length,
    4,
    "All employee substring-search branches must use trigram indexes",
  );
  const assignmentPlan = await client.query(`
    EXPLAIN
    SELECT emp_no, job_code, dept_code, eff_date
    FROM public.employee_form_current_assignments
    WHERE emp_no IN ('S3-DBA-06-PROBE-1', 'S3-DBA-06-PROBE-2')
  `);
  assert.ok(
    assignmentPlan.rows.some((row) =>
      row["QUERY PLAN"].includes(currentAssignmentIndex.rows[0].index_name),
    ),
    "Current-assignment lookup must use the descending unique index",
  );

  const searchColumns = [employeeCode, employeeLastName, employeeFirstName];
  for (const column of searchColumns) {
    assert.ok(
      await hasLeadingIndex(client, "employee", [column], "gin", { trigram: true }),
      `Missing employee substring-search index on employee.${column}`,
    );
  }
  const genderSearchIndex = await client.query(`
    SELECT pg_get_indexdef(index_relation.oid) AS definition
    FROM pg_class AS index_relation
    WHERE index_relation.oid = to_regclass('public.employee_search_gender_trgm_idx')
  `);
  assert.match(
    genderSearchIndex.rows[0]?.definition || "",
    /gender.*text.*gin_trgm_ops/i,
    "Missing gender substring-search expression index",
  );
  assert.ok(
    await columnExists(client, "employee_management", "gender_search"),
    "Missing text-cast gender search field on employee_management",
  );

  for (const [table, legacy] of [
    ["employee", legacyEmployee],
    ["job", legacyJob],
    ["department", legacyDepartment],
  ]) {
    if (legacy) {
      const indexName =
        table === "employee"
          ? "employee_legacy_status_empno_idx"
          : `${table}_legacy_status_code_idx`;
      const result = await client.query(
        "SELECT to_regclass($1) IS NOT NULL AS found",
        [`public.${indexName}`],
      );
      assert.ok(result.rows[0].found, `Missing legacy status index ${indexName}`);
    } else {
      assert.ok(
        await hasLeadingIndex(client, table, ["status"], "btree"),
        `Missing status index on ${table}.status`,
      );
    }
  }

  const historyStatusType = await columnExists(
    client,
    "jobhistory",
    legacyHistory ? "is_deleted" : "status",
  );
  assert.ok(historyStatusType, "Missing job-history status column");
  if (!legacyHistory) {
    assert.ok(
      await hasLeadingIndex(client, "jobhistory", ["status"], "btree"),
      "Missing jobhistory.status index",
    );
  }

  const rls = await client.query(`
    SELECT relation.relname
    FROM pg_class AS relation
    JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
    WHERE namespace.nspname = 'public'
      AND relation.relkind IN ('r', 'p')
      AND NOT relation.relispartition
      AND NOT relation.relrowsecurity
  `);
  assert.equal(rls.rowCount, 0, "RLS must remain enabled on every public base table");

  const jobHistoryEmployeeIndexes = await client.query(`
    SELECT index_relation.relname
    FROM pg_index AS index_row
    JOIN pg_class AS index_relation ON index_relation.oid = index_row.indexrelid
    JOIN pg_am AS access_method ON access_method.oid = index_relation.relam
    JOIN LATERAL unnest(index_row.indkey) WITH ORDINALITY AS index_key(attnum, key_position)
      ON index_key.key_position = 1
    JOIN pg_attribute AS attribute
      ON attribute.attrelid = index_row.indrelid
     AND attribute.attnum = index_key.attnum
    WHERE index_row.indrelid = 'public.jobhistory'::regclass
      AND index_row.indisvalid
      AND index_row.indpred IS NULL
      AND access_method.amname = 'btree'
      AND attribute.attname = $1
  `, [historyEmployee]);
  assert.ok(jobHistoryEmployeeIndexes.rowCount > 0, "Primary-key prefix must cover employee lookups");
  assert.equal(
    jobHistoryEmployeeIndexes.rows.some((row) => row.relname === "jobhistory_employee_fk_idx"),
    false,
    "Do not add a redundant employee foreign-key index",
  );
}

async function main() {
  assertDevelopmentDatabase();
  const client = createClient();
  let transactionOpen = false;
  try {
    await client.connect();
    const before = await client.query(`
      SELECT tablename, indexname, indexdef
      FROM pg_indexes
      WHERE schemaname = 'public'
        AND tablename IN ('employee', 'job', 'department', 'jobhistory', 'profiles')
      ORDER BY tablename, indexname
    `);
    const rlsBefore = await client.query(`
      SELECT relation.relname, relation.relrowsecurity
      FROM pg_class AS relation
      JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
      WHERE namespace.nspname = 'public'
        AND relation.relkind IN ('r', 'p')
        AND NOT relation.relispartition
      ORDER BY relation.relname
    `);

    await client.query("BEGIN");
    transactionOpen = true;
    await client.query(fs.readFileSync(migrationPath, "utf8"));
    await client.query("SET LOCAL enable_seqscan = off");
    await assertMigrationIndexes(client);
    await client.query("ROLLBACK");
    transactionOpen = false;

    const after = await client.query(`
      SELECT tablename, indexname, indexdef
      FROM pg_indexes
      WHERE schemaname = 'public'
        AND tablename IN ('employee', 'job', 'department', 'jobhistory', 'profiles')
      ORDER BY tablename, indexname
    `);
    const rlsAfter = await client.query(`
      SELECT relation.relname, relation.relrowsecurity
      FROM pg_class AS relation
      JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
      WHERE namespace.nspname = 'public'
        AND relation.relkind IN ('r', 'p')
        AND NOT relation.relispartition
      ORDER BY relation.relname
    `);
    assert.deepEqual(after.rows, before.rows, "Rollback must leave Development indexes unchanged");
    assert.deepEqual(rlsAfter.rows, rlsBefore.rows, "Rollback must leave Development RLS flags unchanged");
    console.log("S3-DBA-06 indexes verified transactionally; Development schema unchanged after rollback.");
  } finally {
    if (transactionOpen) await client.query("ROLLBACK").catch(() => {});
    await client.end();
  }
}

main().catch((error) => {
  console.error(`S3-DBA-06 migration test failed: ${safeErrorMessage(error)}`);
  process.exitCode = 1;
});
