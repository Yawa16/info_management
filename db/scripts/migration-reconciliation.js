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

function classifyMigrationHistory(files, applied, reconciliation) {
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
      && record.checksum === entry.recordedChecksum
    ) {
      reconciled.push(entry);
    } else {
      missing.push(filename);
    }
  }

  for (const entry of reconciliation.entries) {
    if (entry.type === "source_unavailable" && !applied.has(entry.filename)) {
      missing.push(entry.filename);
    }
  }

  return { missing, mismatched, reconciled };
}

module.exports = { classifyMigrationHistory, sameChecksum };
