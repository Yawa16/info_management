const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");
const {
  baselineMigrationState,
  classifyMigrationHistory,
  cleanBaselineBootstrapAllowed,
  freshBootstrapAllowed,
  sameChecksum,
} = require("./migration-reconciliation");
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
const displayCodesReplacement = {
  filename: "20261210100100_hr_display_codes_replacement.sql",
  checksum: "display-codes-replacement",
};
const sourceUnavailableFilename = "20261129250000_customer_manual_number.sql";
const dashboardSourceUnavailableFilename = "20261202150000_dashboard_product_creation_count.sql";
const displayCodesSourceUnavailableFilename = "20261208002000_hr_display_codes.sql";
const baselineMarkerFilename = "__baseline__:hope_erp_development_schema_snapshot.sql";
const baselineCutoff = displayCodesReplacement.filename;
const bootstrapSourceFilename = "20261129250000_customer_manual_number.sql";
const bootstrapEntry = {
  filename: bootstrapSourceFilename,
  type: "bootstrap_replacement",
  recordedChecksum: "1cf25a8e0f36021749c62be77a4f7dece4dc19d3e842339c1c3a7778520335ff",
  replacementMigration: customerReplacement.filename,
  replacementChecksum: customerReplacement.checksum,
  reason: "Approved clean-scratch bootstrap replacement.",
};
const bootstrapReconciliation = { entries: [bootstrapEntry] };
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
    {
      filename: displayCodesSourceUnavailableFilename,
      type: "source_unavailable",
      recordedChecksum: "display-codes-source-checksum",
      replacementMigration: displayCodesReplacement.filename,
      replacementChecksum: displayCodesReplacement.checksum,
      reason: "Pinned applied checksum with a catalog-verified forward replacement.",
    },
  ],
};

test("accepts only pinned historical source/checksum exceptions", () => {
  const applied = new Map([
    [productFile.filename, { checksum: reconciliation.entries[0].recordedChecksum }],
    [sourceUnavailableFilename, { checksum: reconciliation.entries[1].recordedChecksum }],
    [dashboardSourceUnavailableFilename, { checksum: reconciliation.entries[2].recordedChecksum }],
    [displayCodesSourceUnavailableFilename, { checksum: reconciliation.entries[3].recordedChecksum }],
  ]);
  const state = classifyMigrationHistory(
    [productFile, customerReplacement, productReplacement, dashboardReplacement, displayCodesReplacement],
    applied,
    reconciliation,
  );

  assert.deepEqual(state.missing, []);
  assert.deepEqual(state.mismatched, []);
  assert.deepEqual(
    state.reconciled.map((entry) => entry.filename).sort(),
    [
      productFile.filename,
      sourceUnavailableFilename,
      dashboardSourceUnavailableFilename,
      displayCodesSourceUnavailableFilename,
    ].sort(),
  );
});

test("does not accept an unknown checksum for an applied migration", () => {
  const applied = new Map([
    [productFile.filename, { checksum: "unknown-checksum" }],
  ]);
  const state = classifyMigrationHistory(
    [productFile, customerReplacement, productReplacement, dashboardReplacement, displayCodesReplacement],
    applied,
    reconciliation,
  );

  assert.deepEqual(state.mismatched, [productFile]);
  assert.deepEqual(state.reconciled, []);
});

test("keeps bootstrap replacements blocked unless an explicit fresh-ledger opt-in is passed", () => {
  const files = [customerReplacement];
  const state = classifyMigrationHistory(
    files,
    new Map(),
    bootstrapReconciliation,
  );

  assert.deepEqual(state.missing, [bootstrapSourceFilename]);
  assert.deepEqual(state.reconciled, []);
});

test("allows a pinned bootstrap replacement only for an explicitly opted-in empty ledger", () => {
  const files = [customerReplacement];
  const freshState = classifyMigrationHistory(
    files,
    new Map(),
    bootstrapReconciliation,
    { allowFreshBootstrap: true },
  );

  assert.deepEqual(freshState.missing, []);
  assert.deepEqual(freshState.reconciled, [bootstrapEntry]);
  assert.throws(
    () => classifyMigrationHistory(
      files,
      new Map([["20261118040000_customer_create_edit.sql", { checksum: "already-applied" }]]),
      bootstrapReconciliation,
      { allowFreshBootstrap: true },
    ),
    /empty migration ledger/,
  );
});

