const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const readline = require("node:readline/promises");
const reconciliation = require("../migration-history-reconciliation.json");
const {
  createClient,
  databaseUrl,
  ensureMigrationTable,
  hostIsAllowedForReset,
  migrationFiles,
  quoteIdentifier,
  repoRoot,
} = require("./lib");
const {
  baselineMigrationState,
  classifyMigrationHistory,
  cleanBaselineBootstrapAllowed,
  freshBootstrapAllowed,
  sameChecksum,
} = require("./migration-reconciliation");

const migrationsDirectory = path.join(repoRoot, "db", "migrations");
const advisoryLockKey = 684219;

function recordsByFilename(result) {
  return new Map(result.rows.map((row) => [row.filename, row]));
}

function schemaBaseline() {
  const definition = reconciliation.cleanBootstrap;
  const contents = fs.readFileSync(path.join(repoRoot, definition.baselinePath), "utf8");
  const checksum = crypto.createHash("sha256")
    .update(contents.replace(/\r\n/g, "\n"), "utf8")
    .digest("hex");
  return { ...definition, checksum, contents };
}

async function migrationState(client, files) {
  await ensureMigrationTable(client);
  const appliedResult = await client.query(
    "SELECT filename, checksum, applied_at FROM public.schema_migrations ORDER BY filename",
  );
  const baseline = schemaBaseline();
  const baselineState = baselineMigrationState(
    files,
    recordsByFilename(appliedResult),
    baseline.markerFilename,
    baseline.checksum,
    baseline.coversThrough,
  );
  const historyReconciliation = baselineState.baseline
    ? {
      ...reconciliation,
      entries: reconciliation.entries.filter(
        (entry) => entry.filename > baseline.coversThrough
          && (!entry.replacementMigration || entry.replacementMigration > baseline.coversThrough),
      ),
    }
    : reconciliation;
  const target = databaseUrl();
  const allowFreshBootstrap = baselineState.baseline
    ? false
    : freshBootstrapAllowed(
      baselineState.applied,
      target,
      process.env,
      hostIsAllowedForReset(target.host),
    );
  const history = classifyMigrationHistory(
    baselineState.files,
    baselineState.applied,
    historyReconciliation,
    { allowFreshBootstrap },
  );
  return {
    allFiles: files,
    applied: baselineState.applied,
    baseline: baselineState.baseline,
    coveredFiles: baselineState.coveredFiles,
    files: baselineState.files,
    ...history,
  };
}

function assertChecksumsUnchanged(state) {
  if (state.mismatched.length || state.missing.length) {
    const details = [
      ...state.mismatched.map((file) => `${file.filename}: checksum differs from the applied version`),
      ...state.missing.map((filename) => `${filename}: required migration source is missing locally or not recorded as applied`),
    ];
    throw new Error(
      `Migration history does not match the repository:\n- ${details.join("\n- ")}\nRestore the original migration or add a specifically reviewed reconciliation entry; never silently skip an applied migration.`,
    );
  }
}

async function showStatus(client, files) {
  const state = await migrationState(client, files);
  const { applied, baseline, coveredFiles, missing, mismatched, reconciled } = state;
  const reconciledNames = new Set(reconciled.map((entry) => entry.filename));
  const connection = databaseUrl();
  console.log(`Database: ${connection.database} (${connection.host})`);
  if (baseline) {
    console.log(
      `Schema baseline: ${baseline.markerFilename} (SHA-256 ${baseline.checksum}; covers through ${baseline.coversThrough})`,
    );
  }
  console.log("Migrations:");
  for (const entry of reconciled) {
    console.log(`  [reconciled] ${entry.filename}: ${entry.reason}`);
  }
  if (state.allFiles.length === 0 && missing.length === 0) {
    console.log("  No migration files found.");
  }
  const coveredNames = new Set(coveredFiles.map((file) => file.filename));
  for (const file of state.allFiles) {
    if (coveredNames.has(file.filename)) {
      console.log(`  [baseline covered] ${file.filename}`);
      continue;
    }
    const record = applied.get(file.filename);
    if (!record) {
      console.log(`  [pending] ${file.filename}`);
    } else if (!sameChecksum(record.checksum, file.checksum) && !reconciledNames.has(file.filename)) {
      console.log(`  [checksum mismatch] ${file.filename}`);
    } else if (!sameChecksum(record.checksum, file.checksum)) {
      console.log(`  [applied; reconciled checksum] ${file.filename} (${record.applied_at.toISOString()})`);
    } else {
      console.log(`  [applied] ${file.filename} (${record.applied_at.toISOString()})`);
    }
  }
  for (const filename of missing) {
    console.log(`  [missing locally] ${filename}`);
  }
  assertChecksumsUnchanged({ missing, mismatched });
}

