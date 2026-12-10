const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {
  assertDevelopmentDatabase,
  createClient,
  quoteIdentifier,
  repoRoot,
} = require("./lib");

const migrationPath = path.join(
  repoRoot,
  "db",
  "migrations",
  "20261209100000_s3_dba_05_hr_demo_code_widths.sql",
);
const seedPath = path.join(
  repoRoot,
  "db",
  "seeds",
  "001_s3_dba_05_hr_demo_data.sql",
);
const verificationPath = path.join(
  repoRoot,
  "db",
  "verification",
  "verify_s3_dba_05.sql",
);
const protectedTables = [
  "app_user",
  "profiles",
  "role",
  "user_rights",
  "rights",
  "module",
];
const hrTables = ["department", "job", "employee", "jobhistory"];

async function snapshotTables(client, tables) {
  const snapshots = {};
  for (const table of tables) {
    const relation = await client.query("SELECT to_regclass($1) IS NOT NULL AS exists", [
      `public.${table}`,
    ]);
    if (!relation.rows[0].exists) {
      snapshots[table] = null;
      continue;
    }

    const result = await client.query(`
      SELECT COUNT(*)::INTEGER AS row_count,
             MD5(COALESCE(STRING_AGG(row_text, E'\\n' ORDER BY row_text), '')) AS fingerprint
      FROM (
          SELECT TO_JSONB(source_row)::TEXT AS row_text
          FROM public.${quoteIdentifier(table)} AS source_row
      ) AS table_rows
    `);
    snapshots[table] = result.rows[0];
  }
  return snapshots;
}

async function snapshotPublicViews(client) {
  const result = await client.query(`
    SELECT relation.relname AS view_name,
           pg_get_viewdef(relation.oid, TRUE) AS view_definition,
           pg_get_userbyid(relation.relowner) AS owner,
           COALESCE(relation.reloptions, ARRAY[]::TEXT[]) AS options,
           obj_description(relation.oid, 'pg_class') AS comment,
           (
               SELECT COALESCE(
                   jsonb_agg(
                       jsonb_build_object(
                           'column_name', attribute.attname,
                           'comment', description.description
                       )
                       ORDER BY attribute.attnum
                   ),
                   '[]'::JSONB
               )
               FROM pg_attribute AS attribute
               JOIN pg_description AS description
                 ON description.objoid = relation.oid
                AND description.classoid = 'pg_class'::REGCLASS
                AND description.objsubid = attribute.attnum
               WHERE attribute.attrelid = relation.oid
                 AND attribute.attnum > 0
                 AND NOT attribute.attisdropped
           ) AS column_comments,
           (
               SELECT COALESCE(
                   jsonb_agg(
                       jsonb_build_object(
                           'grantee',
                               CASE
                                   WHEN acl_entry.grantee = 0 THEN 'PUBLIC'
                                   ELSE grantee.rolname
                               END,
                           'grantor', grantor.rolname,
                           'privilege', acl_entry.privilege_type,
                           'grantable', acl_entry.is_grantable
                       )
                       ORDER BY
                           CASE
                               WHEN acl_entry.grantee = 0 THEN 'PUBLIC'
                               ELSE grantee.rolname
                           END,
                           acl_entry.privilege_type
                   ),
                   '[]'::JSONB
               )
               FROM aclexplode(
                   COALESCE(relation.relacl, acldefault('r', relation.relowner))
               ) AS acl_entry
               LEFT JOIN pg_roles AS grantee
                 ON grantee.oid = acl_entry.grantee
               JOIN pg_roles AS grantor
                 ON grantor.oid = acl_entry.grantor
           ) AS grants
    FROM pg_class AS relation
    JOIN pg_namespace AS schema
      ON schema.oid = relation.relnamespace
    WHERE schema.nspname = 'public'
      AND relation.relkind = 'v'
    ORDER BY relation.relname
  `);
  return result.rows;
}

async function verifyFixture(client, verificationSql) {
  const result = await client.query(verificationSql);
  const failedChecks = result.rows
    .filter((check) => check.passed !== true)
    .map((check) => check.check_name);
  if (failedChecks.length > 0) {
    throw new Error(`HR demo data verification failed: ${failedChecks.join(", ")}.`);
  }
  if (result.rows.length < 20) {
    throw new Error("HR demo data verification returned fewer checks than expected.");
  }
}

async function main() {
  assertDevelopmentDatabase();

  const migrationSql = fs.readFileSync(migrationPath, "utf8");
  const seedSql = fs.readFileSync(seedPath, "utf8");
  const verificationSql = fs.readFileSync(verificationPath, "utf8");
  const client = createClient();
  let transactionOpen = false;

  try {
    await client.connect();
    await client.query("BEGIN");
    transactionOpen = true;

    const protectedBefore = await snapshotTables(client, protectedTables);
    const viewsBefore = await snapshotPublicViews(client);

    await client.query(migrationSql);
    const viewsAfter = await snapshotPublicViews(client);
    assert.deepEqual(
      viewsAfter,
      viewsBefore,
      "The code-width migration changed public view definitions, options, ownership, comments, or grants.",
    );

    await client.query(seedSql);
    await verifyFixture(client, verificationSql);
    const firstSeedResult = await snapshotTables(client, hrTables);

    await client.query(seedSql);
    await verifyFixture(client, verificationSql);
    const secondSeedResult = await snapshotTables(client, hrTables);
    assert.deepEqual(
      secondSeedResult,
      firstSeedResult,
      "Rerunning the HR demo seed changed the seeded HR tables.",
    );

    const protectedAfter = await snapshotTables(client, protectedTables);
    assert.deepEqual(
      protectedAfter,
      protectedBefore,
      "The HR demo seed changed application accounts, roles, or rights.",
    );

    await client.query("ROLLBACK");
    transactionOpen = false;
    console.log("PASS: HR demo fixtures and constraints verified.");
    console.log("PASS: public view definitions, ownership, options, comments, and grants preserved.");
    console.log("PASS: second seed run made no further HR table changes.");
    console.log("PASS: account, role, and rights tables were unchanged.");
    console.log("PASS: test migration and fixture rows rolled back.");
  } catch (error) {
    if (transactionOpen) {
      await client.query("ROLLBACK");
    }
    throw error;
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error(`S3-DBA-05 verification failed: ${error.message}`);
  process.exitCode = 1;
});
