import type { SupabaseClient } from "@supabase/supabase-js";
import { formatAuditStamp, loadStampActorNames } from "../audit/stamps.ts";
import { loadHrDisplayCodes } from "./display-codes.ts";

export type EmployeeStatusFilter = "Active" | "Inactive" | "All";

export type Employee = {
  emp_no: string;
  display_code: string;
  last_name: string | null;
  first_name: string | null;
  gender: string | null;
  birth_date: string | null;
  hire_date: string | null;
  sep_date: string | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

type EmployeeRow = Omit<Employee, "display_code">;

export type EmployeeFormOptions = {
  employeeNoMaxLength: number;
  firstNameMaxLength: number;
  lastNameMaxLength: number;
};

const PAGE_SIZE = 50;

export function employeeListOptions(
  isManager: boolean,
  params: { q?: string | string[]; status?: string | string[]; page?: string | string[] },
) {
  const search = typeof params.q === "string" ? params.q.trim().slice(0, 100) : "";
  const status: EmployeeStatusFilter =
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
  return ["emp_no", "last_name", "first_name", "gender"]
    .map((column) => `${column}.ilike.${pattern}`)
    .join(",");
}

export async function loadEmployees(
  client: SupabaseClient,
  isManager: boolean,
  options: ReturnType<typeof employeeListOptions>,
) {
  const status = isManager ? options.status : "Active";
  const filter = options.search ? searchFilter(options.search) : null;
  const from = (options.page - 1) * PAGE_SIZE;
  let rowsQuery = client
    .from("employee_management")
    .select(
      isManager
        ? "emp_no,last_name,first_name,gender,birth_date,hire_date,sep_date,status,stamp"
        : "emp_no,last_name,first_name,gender,birth_date,hire_date,sep_date",
      { count: "exact" },
    )
    .order("emp_no")
    .range(from, from + PAGE_SIZE - 1);
  if (status !== "All") rowsQuery = rowsQuery.eq("status", status);
  if (filter) rowsQuery = rowsQuery.or(filter);

  const countStatus = (value: "Active" | "Inactive") => {
    let query = client
      .from("employee_management")
      .select("emp_no", { count: "exact", head: true })
      .eq("status", value);
    if (filter) query = query.or(filter);
    return query;
  };

  const [rows, active, inactive] = await Promise.all([
    rowsQuery.overrideTypes<EmployeeRow[], { merge: false }>(),
    isManager ? countStatus("Active") : Promise.resolve(null),
    isManager ? countStatus("Inactive") : Promise.resolve(null),
  ]);
  const error = rows.error ?? active?.error ?? inactive?.error;
  if (error || rows.count === null || (isManager && (active?.count == null || inactive?.count == null))) {
    console.error("Unable to load Employee Management.", {
      code: error?.code,
      message: error?.message ?? "Employee count was not returned.",
    });
    throw new Error("Unable to load employees.");
  }

  const stampNames = isManager
    ? await loadStampActorNames(client, rows.data.map((employee) => employee.stamp), "Employee")
    : new Map<string, string>();
  const displayCodes = await loadHrDisplayCodes(
    client,
    "employee",
    rows.data.map((employee) => employee.emp_no),
  );
  return {
    employees: rows.data.map((employee) => ({
      ...employee,
      display_code: displayCodes.get(employee.emp_no)!,
      stamp: isManager ? formatAuditStamp(employee.stamp, stampNames) : undefined,
    })),
    total: rows.count,
    pageSize: PAGE_SIZE,
    counts: isManager
      ? { Active: active!.count!, Inactive: inactive!.count!, All: active!.count! + inactive!.count! }
      : null,
  };
}

export async function loadEmployeeFormOptions(client: SupabaseClient) {
  const { data, error } = await client
    .from("employee_form_config")
    .select("*")
    .single();
  if (error || !data) {
    console.error("Unable to load Employee form options.", {
      code: error?.code,
      message: error?.message ?? "Employee form configuration was not returned.",
    });
    throw new Error("Unable to load Employee form options.");
  }

  return {
    employeeNoMaxLength: data.emp_no_max_length,
    firstNameMaxLength: data.first_name_max_length,
    lastNameMaxLength: data.last_name_max_length,
  } satisfies EmployeeFormOptions;
}
