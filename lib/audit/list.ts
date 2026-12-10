export type AuditAction = "CREATED" | "EDITED" | "DELETED" | "RESTORED";

export type AuditEntry = {
  id: number;
  table_name: string;
  record_key: string;
  action: AuditAction;
  app_user: string;
  db_user: string;
  occurred_at: string;
  old_values: Record<string, unknown> | null;
  new_values: Record<string, unknown> | null;
};

export type AuditListOptions = {
  search: string;
  tableName: string;
  action: "" | AuditAction;
  actor: string;
  from: string;
  to: string;
  page: number;
  limit: number;
};

export function auditListOptions(params: {
  q?: string | string[];
  table?: string | string[];
  action?: string | string[];
  actor?: string | string[];
  from?: string | string[];
  to?: string | string[];
  page?: string | string[];
}) {
  const stringValue = (value: string | string[] | undefined) =>
    typeof value === "string" ? value : "";
  const action = stringValue(params.action);
  const parsedPage = Number(stringValue(params.page) || "1");
  return {
    search: stringValue(params.q).trim().slice(0, 100),
    tableName: stringValue(params.table).trim().slice(0, 100),
    action: ["CREATED", "EDITED", "DELETED", "RESTORED"].includes(action)
      ? action as AuditAction
      : "" as const,
    actor: stringValue(params.actor).trim().slice(0, 100),
    from: stringValue(params.from).trim().slice(0, 30),
    to: stringValue(params.to).trim().slice(0, 30),
    page: Number.isSafeInteger(parsedPage) && parsedPage > 0 && parsedPage <= 100000
      ? parsedPage
      : 1,
    limit: 50,
  } satisfies AuditListOptions;
}

export function isValidAuditDate(value: string) {
  if (!value) return true;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
}
