const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");
const { classifyMigrationHistory } = require("./migration-reconciliation");
const { migrationFiles } = require("./lib");

const productFile = {
  filename: "20261123100000_product_soft_delete.sql",
  checksum: "3800c2197e030cfc47a48addbb80384344a44757474000a1bf40bee9375995af",
};
const customerReplacement = {
  filename: "20261203235900_customer_manual_number_replacement.sql",
  checksum: "customer-replacement",
};
const productReplacement = {
  filename: "20261204010000_product_soft_delete_replacement.sql",
  checksum: "product-replacement",
};
const dashboardReplacement = {
  filename: "20261206160000_dashboard_product_creation_count_replacement.sql",
  checksum: "dashboard-replacement",
};
const sourceUnavailableFilename = "20261129250000_customer_manual_number.sql";
const dashboardSourceUnavailableFilename = "20261202150000_dashboard_product_creation_count.sql";
const reconciliation = {
  entries: [
    {
      filename: productFile.filename,
      type: "checksum_defect",
      recordedChecksum: "3800c2197e030cfc47a48adbb80384344a44757474000a1bf40bee9375995af",
      sourceChecksums: [productFile.checksum],
      replacementMigration: productReplacement.filename,
      replacementChecksum: productReplacement.checksum,
      reason: "Pinned checksum defect for the shared development database.",
    },
    {
      filename: sourceUnavailableFilename,
      type: "source_unavailable",
      recordedChecksum: "1cf25a8e0f36021749c62be77a4f7dece4dc19d3e842339c1c3a7778520335ff",
      replacementMigration: customerReplacement.filename,
      replacementChecksum: customerReplacement.checksum,
      reason: "Pinned applied checksum with an explicit forward replacement.",
    },
    {
      filename: dashboardSourceUnavailableFilename,
      type: "source_unavailable",
      recordedChecksum: "dashboard-source-checksum",
      replacementMigration: dashboardReplacement.filename,
      replacementChecksum: dashboardReplacement.checksum,
      reason: "Pinned applied checksum with an explicit forward replacement.",
    },
  ],
};

test("accepts only pinned historical source/checksum exceptions", () => {
  const applied = new Map([
    [productFile.filename, { checksum: reconciliation.entries[0].recordedChecksum }],
    [sourceUnavailableFilename, { checksum: reconciliation.entries[1].recordedChecksum }],
    [dashboardSourceUnavailableFilename, { checksum: reconciliation.entries[2].recordedChecksum }],
  ]);
  const state = classifyMigrationHistory(
    [productFile, customerReplacement, productReplacement, dashboardReplacement],
    applied,
    reconciliation,
  );

  assert.deepEqual(state.missing, []);
  assert.deepEqual(state.mismatched, []);
  assert.deepEqual(
    state.reconciled.map((entry) => entry.filename).sort(),
    [productFile.filename, sourceUnavailableFilename, dashboardSourceUnavailableFilename].sort(),
  );
});

test("does not accept an unknown checksum for an applied migration", () => {
  const applied = new Map([
    [productFile.filename, { checksum: "unknown-checksum" }],
  ]);
  const state = classifyMigrationHistory(
    [productFile, customerReplacement, productReplacement, dashboardReplacement],
    applied,
    reconciliation,
  );

  assert.deepEqual(state.mismatched, [productFile]);
  assert.deepEqual(state.reconciled, []);
});

test("accepts a pinned CRLF-only checksum difference", () => {
  const lineEndingFile = {
    filename: "003_create_user_management_schema.sql",
    checksum: "lf-checksum",
    crlfChecksum: "crlf-checksum",
  };
  const entry = {
    filename: lineEndingFile.filename,
    type: "line_ending_only",
    recordedChecksum: "crlf-checksum",
    sourceChecksum: "lf-checksum",
    crlfChecksum: "crlf-checksum",
    reason: "Exact source with CRLF line endings.",
  };
  const state = classifyMigrationHistory(
    [lineEndingFile],
    new Map([[lineEndingFile.filename, { checksum: "crlf-checksum" }]]),
    { entries: [entry] },
  );

  assert.deepEqual(state.mismatched, []);
  assert.deepEqual(state.reconciled, [entry]);
});

test("does not accept a SQL-content difference as a line-ending-only checksum", () => {
  const lineEndingFile = {
    filename: "20261231120000_line_endings_only.sql",
    checksum: "lf-checksum",
    crlfChecksum: "crlf-checksum",
  };
  const entry = {
    filename: lineEndingFile.filename,
    type: "line_ending_only",
    recordedChecksum: "crlf-checksum",
    sourceChecksum: "lf-checksum",
    crlfChecksum: "crlf-checksum",
    reason: "Exact source with CRLF line endings.",
  };
  const state = classifyMigrationHistory(
    [lineEndingFile],
    new Map([[lineEndingFile.filename, { checksum: "different-content" }]]),
    { entries: [entry] },
  );

  assert.deepEqual(state.mismatched, [lineEndingFile]);
  assert.deepEqual(state.reconciled, []);
});

test("computes stable LF checksums for SQL files with either line ending", (t) => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "migration-checksum-"));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  const filename = path.join(directory, "001_line_endings.sql");

  fs.writeFileSync(filename, "SELECT 1;\n", "utf8");
  const lfFile = migrationFiles(directory)[0];
  fs.writeFileSync(filename, "SELECT 1;\r\n", "utf8");
  const crlfFile = migrationFiles(directory)[0];

  assert.equal(lfFile.checksum, crlfFile.checksum);
  assert.equal(lfFile.crlfChecksum, crlfFile.crlfChecksum);
  assert.notEqual(lfFile.checksum, lfFile.crlfChecksum);
});

test("does not allow a source-unavailable migration to be silently skipped on a fresh database", () => {
  const state = classifyMigrationHistory(
    [customerReplacement, productReplacement, dashboardReplacement],
    new Map(),
    reconciliation,
  );

  assert.ok(state.missing.includes(sourceUnavailableFilename));
  assert.ok(state.missing.includes(dashboardSourceUnavailableFilename));
});

test("requires every reconciled entry's forward replacement", () => {
  assert.throws(
    () => classifyMigrationHistory(
      [productFile, customerReplacement, dashboardReplacement],
      new Map(),
      reconciliation,
    ),
    /requires 20261204010000_product_soft_delete_replacement\.sql/,
  );
});
