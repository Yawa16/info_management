import type { SupabaseClient } from "@supabase/supabase-js";
import { formatAuditStamp, loadStampActorNames } from "../audit/stamps.ts";
import { loadHrDisplayCodes } from "./display-codes.ts";

export type DepartmentStatusFilter = "Active" | "Inactive" | "All";

export type Department = {
  dept_code: string;
  display_code: string;
  dept_name: string | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

type DepartmentRow = Omit<Department, "display_code"> & {
  deptcode: string;
  deptname: string | null;
  is_deleted?: boolean;
  stamp?: string;
};

const PAGE_SIZE = 50;

export function departmentListOptions(
  isManager: boolean,
  params: { q?: string | string[]; status?: string | string[]; page?: string | string[] },
) {
  const search = typeof params.q === "string" ? params.q.trim().slice(0, 100) : "";
  const status: DepartmentStatusFilter =
    isManager && (params.status === "Inactive" || params.status === "All")
      ? params.status
      : "Active";
  const parsedPage = typeof params.page === "string" ? Number(params.page) : 1;
  const page =
    Number.isSafeInteger(parsedPage) && parsedPage > 0 && parsedPage <= 100000
      ? parsedPage
      : 1;
  return { search, status, page };
}

function searchFilter(search: string) {
  const escaped = search.replace(/\\/g, "\\\\").replace(/[%_*]/g, "\\$&").replace(/"/g, '\\"');
  const pattern = `"%${escaped}%"`;
  return ["deptcode", "deptname"].map((column) => `${column}.ilike.${pattern}`).join(",");
}

export async function loadDepartments(
  client: SupabaseClient,
  isManager: boolean,
  options: ReturnType<typeof departmentListOptions>,
) {
  const { search, page } = options;
  const status = isManager ? options.status : "Active";
  const filter = search ? searchFilter(search) : null;
  const from = (page - 1) * PAGE_SIZE;
  let rowsQuery = client
    .from("department")
    .select(
      isManager ? "deptcode,deptname,is_deleted,stamp" : "deptcode,deptname",
      { count: "exact" },
    )
    .order("deptcode")
    .range(from, from + PAGE_SIZE - 1);
  if (status !== "All") rowsQuery = rowsQuery.eq("is_deleted", status === "Inactive");
  if (filter) rowsQuery = rowsQuery.or(filter);

  const countStatus = (value: "Active" | "Inactive") => {
    let query = client
      .from("department")
      .select("deptcode", { count: "exact", head: true })
      .eq("is_deleted", value === "Inactive");
    if (filter) query = query.or(filter);
    return query;
  };

  const [rows, active, inactive] = await Promise.all([
    rowsQuery.overrideTypes<DepartmentRow[], { merge: false }>(),
    isManager ? countStatus("Active") : Promise.resolve(null),
    isManager ? countStatus("Inactive") : Promise.resolve(null),
  ]);
  const error = rows.error ?? active?.error ?? inactive?.error;
  if (
    error ||
    rows.count === null ||
    (isManager && (active?.count == null || inactive?.count == null))
  ) {
    console.error("Unable to load Department Management.", {
      code: error?.code,
      message: error?.message ?? "Department count was not returned.",
    });
    throw new Error("Unable to load departments.");
  }

  const stampNames = isManager
    ? await loadStampActorNames(client, rows.data.map((department) => department.stamp), "Department")
    : new Map<string, string>();
  const displayCodes = await loadHrDisplayCodes(
    client,
    "department",
    rows.data.map((department) => department.deptcode),
  );
  return {
    departments: rows.data.map((row) => ({
      dept_code: row.deptcode,
      display_code: displayCodes.get(row.deptcode)!,
      dept_name: row.deptname,
      ...(isManager
        ? {
            status: row.is_deleted ? "Inactive" as const : "Active" as const,
            stamp: formatAuditStamp(row.stamp, stampNames),
          }
        : {}),
    })),
    total: rows.count,
    pageSize: PAGE_SIZE,
    counts: isManager
      ? {
          Active: active!.count!,
          Inactive: inactive!.count!,
          All: active!.count! + inactive!.count!,
        }
      : null,
  };
}
