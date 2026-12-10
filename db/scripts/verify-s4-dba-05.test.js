const assert = require("node:assert/strict");
const path = require("node:path");
const { spawnSync } = require("node:child_process");
const { test } = require("node:test");

const verificationScript = path.join(__dirname, "verify-s4-dba-05.js");

test("Sales deletion verifier refuses Production before connecting", () => {
  const result = spawnSync(process.execPath, [verificationScript], {
    cwd: path.resolve(__dirname, "../.."),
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

test("Sales deletion verifier refuses a database outside the Development allowlist", () => {
  const result = spawnSync(process.execPath, [verificationScript], {
    cwd: path.resolve(__dirname, "../.."),
    encoding: "utf8",
    env: {
      ...process.env,
      NODE_ENV: "development",
      DATABASE_URL: "postgresql://sales-test:sales-test@localhost:5432/not-development",
      DEV_DATABASE_NAME: "hope_erp_dev",
      DEV_ALLOWED_HOSTS: "",
    },
  });

  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /target must match DEV_DATABASE_NAME/);
  assert.doesNotMatch(result.stderr, /sales-test|postgres(?:ql)?:\/\//i);
});
