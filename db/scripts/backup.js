const fs = require("node:fs");
const path = require("node:path");
const {
  backupDirectory,
  manifestVersion,
  runPostgresTool,
  safeErrorMessage,
  tableSnapshot,
  targetConnection,
  withTargetClient,
} = require("./backup-restore-lib");

async function main() {
  const { target, password, hostFingerprint } = targetConnection();
  const tables = await withTargetClient(target, password, tableSnapshot);
  const unprotectedTables = Object.entries(tables)
    .filter(([, table]) => !table.rlsEnabled)
    .map(([tableName]) => tableName);
  if (unprotectedTables.length > 0) {
    throw new Error(
      `Backup refused: Row Level Security is disabled on public tables: ${unprotectedTables.join(", ")}.`,
    );
  }

  fs.mkdirSync(backupDirectory, { recursive: true });
  const timestamp = new Date().toISOString().replace(/[-:]/g, "").replace(".", "");
  const safeDatabaseName = target.database.replace(/[^a-zA-Z0-9._-]/g, "_");
  const filename = `${safeDatabaseName}_${timestamp}.dump`;
  const backupPath = path.join(backupDirectory, filename);
  const manifestPath = `${backupPath}.json`;
  const manifest = {
    version: manifestVersion,
    createdAt: new Date().toISOString(),
    source: {
      databaseName: target.database,
      hostFingerprint,
    },
    tables,
  };

  try {
    await runPostgresTool(
      "pg_dump",
      [
        "--format=custom",
        "--schema=public",
        "--extension=pg_trgm",
        "--no-owner",
        "--no-acl",
        "--no-password",
        "--file",
        backupPath,
      ],
      target,
      password,
    );
    fs.writeFileSync(manifestPath, `${JSON.stringify(manifest, null, 2)}\n`, {
      encoding: "utf8",
      flag: "wx",
    });
  } catch (error) {
    fs.rmSync(backupPath, { force: true });
    fs.rmSync(manifestPath, { force: true });
    throw error;
  }

  console.log(`Development backup written: ${path.relative(process.cwd(), backupPath)}`);
}

main().catch((error) => {
  console.error(`Database backup failed: ${safeErrorMessage(error)}`);
  process.exitCode = 1;
});
