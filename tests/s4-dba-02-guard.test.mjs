import assert from "node:assert/strict";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const repositoryRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const verificationScript = path.join(repositoryRoot, "db", "scripts", "verify-s4-dba-02.js");

test("payment balance verification refuses Production before connecting", () => {
  const result = spawnSync(process.execPath, [verificationScript], {
    cwd: repositoryRoot,
    encoding: "utf8",
    env: {
      ...process.env,
      NODE_ENV: "production",
      DATABASE_URL: "",
      DEV_DATABASE_NAME: "",
      DEV_ALLOWED_HOSTS: "",
    },
  });

  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Refusing database seeding or verification in production/);
  assert.doesNotMatch(result.stderr, /postgres(?:ql)?:\/\//i);
});

test("payment balance verification refuses a database outside the Development allowlist", () => {
  const result = spawnSync(process.execPath, [verificationScript], {
    cwd: repositoryRoot,
    encoding: "utf8",
    env: {
      ...process.env,
      NODE_ENV: "development",
      DATABASE_URL: "postgresql://verification-test:verification-test@localhost:5432/not-development",
      DEV_DATABASE_NAME: "hope_erp_dev",
      DEV_ALLOWED_HOSTS: "",
    },
  });

  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /target must match DEV_DATABASE_NAME/);
  assert.doesNotMatch(result.stderr, /verification-test|postgres(?:ql)?:\/\//i);
});
