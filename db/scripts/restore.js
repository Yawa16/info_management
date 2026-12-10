const fs = require("node:fs");
const path = require("node:path");
const {
  assertAuthSupport,
  assertScratchRestoreTarget,
  backupDirectory,
  cleanOptionsForTarget,
  hasPublicSchemaObjects,
  runPostgresTool,
  safeErrorMessage,
  tableSnapshot,
  targetConnection,
  validateManifest,
  withTargetClient,
} = require("./backup-restore-lib");

function resolveBackupPath(argument) {
  if (!argument) {
    throw new Error("Usage: npm run db:restore -- db/backups/<timestamped-file>.dump");
  }

  const backupPath = path.resolve(backupDirectory, "..", "..", argument);
  const relativePath = path.relative(backupDirectory, backupPath);
  if (
    !relativePath ||
    relativePath.startsWith("..") ||
    path.isAbsolute(relativePath) ||
    path.extname(backupPath) !== ".dump"
  ) {
    throw new Error("Restore refused: choose a .dump file inside db/backups.");
  }
  if (!fs.existsSync(backupPath) || !fs.statSync(backupPath).isFile()) {
    throw new Error("Restore refused: backup file does not exist.");
  }

  return backupPath;
}

function loadManifest(backupPath) {
  const manifestPath = `${backupPath}.json`;
  if (!fs.existsSync(manifestPath)) {
    throw new Error("Restore refused: the backup row-count manifest is missing.");
  }

  let manifest;
  try {
    manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
  } catch {
    throw new Error("Restore refused: the backup row-count manifest is not valid JSON.");
  }
  validateManifest(manifest);
  return manifest;
}

function assertDifferentDatabase(target, hostFingerprint, manifest) {
  if (
    target.database === manifest.source.databaseName &&
    hostFingerprint === manifest.source.hostFingerprint
  ) {
    throw new Error("Restore refused: the scratch target is the same database as the backup source.");
  }
}

function assertSnapshotMatches(expectedTables, actualTables) {
  const expectedNames = Object.keys(expectedTables).sort();
  const actualNames = Object.keys(actualTables).sort();
  if (JSON.stringify(expectedNames) !== JSON.stringify(actualNames)) {
    throw new Error("Restore verification failed: public table names differ from the backup.");
  }

  for (const tableName of expectedNames) {
    if (expectedTables[tableName].rowCount !== actualTables[tableName].rowCount) {
      throw new Error(
        `Restore verification failed: row count differs for public.${tableName}.`,
      );
    }
    if (expectedTables[tableName].rlsEnabled && !actualTables[tableName].rlsEnabled) {
      throw new Error(
        `Restore verification failed: Row Level Security is disabled on public.${tableName}.`,
      );
    }
  }
}

async function main() {
  const { target, password, hostFingerprint } = targetConnection();
  assertScratchRestoreTarget(target);

  const backupPath = resolveBackupPath(process.argv[2]);
  const manifest = loadManifest(backupPath);
  assertDifferentDatabase(target, hostFingerprint, manifest);
  await withTargetClient(target, password, assertAuthSupport);
  const targetHasObjects = await withTargetClient(
    target,
    password,
    hasPublicSchemaObjects,
  );
  if (!targetHasObjects) {
    await withTargetClient(target, password, async (client) => {
      await client.query("DROP SCHEMA IF EXISTS public");
    });
  }

  await runPostgresTool(
    "pg_restore",
    [
      ...cleanOptionsForTarget(targetHasObjects),
      "--no-owner",
      "--no-acl",
      "--exit-on-error",
      "--single-transaction",
      "--dbname",
      target.database,
      backupPath,
    ],
    target,
    password,
  );

  const restoredTables = await withTargetClient(target, password, tableSnapshot);
  assertSnapshotMatches(manifest.tables, restoredTables);
  console.log(`Scratch restore verified: ${Object.keys(restoredTables).length} public tables; row counts and RLS match.`);
}

main().catch((error) => {
  console.error(`Database restore failed: ${safeErrorMessage(error)}`);
  process.exitCode = 1;
});
