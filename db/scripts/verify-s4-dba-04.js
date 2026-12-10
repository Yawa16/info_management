const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {
  assertDevelopmentDatabase,
  createClient,
  repoRoot,
} = require("./lib");

const migrationPath = path.join(
  repoRoot,
  "db",
  "migrations",
  "20261210140000_s4_dba_04_audit_log_query.sql",
);
const verificationPath = path.join(
  repoRoot,
  "db",
  "verification",
  "verify_s4_dba_04.sql",
);
const querySql = `
  SELECT *
  FROM public.get_audit_log_filtered(
    $1::DATE, $2::DATE, $3::TEXT, $4::TEXT, $5::TEXT, $6::INTEGER, $7::INTEGER
  )
`;
const directQuerySql = `
  SELECT audit.id
  FROM public.audit_log AS audit
  WHERE ($1::DATE IS NULL
         OR audit.occurred_at >= ($1::TIMESTAMP AT TIME ZONE 'Asia/Manila'))
    AND ($2::DATE IS NULL
         OR audit.occurred_at < (($2::DATE + 1)::TIMESTAMP AT TIME ZONE 'Asia/Manila'))
    AND (NULLIF(BTRIM($3::TEXT), '') IS NULL
         OR LOWER(audit.app_user) = LOWER(BTRIM($3::TEXT)))
    AND (NULLIF(BTRIM($4::TEXT), '') IS NULL
         OR LOWER(audit.table_name) = LOWER(BTRIM($4::TEXT)))
    AND (NULLIF(UPPER(BTRIM($5::TEXT)), '') IS NULL
         OR audit.action = UPPER(BTRIM($5::TEXT)))
  ORDER BY audit.occurred_at DESC, audit.id DESC
  LIMIT $6::INTEGER
  OFFSET $7::INTEGER
`;
const resultFields = [
  "id",
  "table_name",
  "record_key",
  "action",
  "app_user",
  "occurred_at",
  "old_values",
  "new_values",
];
const forbiddenAuditFields = [
  "password_hash",
  "token_hash",
  "password",
  "token",
  "raw_token",
];

function queryValues(filters = {}) {
  return [
    filters.startDate ?? null,
    filters.endDate ?? null,
    filters.actor ?? null,
    filters.entity ?? null,
    filters.action ?? null,
    filters.pageSize ?? 100,
    filters.pageOffset ?? 0,
  ];
}

async function setAuthenticatedUser(client, userId) {
  await client.query(
    `SELECT set_config('request.jwt.claim.sub', $1, TRUE),
            set_config(
              'request.jwt.claims',
              jsonb_build_object('sub', $1, 'role', 'authenticated')::TEXT,
              TRUE
            )`,
    [userId],
  );
}

async function assertQueryMatchesTable(client, filters, label) {
  const values = queryValues(filters);
  const actual = await client.query(querySql, values);
  const expected = await client.query(directQuerySql, values);
  assert.deepEqual(
    actual.rows.map((row) => row.id),
    expected.rows.map((row) => row.id),
    `${label} filter differs from the direct RLS-protected audit query.`,
  );
  return actual;
}

async function expectQueryError(client, filters, expectedCode, label) {
  await client.query("SAVEPOINT audit_query_expected_error");
  let queryError;
  try {
    await client.query(querySql, queryValues(filters));
  } catch (error) {
    queryError = error;
  }

  await client.query("ROLLBACK TO SAVEPOINT audit_query_expected_error");
  await client.query("RELEASE SAVEPOINT audit_query_expected_error");
  assert.equal(queryError?.code, expectedCode, `${label} did not fail as expected.`);
}

