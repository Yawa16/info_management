import Link from "next/link";
import { requireManager } from "@/lib/auth/permissions";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import {
  auditListOptions,
  isValidAuditDate,
  type AuditEntry,
} from "@/lib/audit/list";
import "./audit-log.css";

type SearchParams = {
  q?: string | string[];
  table?: string | string[];
  action?: string | string[];
  actor?: string | string[];
  from?: string | string[];
  to?: string | string[];
  page?: string | string[];
};

function auditUrl(options: ReturnType<typeof auditListOptions>) {
  const params = new URLSearchParams();
  if (options.search) params.set("q", options.search);
  if (options.tableName) params.set("table", options.tableName);
  if (options.action) params.set("action", options.action);
  if (options.actor) params.set("actor", options.actor);
  if (options.from) params.set("from", options.from);
  if (options.to) params.set("to", options.to);
  if (options.page > 1) params.set("page", String(options.page));
  const query = params.toString();
  return query ? `/audit-log?${query}` : "/audit-log";
}

function formatJson(value: Record<string, unknown> | null) {
  return value ? JSON.stringify(value, null, 2) : "—";
}

export default async function AuditLogPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const { user } = await requireManager(true);
  const options = auditListOptions(await searchParams);
  const invalidDate =
    !isValidAuditDate(options.from) ||
    !isValidAuditDate(options.to) ||
    (options.from && options.to && options.from > options.to);
  let entries: AuditEntry[] = [];
  let loadError = "";

  if (!invalidDate) {
    const from = options.from ? new Date(`${options.from}T00:00:00+08:00`).toISOString() : null;
    const to = options.to ? new Date(`${options.to}T23:59:59.999+08:00`).toISOString() : null;
    const { data, error } = await createSupabaseAdminClient().rpc("list_audit_log", {
      p_actor_id: user.id,
      p_search: options.search || null,
      p_table_name: options.tableName || null,
      p_action: options.action || null,
      p_actor: options.actor || null,
      p_from: from,
      p_to: to,
      p_limit: options.limit,
      p_offset: (options.page - 1) * options.limit,
    });
    if (error) {
      console.error("Unable to load audit log.", { code: error.code, message: error.message });
      loadError = "We could not load the Audit Log. Please refresh or contact support.";
    } else {
      entries = (data ?? []) as AuditEntry[];
    }
  }

  return (
    <main className="audit-log-page">
      <header className="audit-log-heading">
        <div>
          <p className="eyebrow">SUPERADMIN · READ ONLY</p>
          <h1>Audit Log</h1>
          <p>Review system changes and audit history.</p>
        </div>
      </header>

      <form className="audit-log-filters" method="get">
        <label>Search<input name="q" defaultValue={options.search} placeholder="Table, record, or actor" /></label>
        <label>Table<input name="table" defaultValue={options.tableName} placeholder="customer" /></label>
        <label>Actor<input name="actor" defaultValue={options.actor} placeholder="Actor name or ID" /></label>
        <label>Action
          <select name="action" defaultValue={options.action}>
            <option value="">All</option>
            <option value="CREATED">CREATED</option>
            <option value="EDITED">EDITED</option>
            <option value="DELETED">DELETED</option>
            <option value="RESTORED">RESTORED</option>
          </select>
        </label>
        <label>From<input name="from" type="date" defaultValue={options.from} /></label>
        <label>To<input name="to" type="date" defaultValue={options.to} /></label>
        <button type="submit">Filter</button>
      </form>

      {invalidDate && <p className="audit-log-error" role="alert">Enter a valid date range.</p>}
      {loadError && <p className="audit-log-error" role="alert">{loadError}</p>}

      <div className="audit-log-scroll">
        <table className="audit-log-table">
          <thead>
            <tr>
              <th>Time</th>
              <th>Table</th>
              <th>Record</th>
              <th>Action</th>
              <th>Actor</th>
              <th>Database user</th>
              <th>Old values</th>
              <th>New values</th>
            </tr>
          </thead>
          <tbody>
            {entries.map((entry) => (
              <tr key={entry.id}>
                <td>{new Date(entry.occurred_at).toLocaleString("en-PH")}</td>
                <td>{entry.table_name}</td>
                <td><code>{entry.record_key}</code></td>
                <td><span className={`audit-action audit-action-${entry.action.toLowerCase()}`}>{entry.action}</span></td>
                <td>{entry.app_user}</td>
                <td>{entry.db_user}</td>
                <td><pre>{formatJson(entry.old_values)}</pre></td>
                <td><pre>{formatJson(entry.new_values)}</pre></td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {entries.length === 0 && !invalidDate && !loadError && (
        <p className="audit-log-empty">No audit entries found.</p>
      )}
      <nav className="audit-log-pagination" aria-label="Audit log pages">
        {options.page > 1 && (
          <Link href={auditUrl({ ...options, page: options.page - 1 })}>Previous</Link>
        )}
        <span>Page {options.page}</span>
        {entries.length === options.limit && (
          <Link href={auditUrl({ ...options, page: options.page + 1 })}>Next</Link>
        )}
      </nav>
    </main>
  );
}