async function applyMigrations(client, files) {
  const state = await migrationState(client, files);
  assertChecksumsUnchanged(state);
  if (state.files.length === 0) {
    console.log("No pending migration files. schema_migrations is ready.");
    return;
  }

  for (const file of state.files) {
    await client.query("BEGIN");
    try {
      await client.query("SELECT pg_advisory_xact_lock($1)", [advisoryLockKey]);
      const existing = await client.query(
        "SELECT checksum FROM public.schema_migrations WHERE filename = $1",
        [file.filename],
      );
      if (existing.rowCount > 0) {
        if (!sameChecksum(existing.rows[0].checksum, file.checksum)) {
          if (state.reconciled.some((entry) => entry.filename === file.filename)) {
            await client.query("COMMIT");
            console.log(`Already applied (documented reconciliation): ${file.filename}`);
            continue;
          }
          throw new Error(
            `${file.filename} was applied with a different checksum. Restore the original migration; do not edit applied migrations.`,
          );
        }
        await client.query("COMMIT");
        console.log(`Already applied: ${file.filename}`);
        continue;
      }

      console.log(`Applying: ${file.filename}`);
      await client.query(file.contents);
      await client.query(
        "INSERT INTO public.schema_migrations (filename, checksum) VALUES ($1, $2)",
        [file.filename, file.checksum],
      );
      await client.query("COMMIT");
      console.log(`Applied: ${file.filename}`);
    } catch (error) {
      await client.query("ROLLBACK");
      throw new Error(`Migration ${file.filename} failed: ${error.message}`, { cause: error });
    }
  }
}

async function assertCleanBaselineTarget(client, target) {
  const roles = await client.query(`
    SELECT role_name
    FROM unnest(ARRAY['anon', 'authenticated', 'service_role', 'supabase_admin']::TEXT[]) AS role_name
    WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = role_name)
  `);
  if (roles.rowCount > 0) {
    throw new Error(
      `Clean baseline bootstrap requires Supabase roles: ${roles.rows.map((row) => row.role_name).join(", ")}.`,
    );
  }

  const auth = await client.query(`
    SELECT to_regclass('auth.users') IS NOT NULL
      AND to_regprocedure('auth.uid()') IS NOT NULL
      AND to_regprocedure('auth.role()') IS NOT NULL AS ready
  `);
  if (!auth.rows[0].ready) {
    throw new Error(
      "Clean baseline bootstrap requires auth.users and auth.uid() from the isolated Supabase Auth setup.",
    );
  }

  const extension = await client.query(`
    SELECT namespace.nspname
    FROM pg_extension AS installed
    JOIN pg_namespace AS namespace ON namespace.oid = installed.extnamespace
    WHERE installed.extname = 'pg_trgm'
  `);
  if (extension.rowCount > 0 && extension.rows[0].nspname !== "public") {
    throw new Error("Clean baseline bootstrap requires pg_trgm to be installed in the public schema.");
  }

  const ledger = await client.query(
    "SELECT to_regclass('public.schema_migrations') IS NOT NULL AS exists",
  );
  if (ledger.rows[0].exists) {
    const records = await client.query("SELECT count(*)::INTEGER AS count FROM public.schema_migrations");
    if (records.rows[0].count !== 0) {
      throw new Error("Clean baseline bootstrap refused: migration ledger is not empty.");
    }
  }

  const objects = await client.query(`
    SELECT
      EXISTS (
        SELECT 1
        FROM pg_class AS relation
        JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
        WHERE namespace.nspname = 'public'
          AND relation.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')
          AND relation.relname <> 'schema_migrations'
          AND NOT EXISTS (
            SELECT 1
            FROM pg_depend AS dependency
            JOIN pg_extension AS extension ON extension.oid = dependency.refobjid
            WHERE dependency.classid = 'pg_class'::regclass
              AND dependency.objid = relation.oid
              AND dependency.refclassid = 'pg_extension'::regclass
              AND dependency.deptype = 'e'
          )
      )
      OR EXISTS (
        SELECT 1
        FROM pg_proc AS routine
        JOIN pg_namespace AS namespace ON namespace.oid = routine.pronamespace
        WHERE namespace.nspname = 'public'
          AND NOT EXISTS (
            SELECT 1
            FROM pg_depend AS dependency
            WHERE dependency.classid = 'pg_proc'::regclass
              AND dependency.objid = routine.oid
              AND dependency.refclassid = 'pg_extension'::regclass
              AND dependency.deptype = 'e'
          )
      )
      OR EXISTS (
        SELECT 1
        FROM pg_type AS type
        JOIN pg_namespace AS namespace ON namespace.oid = type.typnamespace
        WHERE namespace.nspname = 'public'
          AND type.typname NOT IN ('schema_migrations', '_schema_migrations')
          AND type.typtype <> 'p'
          AND NOT EXISTS (
            SELECT 1
            FROM pg_depend AS dependency
            WHERE dependency.classid = 'pg_type'::regclass
              AND dependency.objid = type.oid
              AND dependency.refclassid = 'pg_extension'::regclass
              AND dependency.deptype = 'e'
          )
      ) AS has_objects
  `);
  if (objects.rows[0].has_objects) {
    throw new Error(
      `Clean baseline bootstrap refused: public schema in "${target.database}" is not empty.`,
    );
  }
}

