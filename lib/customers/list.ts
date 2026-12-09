import type { SupabaseClient } from "@supabase/supabase-js";
import { formatAuditStamp, loadStampActorNames } from "../audit/stamps.ts";
import { BASELINE_CUSTOMER_IDS } from "./baseline.js";

export type CustomerStatusFilter = "Active" | "Inactive" | "All";

export type CustomerProductPrice = {
  prod_code: string;
  effectiveDate: string;
  unitPrice: number;
};

export type Customer = {
  cust_no: string;
  cust_name: string | null;
  address: string | null;
  pay_terms: string | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

export type CustomerCounts = {
  Active: number;
  Inactive: number;
  All: number;
};

export async function countCustomersByStatus(
  client: SupabaseClient,
  filter: string | null = null,
): Promise<CustomerCounts> {
  const countStatus = (status: "Active" | "Inactive") => {
    let query = client
      .from("customer")
      .select("cust_no", { count: "exact", head: true })
      .eq("status", status)
      .in("cust_no", BASELINE_CUSTOMER_IDS);
    if (filter) query = query.or(filter);
    return query;
  };

  const [active, inactive] = await Promise.all([
    countStatus("Active"),
    countStatus("Inactive"),
  ]);
  const error = active.error ?? inactive.error;
  if (error || active.count == null || inactive.count == null) {
    console.error("Unable to count Customer Management records.", {
      code: error?.code,
      message: error?.message ?? "Customer count was not returned.",
    });
    throw new Error("Unable to count customers.");
  }

  return {
    Active: active.count,
    Inactive: inactive.count,
    All: active.count + inactive.count,
  };
}

export function formatCustomerNumber(customerNumber: string) {
  const match = /^C-?(\d+)$/.exec(customerNumber);
  if (!match) return customerNumber;

  const number = Number(match[1]);
  return Number.isSafeInteger(number)
    ? `C-${String(number).padStart(3, "0")}`
    : customerNumber;
}

const PAGE_SIZE = 50;

export function getCurrentCustomerProductPrices(
  rows: Record<string, unknown>[] | null,
  customerNumbers: string[],
  asOfDate: string,
) {
  const allowedCustomers = new Set(customerNumbers);
  const currentByCustomer = new Map<string, Map<string, CustomerProductPrice>>();
  for (const row of rows ?? []) {
    const customerNumber = String(row.cust_no ?? "");
    const productCode = String(row.prod_code ?? "");
    if (!allowedCustomers.has(customerNumber) || !productCode) continue;
    if (row.is_deleted === true || row.status === "Inactive") continue;
    const effectiveDate = String(row.eff_date ?? "");
    const unitPrice = Number(row.unit_price);
    if (
      !/^\d{4}-\d{2}-\d{2}$/.test(effectiveDate)
      || effectiveDate > asOfDate
      || !Number.isFinite(unitPrice)
      || unitPrice <= 0
    ) continue;

    let customerPrices = currentByCustomer.get(customerNumber);
    if (!customerPrices) {
      customerPrices = new Map<string, CustomerProductPrice>();
      currentByCustomer.set(customerNumber, customerPrices);
    }
    const current = customerPrices.get(productCode);
    if (!current || effectiveDate > current.effectiveDate) {
      customerPrices.set(productCode, { prod_code: productCode, effectiveDate, unitPrice });
    }
  }

  return new Map(
    [...currentByCustomer].map(([customerNumber, prices]) => [
      customerNumber,
      [...prices.values()].sort((left, right) => left.prod_code.localeCompare(right.prod_code)),
    ]),
  );
}

export function customerListOptions(
  isManager: boolean,
  params: { q?: string | string[]; status?: string | string[]; page?: string | string[] },
) {
  const search = typeof params.q === "string" ? params.q.trim().slice(0, 100) : "";
  const status: CustomerStatusFilter =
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
  // Quote PostgREST filter values and escape SQL LIKE wildcards in user input.
  const escaped = search.replace(/\\/g, "\\\\").replace(/[%_*]/g, "\\$&").replace(/"/g, '\\"');
  const pattern = `"%${escaped}%"`;
  return ["cust_no", "cust_name", "address", "pay_terms"]
    .map((column) => `${column}.ilike.${pattern}`)
    .join(",");
}

export { formatAuditStamp as formatCustomerStamp };

export async function loadCustomers(
  client: SupabaseClient,
  isManager: boolean,
  options: ReturnType<typeof customerListOptions>,
) {
  const { search, page } = options;
  // Do not trust a caller to have normalized the status.
  const status = isManager ? options.status : "Active";
  const filter = search ? searchFilter(search) : null;
  const from = (page - 1) * PAGE_SIZE;
  let rowsQuery = client
    .from("customer")
    .select(
      isManager
        ? "cust_no,cust_name,address,pay_terms,status,stamp"
        : "cust_no,cust_name,address,pay_terms",
      { count: "exact" },
    )
    .in("cust_no", BASELINE_CUSTOMER_IDS)
    .order("cust_no")
    .range(from, from + PAGE_SIZE - 1);
  if (status !== "All") rowsQuery = rowsQuery.eq("status", status);
  if (filter) rowsQuery = rowsQuery.or(filter);

  const [rows, counts] = await Promise.all([
    rowsQuery.overrideTypes<Customer[], { merge: false }>(),
    isManager ? countCustomersByStatus(client, filter) : Promise.resolve(null),
  ]);
  if (rows.error || rows.count === null) {
    console.error("Unable to load Customer Management.", {
      code: rows.error?.code,
      message: rows.error?.message ?? "Customer count was not returned.",
    });
    throw new Error("Unable to load customers.");
  }

  const stampNames = isManager
    ? await loadStampActorNames(client, rows.data.map((customer) => customer.stamp), "Customer")
    : new Map<string, string>();
  return {
    customers: rows.data.map((customer) => ({
      ...customer,
      stamp: isManager ? formatAuditStamp(customer.stamp, stampNames) : undefined,
    })),
    total: rows.count,
    pageSize: PAGE_SIZE,
    counts,
  };
}
