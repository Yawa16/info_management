const fs = require("node:fs");
const path = require("node:path");
const {
  assertDevelopmentDatabase,
  createClient,
  repoRoot,
} = require("./lib");

const verificationPath = path.join(
  repoRoot,
  "db",
  "verification",
  "verify_s4_dba_06.sql",
);

async function main() {
  assertDevelopmentDatabase();

  const verificationSql = fs.readFileSync(verificationPath, "utf8");
  const client = createClient();
  let connected = false;
  let transactionOpen = false;

  try {
    await client.connect();
    connected = true;
    await client.query("BEGIN TRANSACTION READ ONLY");
    transactionOpen = true;
    await client.query(verificationSql);
    await client.query("ROLLBACK");
    transactionOpen = false;
    console.log("S4-DBA-06 final schema contract passed; the read-only transaction was rolled back.");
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
  console.error(`S4-DBA-06 verification failed: ${error.message}`);
  process.exitCode = 1;
});
