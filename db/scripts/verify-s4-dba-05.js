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
  "20261210150000_s4_dba_05_sales_delete_rules.sql",
);
const verificationPath = path.join(
  repoRoot,
  "db",
  "verification",
  "verify_s4_dba_05.sql",
);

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
    await client.query("ROLLBACK");
    transactionOpen = false;
    console.log("S4-DBA-05 verified on the allowlisted Development database; all changes rolled back.");
  } finally {
    if (connected) {
      if (transactionOpen) {
        await client.query("ROLLBACK");
      }
      await client.end();
    }
  }
}

main().catch((error) => {
  console.error(`S4-DBA-05 verification failed: ${error.message}`);
  process.exitCode = 1;
});
