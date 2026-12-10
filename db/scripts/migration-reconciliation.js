function sameChecksum(left, right) {
  if (left === right) {
    return true;
  }
  return typeof left === "string"
    && typeof right === "string"
    && /^[a-f0-9]{64}$/i.test(left)
    && /^[a-f0-9]{64}$/i.test(right)
    && left.toLowerCase() === right.toLowerCase();
}

function freshBootstrapAllowed(applied, target, env, hostAllowed) {
  if (
    applied.size !== 0
    || env.ALLOW_FRESH_BOOTSTRAP_REPLACEMENTS !== "true"
  ) {
    return false;
  }

  if (
    env.NODE_ENV !== "development"
    || !target.database
    || !/scratch/i.test(target.database)
    || env.SCRATCH_DATABASE_NAME !== target.database
    || env.DEV_DATABASE_NAME !== target.database
    || !hostAllowed
  ) {
    throw new Error(
      "Fresh bootstrap replacements require an empty ledger on an allowlisted Development scratch database.",
    );
  }

  return true;
}

function baselineMigrationState(files, applied, markerFilename, checksum, coversThrough) {
  const marker = applied.get(markerFilename);
  if (!marker) {
    return {
      applied: new Map(applied),
      baseline: null,
      coveredFiles: [],
      files,
    };
  }
  if (!sameChecksum(marker.checksum, checksum)) {
    throw new Error(
      `Schema baseline ${markerFilename} has a checksum that does not match the repository snapshot.`,
    );
  }

  const cutoffIndex = files.findIndex((file) => file.filename === coversThrough);
  if (cutoffIndex < 0) {
    throw new Error(`Schema baseline cutoff migration ${coversThrough} is missing.`);
  }

  const coveredFiles = files.slice(0, cutoffIndex + 1);
  const coveredNames = new Set(coveredFiles.map((file) => file.filename));
  for (const filename of applied.keys()) {
    if (filename !== markerFilename && coveredNames.has(filename)) {
      throw new Error(
        `Schema baseline marker conflicts with historical migration record ${filename}.`,
      );
    }
  }

  const baselineApplied = new Map(applied);
  baselineApplied.delete(markerFilename);
  return {
    applied: baselineApplied,
    baseline: { checksum, coversThrough, markerFilename },
    coveredFiles,
    files: files.slice(cutoffIndex + 1),
  };
}

function cleanBaselineBootstrapAllowed(target, env, hostAllowed) {
  if (env.ALLOW_CLEAN_BASELINE_BOOTSTRAP !== "true") {
    throw new Error(
      "Clean baseline bootstrap requires ALLOW_CLEAN_BASELINE_BOOTSTRAP=true.",
    );
  }
  if (
    env.NODE_ENV !== "development"
    || !target.database
    || !/scratch/i.test(target.database)
    || env.SCRATCH_DATABASE_NAME !== target.database
    || env.DEV_DATABASE_NAME !== target.database
    || !hostAllowed
  ) {
    throw new Error(
      "Clean baseline bootstrap requires the exact allowlisted Development scratch database.",
    );
  }
}

function classifyMigrationHistory(
  files,
  applied,
  reconciliation,
  { allowFreshBootstrap = false } = {},
) {
  if (allowFreshBootstrap && applied.size !== 0) {
    throw new Error("Fresh bootstrap replacements require an empty migration ledger.");
  }

  const fileByName = new Map(files.map((file) => [file.filename, file]));
  const entryByName = new Map();
  for (const entry of reconciliation.entries) {
    if (entryByName.has(entry.filename)) {
      throw new Error(`Duplicate migration reconciliation entry: ${entry.filename}`);
    }
    if (entry.type === "line_ending_only") {
      entryByName.set(entry.filename, entry);
      continue;
    }

    if (entry.type === "source_recovered") {
      const source = fileByName.get(entry.filename);
      if (!source || source.checksum !== entry.recordedChecksum) {
        throw new Error(
          `Recovered migration source for ${entry.filename} does not match the recorded checksum.`,
        );
      }
      entryByName.set(entry.filename, entry);
      continue;
    }

    if (!["checksum_defect", "source_unavailable", "bootstrap_replacement"].includes(entry.type)) {
      throw new Error(`Unsupported migration reconciliation type: ${entry.type}.`);
    }

    const replacement = fileByName.get(entry.replacementMigration);
    if (!replacement) {
      throw new Error(
        `Migration reconciliation for ${entry.filename} requires ${entry.replacementMigration}.`,
      );
    }
    if (replacement.checksum !== entry.replacementChecksum) {
      throw new Error(
        `Migration reconciliation for ${entry.filename} has an unexpected replacement checksum.`,
      );
    }
    entryByName.set(entry.filename, entry);
  }

  const missing = [];
  const mismatched = [];
  const reconciled = [];

  for (const file of files) {
    const record = applied.get(file.filename);
    if (!record || sameChecksum(record.checksum, file.checksum)) {
      continue;
    }

    const entry = entryByName.get(file.filename);
    if (
      entry?.type === "line_ending_only"
      && record.checksum === entry.recordedChecksum
      && file.checksum === entry.sourceChecksum
      && file.crlfChecksum === entry.crlfChecksum
    ) {
      reconciled.push(entry);
    } else if (
      entry?.type === "checksum_defect"
      && record.checksum === entry.recordedChecksum
      && entry.sourceChecksums.includes(file.checksum)
    ) {
      reconciled.push(entry);
    } else {
      mismatched.push(file);
    }
  }

  for (const [filename, record] of applied) {
    if (fileByName.has(filename)) {
      continue;
    }

    const entry = entryByName.get(filename);
    if (
      entry?.type === "source_unavailable"
      || entry?.type === "bootstrap_replacement"
    ) {
      if (record.checksum === entry.recordedChecksum) {
        reconciled.push(entry);
      } else {
        missing.push(filename);
      }
    } else {
      missing.push(filename);
    }
  }

  for (const entry of reconciliation.entries) {
    if (entry.type === "source_unavailable" && !applied.has(entry.filename)) {
      missing.push(entry.filename);
    } else if (entry.type === "bootstrap_replacement" && !applied.has(entry.filename)) {
      const replacementRecord = applied.get(entry.replacementMigration);
      if (
        replacementRecord
        && sameChecksum(replacementRecord.checksum, entry.replacementChecksum)
      ) {
        reconciled.push(entry);
      } else if (allowFreshBootstrap) {
        reconciled.push(entry);
      } else {
        missing.push(entry.filename);
      }
    }
  }

  return { missing, mismatched, reconciled };
}

module.exports = {
  baselineMigrationState,
  classifyMigrationHistory,
  cleanBaselineBootstrapAllowed,
  freshBootstrapAllowed,
  sameChecksum,
};
