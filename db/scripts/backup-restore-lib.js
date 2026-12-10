const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const { spawn } = require("node:child_process");
const { Client } = require("pg");
const { assertDevelopmentDatabase, repoRoot } = require("./lib");

const backupDirectory = path.join(repoRoot, "db", "backups");
const manifestVersion = 1;

function targetConnection() {
  const target = assertDevelopmentDatabase();
  const url = new URL(target.value);

  return {
    target,
    password: decodeURIComponent(url.password),
    hostFingerprint: crypto.createHash("sha256").update(target.host).digest("hex"),
  };
}

function postgresEnvironment(target, password) {
  const certificateAuthority = process.env.DATABASE_SSL_CA_CERT;
  if (!certificateAuthority) {
    throw new Error(
      "TLS verification refused: DATABASE_SSL_CA_CERT must contain the trusted database CA certificate.",
    );
  }
  const certificatePath = path.resolve(certificateAuthority);
  if (!fs.existsSync(certificatePath) || !fs.statSync(certificatePath).isFile()) {
    throw new Error("TLS verification refused: DATABASE_SSL_CA_CERT does not point to a readable CA certificate.");
  }
  return {
    ...process.env,
    PGHOST: target.host,
    PGPORT: target.port,
    PGUSER: target.username,
    PGPASSWORD: password,
    PGDATABASE: target.database,
    PGSSLMODE: "verify-full",
    PG_COLOR: "never",
    PGSSLROOTCERT: certificatePath,
  };
}

function sslOptions() {
  const certificateAuthority = process.env.DATABASE_SSL_CA_CERT;
  if (!certificateAuthority) {
    throw new Error(
      "TLS verification refused: DATABASE_SSL_CA_CERT must contain the trusted database CA certificate.",
    );
  }
  const certificatePath = path.resolve(certificateAuthority);
  if (!fs.existsSync(certificatePath) || !fs.statSync(certificatePath).isFile()) {
    throw new Error("TLS verification refused: DATABASE_SSL_CA_CERT does not point to a readable CA certificate.");
  }
  return {
    ca: fs.readFileSync(certificatePath, "utf8"),
    rejectUnauthorized: true,
  };
}

function createSslClient(target, password) {
  return new Client({
    host: target.host,
    port: Number(target.port),
    user: target.username,
    password,
    database: target.database,
    ssl: sslOptions(),
    connectionTimeoutMillis: 10000,
    application_name: "hope-erp-backup-tools",
  });
}

function runPostgresTool(command, args, target, password) {
  return new Promise((resolve, reject) => {
    const stderr = [];
    const child = spawn(command, args, {
      cwd: repoRoot,
      env: postgresEnvironment(target, password),
      stdio: ["ignore", "ignore", "pipe"],
      windowsHide: true,
    });

    child.stderr.on("data", (chunk) => stderr.push(chunk));
    child.once("error", (error) => {
      reject(new Error(`${command} could not start (${error.code || "unknown error"}).`));
    });
    child.once("close", (code, signal) => {
      if (code === 0) {
        resolve();
        return;
      }
      let detail = Buffer.concat(stderr).toString("utf8").replace(/[\r\n]+/g, " ").trim();
      for (const value of [target.host, target.database, target.username, password]) {
        if (value) detail = detail.replaceAll(value, "[REDACTED]");
      }
      reject(new Error(
        `${command} failed (exit ${code === null ? signal : code})${detail ? `: ${detail}` : "."}`,
      ));
    });
  });
}

function quoteIdentifier(identifier) {
  return `"${identifier.replaceAll('"', '""')}"`;
}

async function tableSnapshot(client) {
  const result = await client.query(`
    SELECT relation.relname AS table_name, relation.relrowsecurity AS rls_enabled
    FROM pg_class AS relation
    JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
    WHERE namespace.nspname = 'public'
      AND relation.relkind IN ('r', 'p')
      AND NOT relation.relispartition
    ORDER BY relation.relname
  `);
  const tables = {};

  for (const row of result.rows) {
    const count = await client.query(
      `SELECT count(*)::text AS row_count FROM public.${quoteIdentifier(row.table_name)}`,
    );
    tables[row.table_name] = {
      rowCount: count.rows[0].row_count,
      rlsEnabled: row.rls_enabled,
    };
  }

  return tables;
}

