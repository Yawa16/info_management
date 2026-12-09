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
  "20261210130000_s4_dba_03_report_views.sql",
);
const verificationPath = path.join(
  repoRoot,
  "db",
  "verification",
  "verify_s4_dba_03.sql",
);
const reportQueriesPath = path.join(
  repoRoot,
  "db",
  "reports",
  "s4_dba_03_report_queries.sql",
);

function prepareReportQueries(reportSql, parameters) {
  const statements = reportSql
    .replace(/^\s*--.*$/gm, "")
    .split(";")
    .map((statement) => statement.trim())
    .filter(Boolean);

  if (statements.length !== 7) {
    throw new Error(`Expected 7 SELECT report queries, found ${statements.length}.`);
  }

  return statements.map((statement) => {
    if (!/^(SELECT|WITH)\b/i.test(statement)
        || /\b(INSERT|UPDATE|DELETE|MERGE|CALL|DO|CREATE|DROP|ALTER|COPY|TRUNCATE)\b/i.test(statement)) {
      throw new Error("Report query resource must contain only read-only SELECT statements.");
    }

    const parameterNames = [];
    const sql = statement.replace(/:'([a-z_]+)'/g, (_match, name) => {
      if (!Object.hasOwn(parameters, name)) {
        throw new Error(`Report query uses an unsupported parameter: ${name}.`);
      }

      let index = parameterNames.indexOf(name);
      if (index < 0) {
        parameterNames.push(name);
        index = parameterNames.length - 1;
      }
      return `$${index + 1}`;
    });

    return {
      sql,
      values: parameterNames.map((name) => parameters[name]),
    };
  });
}

async function main() {
  assertDevelopmentDatabase();

  const migrationSql = fs.readFileSync(migrationPath, "utf8");
  const verificationSql = fs.readFileSync(verificationPath, "utf8");
  const reportSql = fs.readFileSync(reportQueriesPath, "utf8");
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
    const reportParameters = await client.query(`
      SELECT
        (SELECT MIN(sales_date) FROM public.v_saleline) AS start_date,
        (SELECT MAX(sales_date) FROM public.v_saleline) AS end_date,
        (SELECT emp_no FROM public.v_report_all_employees ORDER BY emp_no LIMIT 1) AS emp_no
    `);
    const parameters = {
      emp_no: reportParameters.rows[0].emp_no,
      start_date: reportParameters.rows[0].start_date,
      end_date: reportParameters.rows[0].end_date,
      top_n: 3,
    };
    const preparedQueries = prepareReportQueries(reportSql, parameters);
    for (const query of preparedQueries) {
      await client.query(query.sql, query.values);
    }
    await client.query("ROLLBACK");
    transactionOpen = false;
    console.log(
      `S4-DBA-03 verified on the allowlisted Development database; ${preparedQueries.length} report queries ran and all changes rolled back.`,
    );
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
  console.error(`S4-DBA-03 verification failed: ${error.message}`);
  process.exitCode = 1;
});
