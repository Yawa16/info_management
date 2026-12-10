const assert = require("node:assert/strict");
const test = require("node:test");
const { classifyMigrationHistory } = require("./migration-reconciliation");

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
const sourceUnavailableFilename = "20261129250000_customer_manual_number.sql";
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
  ],
};

test("accepts only pinned historical source/checksum exceptions", () => {
  const applied = new Map([
    [productFile.filename, { checksum: reconciliation.entries[0].recordedChecksum }],
    [sourceUnavailableFilename, { checksum: reconciliation.entries[1].recordedChecksum }],
  ]);
  const state = classifyMigrationHistory(
    [productFile, customerReplacement, productReplacement],
    applied,
    reconciliation,
  );

  assert.deepEqual(state.missing, []);
  assert.deepEqual(state.mismatched, []);
  assert.deepEqual(
    state.reconciled.map((entry) => entry.filename).sort(),
    [productFile.filename, sourceUnavailableFilename].sort(),
  );
});

test("does not accept an unknown checksum for an applied migration", () => {
  const applied = new Map([
    [productFile.filename, { checksum: "unknown-checksum" }],
  ]);
  const state = classifyMigrationHistory(
    [productFile, customerReplacement, productReplacement],
    applied,
    reconciliation,
  );

  assert.deepEqual(state.mismatched, [productFile]);
  assert.deepEqual(state.reconciled, []);
});

test("does not allow a source-unavailable migration to be silently skipped on a fresh database", () => {
  const state = classifyMigrationHistory(
    [customerReplacement, productReplacement],
    new Map(),
    reconciliation,
  );

  assert.ok(state.missing.includes(sourceUnavailableFilename));
});

test("requires every reconciled entry's forward replacement", () => {
  assert.throws(
    () => classifyMigrationHistory(
      [productFile],
      new Map(),
      reconciliation,
    ),
    /requires 20261204010000_product_soft_delete_replacement\.sql/,
  );
});