async function main() {
  assertDevelopmentDatabase();

  const migrationSql = fs.readFileSync(migrationPath, "utf8");
  const verificationSql = fs.readFileSync(verificationPath, "utf8");
  const client = createClient();
  let connected = false;
  let transactionOpen = false;

  try {
    await client.connect();
    connected = true;
    await client.query("BEGIN");
    transactionOpen = true;
    await client.query(migrationSql);
    await client.query(verificationSql);

    const profileResult = await client.query(`
      SELECT
        (
          SELECT id::TEXT
          FROM public.profiles
          WHERE role = 'superadmin'
            AND approval_status IN ('active', 'approved')
            AND is_blocked IS FALSE
          ORDER BY id
          LIMIT 1
        ) AS superadmin_id,
        (
          SELECT id::TEXT
          FROM public.profiles
          WHERE role <> 'superadmin'
            AND approval_status IN ('active', 'approved')
            AND is_blocked IS FALSE
          ORDER BY id
          LIMIT 1
        ) AS other_user_id
    `);
    const { superadmin_id: superadminId, other_user_id: otherUserId } = profileResult.rows[0];
    if (!superadminId || !otherUserId) {
      throw new Error("Development verification requires an active Superadmin and another active user.");
    }

    await client.query("SET LOCAL ROLE authenticated");
    await setAuthenticatedUser(client, superadminId);

    const unfiltered = await assertQueryMatchesTable(client, {}, "Unfiltered");
    if (unfiltered.rows.length === 0) {
      throw new Error("No audit events are available to verify the filters.");
    }
    assert.deepEqual(
      unfiltered.fields.map((field) => field.name),
      resultFields,
      "The query returned fields outside the audit viewer contract.",
    );
    const firstEvent = unfiltered.rows[0];
    const localDateResult = await client.query(
      `SELECT (occurred_at AT TIME ZONE 'Asia/Manila')::DATE::TEXT AS local_date
       FROM public.audit_log
       WHERE id = $1`,
      [firstEvent.id],
    );
    const eventDate = localDateResult.rows[0].local_date;
    const filterCases = [
      {
        label: "Start date",
        filters: { startDate: eventDate },
      },
      {
        label: "End date",
        filters: { endDate: eventDate },
      },
      {
        label: "Inclusive date range",
        filters: { startDate: eventDate, endDate: eventDate },
      },
      { label: "Actor", filters: { actor: firstEvent.app_user } },
      { label: "Entity", filters: { entity: firstEvent.table_name } },
      { label: "Action", filters: { action: firstEvent.action.toLowerCase() } },
      {
        label: "Combined",
        filters: {
          startDate: eventDate,
          endDate: eventDate,
          actor: firstEvent.app_user,
          entity: firstEvent.table_name,
          action: firstEvent.action,
        },
      },
    ];

    for (const filterCase of filterCases) {
      const result = await assertQueryMatchesTable(client, filterCase.filters, filterCase.label);
      assert.ok(
        result.rows.some((row) => row.id === firstEvent.id),
        `${filterCase.label} filter excluded its matching audit event.`,
      );
    }

    const firstPage = await assertQueryMatchesTable(
      client,
      { pageSize: 2, pageOffset: 0 },
      "First page",
    );
    const secondPage = await assertQueryMatchesTable(
      client,
      { pageSize: 2, pageOffset: 2 },
      "Second page",
    );
    assert.equal(firstPage.rows.length, 2, "The Development audit log needs at least two rows.");
    assert.equal(secondPage.rows.length, 2, "Pagination did not return the next full page.");
    assert.deepEqual(
      firstPage.rows.map((row) => row.id),
      unfiltered.rows.slice(0, 2).map((row) => row.id),
      "The first page did not preserve the stable audit order.",
    );
    assert.deepEqual(
      secondPage.rows.map((row) => row.id),
      unfiltered.rows.slice(2, 4).map((row) => row.id),
      "The second page did not preserve the stable audit order.",
    );
    assert.notEqual(firstPage.rows[1].id, secondPage.rows[0].id);

    for (const row of unfiltered.rows) {
      for (const column of ["old_values", "new_values"]) {
        const values = row[column];
        if (values && forbiddenAuditFields.some((field) => Object.hasOwn(values, field))) {
          throw new Error(`Sensitive credential data was returned in ${column}.`);
        }
      }
    }

    await setAuthenticatedUser(client, otherUserId);
    await expectQueryError(
      client,
      {},
      "42501",
      "Non-Superadmin caller",
    );

    await setAuthenticatedUser(client, superadminId);
    await expectQueryError(
      client,
      { startDate: "2026-12-10", endDate: "2026-12-09" },
      "22023",
      "Reversed date range",
    );
    await expectQueryError(
      client,
      { pageSize: 101 },
      "22023",
      "Oversized page",
    );
    await expectQueryError(
      client,
      { action: "DROP TABLE" },
      "22023",
      "Unsupported action",
    );

    await client.query("ROLLBACK");
    transactionOpen = false;
    console.log("S4-DBA-04 filters, RLS, ordering, pagination, and output fields verified; all changes rolled back.");
  } catch (error) {
    if (transactionOpen) {
      await client.query("ROLLBACK");
      transactionOpen = false;
    }
    throw error;
  } finally {
    if (connected) {
      await client.end();
    }
  }
}

main().catch((error) => {
  console.error(`S4-DBA-04 verification failed: ${error.message}`);
  process.exitCode = 1;
});