async function bootstrapScratchFromBaseline(client, files) {
  const target = databaseUrl();
  cleanBaselineBootstrapAllowed(
    target,
    process.env,
    hostIsAllowedForReset(target.host),
  );
  if (
    !["localhost", "127.0.0.1", "::1"].includes(target.host)
    && process.env.DATABASE_SSL !== "true"
  ) {
    throw new Error("Clean baseline bootstrap requires DATABASE_SSL=true for remote PostgreSQL.");
  }
  await assertCleanBaselineTarget(client, target);

  const baseline = schemaBaseline();
  await client.query("BEGIN");
  try {
    const ledger = await client.query(
      "SELECT to_regclass('public.schema_migrations') IS NOT NULL AS exists",
    );
    if (ledger.rows[0].exists) {
      await client.query("DROP TABLE public.schema_migrations");
    }
    console.log(`Applying clean schema baseline: ${baseline.baselinePath}`);
    await client.query(baseline.contents);
    await client.query("RESET ALL");
    await ensureMigrationTable(client);
    await client.query(
      "INSERT INTO public.schema_migrations (filename, checksum) VALUES ($1, $2)",
      [baseline.markerFilename, baseline.checksum],
    );
    await client.query("COMMIT");
  } catch (error) {
    await client.query("ROLLBACK");
    throw new Error(`Clean schema baseline failed: ${error.message}`, { cause: error });
  }
  console.log("Applied clean schema baseline and recorded its exact checksum.");
  await applyMigrations(client, files);
}

async function resetDatabase() {
  if (process.env.NODE_ENV === "production") {
    throw new Error("Reset refused: NODE_ENV=production.");
  }
  if (process.env.ALLOW_DATABASE_RESET !== "true") {
    throw new Error("Reset refused: set ALLOW_DATABASE_RESET=true only for a development database.");
  }

  const target = databaseUrl();
  const expectedName = process.env.DEV_DATABASE_NAME;
  if (!expectedName || target.database !== expectedName) {
    throw new Error(
      `Reset refused: target database "${target.database}" must exactly match DEV_DATABASE_NAME.`,
    );
  }
  if (!hostIsAllowedForReset(target.host)) {
    throw new Error(
      `Reset refused: host "${target.host}" is not localhost or an exact entry in DEV_ALLOWED_HOSTS.`,
    );
  }

  const admin = databaseUrl("DATABASE_ADMIN_URL");
  if (admin.host !== target.host || admin.port !== target.port) {
    throw new Error("Reset refused: DATABASE_ADMIN_URL must use the same host and port as DATABASE_URL.");
  }
  if (admin.database === target.database) {
    throw new Error("Reset refused: DATABASE_ADMIN_URL must connect to a maintenance database, not the target.");
  }

  if (!process.stdin.isTTY || !process.stdout.isTTY) {
    throw new Error("Reset requires an interactive terminal so the database name can be confirmed.");
  }
  const prompt = readline.createInterface({ input: process.stdin, output: process.stdout });
  try {
    const answer = await prompt.question(
      `This permanently drops all data in "${target.database}". Type RESET ${target.database} to continue: `,
    );
    if (answer !== `RESET ${target.database}`) {
      throw new Error("Reset cancelled: confirmation did not match.");
    }
  } finally {
    prompt.close();
  }

  const client = createClient("DATABASE_ADMIN_URL");
  await client.connect();
  try {
    const owner = await client.query("SELECT 1 FROM pg_roles WHERE rolname = $1", [target.username]);
    if (owner.rowCount === 0) {
      throw new Error(
        `Reset refused: database owner "${target.username}" does not exist on the target PostgreSQL server.`,
      );
    }
    await client.query("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = $1 AND pid <> pg_backend_pid()", [target.database]);
    await client.query(`DROP DATABASE IF EXISTS ${quoteIdentifier(target.database)} WITH (FORCE)`);
    await client.query(
      `CREATE DATABASE ${quoteIdentifier(target.database)} OWNER ${quoteIdentifier(target.username)}`,
    );
    console.log(`Recreated development database "${target.database}" owned by "${target.username}".`);
  } finally {
    await client.end();
  }
}

async function withDatabase(action) {
  const client = createClient();
  await client.connect();
  try {
    await action(client);
  } finally {
    await client.end();
  }
}

async function main() {
  const command = process.argv[2];
  if (command === "reset") {
    await resetDatabase();
    return;
  }

  if (!["migrate", "status", "bootstrap-scratch"].includes(command)) {
    throw new Error(
      "Usage: npm run db:migrate | npm run db:status | npm run db:bootstrap-scratch | npm run db:reset",
    );
  }

  const files = migrationFiles(migrationsDirectory, reconciliation.allowedDuplicateNumbers);
  await withDatabase(async (client) => {
    if (command === "status") {
      await showStatus(client, files);
    } else if (command === "bootstrap-scratch") {
      await bootstrapScratchFromBaseline(client, files);
    } else {
      await applyMigrations(client, files);
    }
  });
}

main().catch((error) => {
  console.error(`Database command failed: ${error.message}`);
  process.exitCode = 1;
});
