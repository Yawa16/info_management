const assert = require("node:assert/strict");
const path = require("node:path");
const { spawnSync } = require("node:child_process");
const { test } = require("node:test");

const verificationScript = path.join(__dirname, "verify-s4-dba-06.js");

function runVerifier(environment) {
  return spawnSync(process.execPath, [verificationScript], {
    cwd: path.resolve(__dirname, "../.."),
    encoding: "utf8",
    env: {
      ...process.env,
      DATABASE_URL: "",
      DEV_DATABASE_NAME: "",
      DEV_ALLOWED_HOSTS: "",
      ...environment,
    },
  });
}

test("final database verifier refuses Production before connecting", () => {
  const result = runVerifier({ NODE_ENV: "production" });

  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /Refusing database seeding or verification in production/);
  assert.doesNotMatch(result.stderr, /postgres(?:ql)?:\/\//i);
});

test("final database verifier refuses an unapproved database name", () => {
  const result = runVerifier({
    NODE_ENV: "development",
    DATABASE_URL: "postgresql://review-test:review-test@127.0.0.1:5432/not-development",
    DEV_DATABASE_NAME: "hope_erp_dev",
    DEV_ALLOWED_HOSTS: "127.0.0.1",
  });

  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /target must match DEV_DATABASE_NAME/);
  assert.doesNotMatch(result.stderr, /review-test|postgres(?:ql)?:\/\//i);
});

test("final database verifier refuses a host outside the Development allowlist", () => {
  const result = runVerifier({
    NODE_ENV: "development",
    DATABASE_URL: "postgresql://review-test:review-test@not-allowlisted.invalid:5432/hope_erp_dev",
    DEV_DATABASE_NAME: "hope_erp_dev",
    DEV_ALLOWED_HOSTS: "",
  });

  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /host is not allowlisted for development/);
  assert.doesNotMatch(result.stderr, /review-test|postgres(?:ql)?:\/\//i);
});
