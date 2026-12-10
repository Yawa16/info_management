const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { spawnSync } = require("node:child_process");
const { test } = require("node:test");
const {
  assertAuthSupport,
  cleanOptionsForTarget,
  postgresEnvironment,
  runPostgresTool,
  safeErrorMessage,
  sslOptions,
} = require("./backup-restore-lib");

const scriptsDirectory = __dirname;
const repoRoot = path.resolve(scriptsDirectory, "../..");
const secret = "backup-test-password";
const developmentUrl = `postgresql://backup-test:${secret}@localhost:5432/not-development`;

test("restore omits cleanup for a fresh database and enables it for repeat restores", () => {
  assert.deepEqual(cleanOptionsForTarget(false), []);
  assert.deepEqual(cleanOptionsForTarget(true), ["--clean", "--if-exists"]);
});

test("restore requires the Supabase Auth objects referenced by the public schema", async () => {
  await assert.rejects(
    assertAuthSupport({ query: async () => ({ rows: [{ ready: false }] }) }),
    /must provide auth\.users, auth\.uid\(\), and auth\.role\(\)/,
  );
  await assert.doesNotReject(
    assertAuthSupport({ query: async () => ({ rows: [{ ready: true }] }) }),
  );
});

function runScript(script, args = [], overrides = {}) {
  return spawnSync(process.execPath, [path.join(scriptsDirectory, script), ...args], {
    cwd: repoRoot,
    encoding: "utf8",
    env: {
      ...process.env,
      NODE_ENV: "development",
      DATABASE_URL: developmentUrl,
      DEV_DATABASE_NAME: "hope_erp_dev",
      DEV_ALLOWED_HOSTS: "localhost",
      DATABASE_SSL: "true",
      ...overrides,
    },
  });
}

for (const script of ["backup.js", "restore.js"]) {
  test(`${script} refuses production without exposing connection credentials`, () => {
    const result = runScript(
      script,
      script === "restore.js" ? ["db/backups/not-a-real.dump"] : [],
      { NODE_ENV: "production" },
    );

    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /production/i);
    assert.doesNotMatch(`${result.stdout}\n${result.stderr}`, /backup-test-password|postgres(?:ql)?:\/\//i);
  });

  test(`${script} refuses a database outside the Development allowlist`, () => {
    const result = runScript(
      script,
      script === "restore.js" ? ["db/backups/not-a-real.dump"] : [],
    );

    assert.notEqual(result.status, 0);
    assert.match(result.stderr, /target must match DEV_DATABASE_NAME/i);
    assert.doesNotMatch(`${result.stdout}\n${result.stderr}`, /backup-test-password|postgres(?:ql)?:\/\//i);
  });
}

test("restore requires a separately named and explicitly confirmed scratch database", () => {
  const scratchUrl = `postgresql://backup-test:${secret}@localhost:5432/hope_erp_dev_scratch`;
  const result = runScript("restore.js", ["db/backups/not-a-real.dump"], {
    DATABASE_URL: scratchUrl,
    DEV_DATABASE_NAME: "hope_erp_dev_scratch",
    SCRATCH_DATABASE_NAME: "hope_erp_dev_scratch",
    RESTORE_CONFIRM_DATABASE: "wrong-name",
  });

  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /RESTORE_CONFIRM_DATABASE/i);
  assert.doesNotMatch(`${result.stdout}\n${result.stderr}`, /backup-test-password|postgres(?:ql)?:\/\//i);
});

test("PostgreSQL client tools receive SSL settings and credentials only through environment", () => {
  const environment = postgresEnvironment(
    {
      host: "localhost",
      port: "5432",
      username: "backup-test",
      database: "hope_erp_dev",
    },
    secret,
  );

  assert.equal(environment.PGSSLMODE, "require");
  assert.equal(environment.PGPASSWORD, secret);
  assert.equal(environment.PGHOST, "localhost");
});

test("plaintext database tools are restricted to loopback scratch databases", (t) => {
  const previousSsl = process.env.DATABASE_SSL;
  t.after(() => {
    if (previousSsl === undefined) delete process.env.DATABASE_SSL;
    else process.env.DATABASE_SSL = previousSsl;
  });
  process.env.DATABASE_SSL = "false";

  const localScratch = {
    host: "127.0.0.1",
    port: "55491",
    username: "scratch",
    database: "hope_erp_scratch",
  };
  assert.equal(postgresEnvironment(localScratch, secret).PGSSLMODE, "disable");
  assert.throws(
    () => postgresEnvironment({ ...localScratch, host: "db.example.test" }, secret),
    /loopback scratch databases/,
  );
  assert.throws(
    () => postgresEnvironment({ ...localScratch, database: "hope_erp_dev" }, secret),
    /loopback scratch databases/,
  );
});

test("database connections encrypt traffic and support optional CA verification", (t) => {
  const savedCertificate = process.env.DATABASE_SSL_CA_CERT;
  delete process.env.DATABASE_SSL_CA_CERT;
  assert.deepEqual(sslOptions(), { rejectUnauthorized: false });

  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "database-ca-"));
  t.after(() => {
    fs.rmSync(directory, { recursive: true, force: true });
    if (savedCertificate === undefined) delete process.env.DATABASE_SSL_CA_CERT;
    else process.env.DATABASE_SSL_CA_CERT = savedCertificate;
  });
  const certificatePath = path.join(directory, "root.crt");
  fs.writeFileSync(certificatePath, "test CA certificate", "utf8");
  process.env.DATABASE_SSL_CA_CERT = certificatePath;
  assert.deepEqual(sslOptions(), {
    ca: "test CA certificate",
    rejectUnauthorized: true,
  });
  const environment = postgresEnvironment(
    {
      host: "localhost",
      port: "5432",
      username: "backup-test",
      database: "hope_erp_dev",
    },
    secret,
  );
  assert.equal(environment.PGSSLMODE, "verify-full");
  assert.equal(environment.PGSSLROOTCERT, certificatePath);
});

test("PostgreSQL tool errors are visible without exposing connection details", async () => {
  const target = {
    host: "private-db-host",
    port: "5432",
    username: "private-db-user",
    database: "private-db-name",
  };
  const password = "private-db-password";
  const detail = `${target.host} ${target.database} ${target.username} ${password}`;
  const script = `process.stderr.write(${JSON.stringify(detail)}); process.exit(2);`;

  await assert.rejects(
    runPostgresTool(process.execPath, ["-e", script], target, password),
    (error) => {
      assert.match(error.message, /failed \(exit 2\)/);
      assert.match(error.message, /\[REDACTED\]/);
      assert.doesNotMatch(error.message, /private-db-host|private-db-name|private-db-user|private-db-password/);
      return true;
    },
  );
});

test("database error output redacts URL credentials", () => {
  const savedUrl = process.env.DATABASE_URL;
  process.env.DATABASE_URL = developmentUrl;
  try {
    const message = safeErrorMessage(
      new Error(`connection failed for ${developmentUrl} and user backup-test`),
    );
    assert.doesNotMatch(message, /backup-test-password|postgres(?:ql)?:\/\//i);
    assert.match(message, /\[REDACTED\]/);
  } finally {
    if (savedUrl === undefined) delete process.env.DATABASE_URL;
    else process.env.DATABASE_URL = savedUrl;
  }
});
