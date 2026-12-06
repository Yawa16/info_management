const fs = require("node:fs");
const path = require("node:path");
const {
  createClient,
  databaseUrl,
  hostIsAllowedForReset,
  repoRoot,
} = require("./lib");

function assertDevelopmentTarget() {
  if (process.env.NODE_ENV === "production"
      || process.env.ALLOW_DEMO_SEED !== "true") {
    throw new Error(
      "Refusing demo seed: set ALLOW_DEMO_SEED=true only for a development database.",
    );
  }

  const target = databaseUrl();
  const expectedName = process.env.DEV_DATABASE_NAME;
  if (!expectedName || target.database !== expectedName) {
    throw new Error(
      "Refusing demo seed: database name must exactly match DEV_DATABASE_NAME.",
    );
  }
  if (!hostIsAllowedForReset(target.host)) {
    throw new Error(
      "Refusing demo seed: host must be localhost or an exact DEV_ALLOWED_HOSTS entry.",
    );
  }
}

async function main() {
  assertDevelopmentTarget();

  const filePath = path.join(
    repoRoot,
    "db",
    "seeds",
    "003_seed_customer_product_demo.sql",
  );
  const sql = fs.readFileSync(filePath, "utf8");
  const client = createClient();
  await client.connect();
  try {
    await client.query("BEGIN");
    await client.query("SELECT set_config('app.allow_demo_seed', 'true', TRUE)");
    await client.query(sql);
    await client.query("COMMIT");
    console.log("S2-DBA-05 demo seed complete.");
  } catch (error) {
    await client.query("ROLLBACK");
    throw error;
  } finally {
    await client.end();
  }
}

main().catch((error) => {
  console.error(`Demo seed failed: ${error.message}`);
  process.exitCode = 1;
});