test("accepts a bootstrap replacement after its exact forward migration is recorded", () => {
  const state = classifyMigrationHistory(
    [customerReplacement],
    new Map([[customerReplacement.filename, { checksum: customerReplacement.checksum }]]),
    bootstrapReconciliation,
  );

  assert.deepEqual(state.missing, []);
  assert.deepEqual(state.mismatched, []);
  assert.deepEqual(state.reconciled, [bootstrapEntry]);
});

test("rejects an unknown applied checksum for a bootstrap source", () => {
  const state = classifyMigrationHistory(
    [customerReplacement],
    new Map([[bootstrapSourceFilename, { checksum: "unknown-source-checksum" }]]),
    bootstrapReconciliation,
  );

  assert.deepEqual(state.missing, [bootstrapSourceFilename]);
  assert.deepEqual(state.reconciled, []);
});

test("rejects a changed bootstrap replacement migration", () => {
  assert.throws(
    () => classifyMigrationHistory(
      [{ ...customerReplacement, checksum: "changed-replacement-checksum" }],
      new Map(),
      bootstrapReconciliation,
      { allowFreshBootstrap: true },
    ),
    /unexpected replacement checksum/,
  );
});

test("fresh bootstrap opt-in requires the exact allowlisted Development scratch target", () => {
  const target = { database: "hope_erp_scratch", host: "scratch-db.example.invalid" };
  const env = {
    ALLOW_FRESH_BOOTSTRAP_REPLACEMENTS: "true",
    NODE_ENV: "development",
    SCRATCH_DATABASE_NAME: target.database,
    DEV_DATABASE_NAME: target.database,
  };

  assert.equal(
    freshBootstrapAllowed(new Map(), target, env, true),
    true,
  );
  assert.throws(
    () => freshBootstrapAllowed(new Map(), target, { ...env, DEV_DATABASE_NAME: "hope_erp_dev" }, true),
    /allowlisted Development scratch database/,
  );
  assert.throws(
    () => freshBootstrapAllowed(new Map(), target, env, false),
    /allowlisted Development scratch database/,
  );
});

test("baseline marker covers only migrations through its pinned cutoff", () => {
  const files = [
    { filename: "001_create_base.sql", checksum: "base" },
    { filename: baselineCutoff, checksum: "cutoff" },
    { filename: "20261210130000_s4_dba_03_report_views.sql", checksum: "s4" },
  ];
  const applied = new Map([
    [baselineMarkerFilename, { checksum: "baseline-checksum" }],
    ["20261210130000_s4_dba_03_report_views.sql", { checksum: "s4" }],
  ]);
  const state = baselineMigrationState(
    files,
    applied,
    baselineMarkerFilename,
    "baseline-checksum",
    baselineCutoff,
  );

  assert.deepEqual(state.coveredFiles, files.slice(0, 2));
  assert.deepEqual(state.files, files.slice(2));
  assert.equal(state.applied.has(baselineMarkerFilename), false);
  assert.equal(state.baseline.coversThrough, baselineCutoff);
});

test("baseline marker rejects checksum drift and mixed historical ledger records", () => {
  const files = [
    { filename: "001_create_base.sql", checksum: "base" },
    { filename: baselineCutoff, checksum: "cutoff" },
    { filename: "20261210130000_s4_dba_03_report_views.sql", checksum: "s4" },
  ];
  const markerOnly = new Map([
    [baselineMarkerFilename, { checksum: "baseline-checksum" }],
  ]);

  assert.throws(
    () => baselineMigrationState(
      files,
      markerOnly,
      baselineMarkerFilename,
      "changed-baseline",
      baselineCutoff,
    ),
    /does not match the repository snapshot/,
  );
  assert.throws(
    () => baselineMigrationState(
      files,
      new Map([
        ...markerOnly,
        ["001_create_base.sql", { checksum: "base" }],
      ]),
      baselineMarkerFilename,
      "baseline-checksum",
      baselineCutoff,
    ),
    /conflicts with historical migration record/,
  );
});