async function hasPublicSchemaObjects(client) {
  const result = await client.query(`
    SELECT
      EXISTS (
        SELECT 1
        FROM pg_class AS relation
        JOIN pg_namespace AS namespace ON namespace.oid = relation.relnamespace
        WHERE namespace.nspname = 'public'
          AND relation.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')
      )
      OR EXISTS (
        SELECT 1
        FROM pg_proc AS routines
        JOIN pg_namespace AS namespace ON namespace.oid = routines.pronamespace
        WHERE namespace.nspname = 'public'
      )
      OR EXISTS (
        SELECT 1
        FROM pg_type AS types
        JOIN pg_namespace AS namespace ON namespace.oid = types.typnamespace
        WHERE namespace.nspname = 'public'
          AND types.typtype <> 'p'
      ) AS has_objects
  `);
  return result.rows[0].has_objects;
}

function cleanOptionsForTarget(hasObjects) {
  return hasObjects ? ["--clean", "--if-exists"] : [];
}

async function assertAuthSupport(client) {
  const result = await client.query(`
    SELECT to_regclass('auth.users') IS NOT NULL
      AND to_regprocedure('auth.uid()') IS NOT NULL
      AND to_regprocedure('auth.role()') IS NOT NULL AS ready
  `);
  if (!result.rows[0].ready) {
    throw new Error(
      "Restore refused: scratch database must provide auth.users, auth.uid(), and auth.role().",
    );
  }
}

async function withTargetClient(target, password, action) {
  const client = createSslClient(target, password);
  await client.connect();
  try {
    return await action(client);
  } finally {
    await client.end();
  }
}

function validateManifest(manifest) {
  if (
    !manifest ||
    manifest.version !== manifestVersion ||
    !manifest.source ||
    typeof manifest.source.databaseName !== "string" ||
    !/^[a-f0-9]{64}$/.test(manifest.source.hostFingerprint || "") ||
    !manifest.tables ||
    typeof manifest.tables !== "object" ||
    Array.isArray(manifest.tables)
  ) {
    throw new Error("Backup manifest is invalid or unsupported.");
  }

  for (const [tableName, table] of Object.entries(manifest.tables)) {
    if (
      !/^[a-zA-Z0-9_]+$/.test(tableName) ||
      !table ||
      !/^\d+$/.test(String(table.rowCount)) ||
      typeof table.rlsEnabled !== "boolean"
    ) {
      throw new Error("Backup manifest contains invalid table metadata.");
    }
  }
}

function safeErrorMessage(error) {
  let message = String(error.message || error);
  const connectionString = process.env.DATABASE_URL;

  if (connectionString) {
    message = message.replaceAll(connectionString, "[DATABASE_URL redacted]");
    try {
      const url = new URL(connectionString);
      for (const value of [
        decodeURIComponent(url.username),
        decodeURIComponent(url.password),
        url.username,
        url.password,
        ...[...url.searchParams.entries()].flatMap(([key, item]) =>
          /password|secret|token|key/i.test(key) ? [item] : [],
        ),
      ]) {
        if (value) message = message.replaceAll(value, "[REDACTED]");
      }
    } catch {
      return "[Database error details redacted because DATABASE_URL is invalid.]";
    }
  }

  return message;
}

function assertScratchRestoreTarget(target) {
  if (
    !process.env.SCRATCH_DATABASE_NAME ||
    target.database !== process.env.SCRATCH_DATABASE_NAME ||
    !/scratch/i.test(target.database)
  ) {
    throw new Error("Restore refused: DATABASE_URL must match SCRATCH_DATABASE_NAME and name a scratch database.");
  }
  if (process.env.RESTORE_CONFIRM_DATABASE !== target.database) {
    throw new Error("Restore refused: set RESTORE_CONFIRM_DATABASE to the exact scratch database name.");
  }
}

module.exports = {
  assertAuthSupport,
  assertScratchRestoreTarget,
  backupDirectory,
  cleanOptionsForTarget,
  hasPublicSchemaObjects,
  manifestVersion,
  postgresEnvironment,
  runPostgresTool,
  safeErrorMessage,
  sslOptions,
  tableSnapshot,
  targetConnection,
  validateManifest,
  withTargetClient,
};
