import type { SupabaseClient } from "@supabase/supabase-js";

export type SaleStatusFilter = "Active" | "Inactive" | "All";

export type Sale = {
  trans_no: string;
  sales_date: string | null;
  cust_no: string | null;
  customer_name: string | null;
  emp_no: string | null;
  employee_name: string | null;
  sale_total: number | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

const PAGE_SIZE = 50;

export function salesListOptions(
  isManager: boolean,
  params: { q?: string | string[]; status?: string | string[]; page?: string | string[] },
) {
  const search = typeof params.q === "string" ? params.q.trim().slice(0, 100) : "";
  const status: SaleStatusFilter =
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
  return ["trans_no", "sales_date", "customer_name", "employee_name"]
    .map((column) => `${column}.ilike.${pattern}`)
    .join(",");
}

export async function loadSales(
  client: SupabaseClient,
  isManager: boolean,
  options: ReturnType<typeof salesListOptions>,
) {
  const status = isManager ? options.status : "Active";
  const filter = options.search ? searchFilter(options.search) : null;
  const from = (options.page - 1) * PAGE_SIZE;
  let rowsQuery = client
    .from("sales_management")
    .select(
      isManager
        ? "trans_no,sales_date,cust_no,customer_name,emp_no,employee_name,sale_total,status,stamp"
        : "trans_no,sales_date,cust_no,customer_name,emp_no,employee_name,sale_total",
      { count: "exact" },
    )
    .order("sales_date", { ascending: false })
    .order("trans_no", { ascending: false })
    .range(from, from + PAGE_SIZE - 1);
  if (status !== "All") rowsQuery = rowsQuery.eq("status", status);
  if (filter) rowsQuery = rowsQuery.or(filter);

  const countStatus = (value: "Active" | "Inactive") => {
    let query = client
      .from("sales_management")
      .select("trans_no", { count: "exact", head: true })
      .eq("status", value);
    if (filter) query = query.or(filter);
    return query;
  };

  const [rows, active, inactive] = await Promise.all([
    rowsQuery.overrideTypes<Sale[], { merge: false }>(),
    isManager ? countStatus("Active") : Promise.resolve(null),
    isManager ? countStatus("Inactive") : Promise.resolve(null),
  ]);
  const error = rows.error ?? active?.error ?? inactive?.error;
  if (error || rows.count === null || (isManager && (active?.count == null || inactive?.count == null))) {
    console.error("Unable to load Sales.", {
      code: error?.code,
      message: error?.message ?? "Sales count was not returned.",
    });
    throw new Error("Unable to load Sales.");
  }

  return {
    sales: rows.data,
    total: rows.count,
    pageSize: PAGE_SIZE,
    counts: isManager
      ? { Active: active!.count!, Inactive: inactive!.count!, All: active!.count! + inactive!.count! }
      : null,
  };
}