test("clean baseline bootstrap requires explicit opt-in and an exact Development scratch target", () => {
  const target = { database: "hope_erp_scratch", host: "scratch-db.example.invalid" };
  const env = {
    ALLOW_CLEAN_BASELINE_BOOTSTRAP: "true",
    NODE_ENV: "development",
    SCRATCH_DATABASE_NAME: target.database,
    DEV_DATABASE_NAME: target.database,
  };

  assert.equal(cleanBaselineBootstrapAllowed(target, env, true), undefined);
  assert.throws(
    () => cleanBaselineBootstrapAllowed(
      target,
      { ...env, ALLOW_CLEAN_BASELINE_BOOTSTRAP: "false" },
      true,
    ),
    /ALLOW_CLEAN_BASELINE_BOOTSTRAP=true/,
  );
  assert.throws(
    () => cleanBaselineBootstrapAllowed(
      target,
      { ...env, DEV_DATABASE_NAME: "hope_erp_dev" },
      true,
    ),
    /exact allowlisted Development scratch database/,
  );
  assert.throws(
    () => cleanBaselineBootstrapAllowed(target, env, false),
    /exact allowlisted Development scratch database/,
  );
});

test("accepts a recovered historical source on a clean database only at its recorded checksum", () => {
  const source = {
    filename: "20261202150000_dashboard_product_creation_count.sql",
    checksum: "a8cfbab4b3dd6cfab4ffa7ad144a0c7f3b30aca64244d69c7af28e4ebb9f8d2a",
  };
  const sourceRecovery = {
    entries: [{
      filename: source.filename,
      type: "source_recovered",
      recordedChecksum: source.checksum,
      reason: "Source restored and checksum verified.",
    }],
  };

  const state = classifyMigrationHistory(
    [source],
    new Map(),
    sourceRecovery,
  );

  assert.deepEqual(state.missing, []);
  assert.deepEqual(state.mismatched, []);
});

test("rejects a recovered historical source with changed SQL", () => {
  const source = {
    filename: "20261202150000_dashboard_product_creation_count.sql",
    checksum: "changed-source",
  };
  const sourceRecovery = {
    entries: [{
      filename: source.filename,
      type: "source_recovered",
      recordedChecksum: "a8cfbab4b3dd6cfab4ffa7ad144a0c7f3b30aca64244d69c7af28e4ebb9f8d2a",
      reason: "Source restored and checksum verified.",
    }],
  };

  assert.throws(
    () => classifyMigrationHistory([source], new Map(), sourceRecovery),
    /does not match the recorded checksum/,
  );
});

test("treats SHA-256 hex capitalization as the same checksum", () => {
  const file = {
    filename: "20261208001400_job_management.sql",
    checksum: "a6ead174ffe754478e54261ea0fb871f4348ff90854a072999615e1dafa77682",
  };
  const state = classifyMigrationHistory(
    [file],
    new Map([[file.filename, { checksum: file.checksum.toUpperCase() }]]),
    { entries: [] },
  );

  assert.deepEqual(state.missing, []);
  assert.deepEqual(state.mismatched, []);
  assert.deepEqual(state.reconciled, []);
  assert.equal(sameChecksum("not-a-sha256", "NOT-A-SHA256"), false);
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

test("allows only the explicitly documented duplicate migration number", (t) => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), "migration-duplicate-number-"));
  t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
  const approvedNames = [
    "20261208001700_employee_form.sql",
    "20261208001700_s3_dba_01_employee_current_views.sql",
  ];
  for (const name of approvedNames) fs.writeFileSync(path.join(directory, name), "SELECT 1;\n", "utf8");

  assert.deepEqual(
    migrationFiles(directory, { "20261208001700": approvedNames }).map((file) => file.filename),
    approvedNames,
  );
  assert.throws(() => migrationFiles(directory), /Duplicate SQL file number/);
  fs.writeFileSync(path.join(directory, "20261208001700_extra.sql"), "SELECT 2;\n", "utf8");
  assert.throws(
    () => migrationFiles(directory, { "20261208001700": approvedNames }),
    /does not match its exact filenames/,
  );
});

test("does not allow a source-unavailable migration to be silently skipped on a fresh database", () => {
  const state = classifyMigrationHistory(
    [customerReplacement, productReplacement, dashboardReplacement, displayCodesReplacement],
    new Map(),
    reconciliation,
  );

  assert.ok(state.missing.includes(sourceUnavailableFilename));
  assert.ok(state.missing.includes(dashboardSourceUnavailableFilename));
  assert.ok(state.missing.includes(displayCodesSourceUnavailableFilename));
});

test("requires every reconciled entry's forward replacement", () => {
  assert.throws(
    () => classifyMigrationHistory(
      [productFile, customerReplacement, dashboardReplacement, displayCodesReplacement],
      new Map(),
      reconciliation,
    ),
    /requires 20261204010000_product_soft_delete_replacement\.sql/,
  );
});
