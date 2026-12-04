import type { SupabaseClient } from "@supabase/supabase-js";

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
  currentPrices?: CustomerProductPrice[];
  status?: "Active" | "Inactive";
  stamp?: string;
};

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
      || unitPrice < 0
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
    .order("cust_no")
    .range(from, from + PAGE_SIZE - 1);
  if (status !== "All") rowsQuery = rowsQuery.eq("status", status);
  if (filter) rowsQuery = rowsQuery.or(filter);

  const countStatus = (value: "Active" | "Inactive") => {
    let query = client.from("customer").select("cust_no", { count: "exact", head: true }).eq("status", value);
    if (filter) query = query.or(filter);
    return query;
  };

  const [rows, active, inactive] = await Promise.all([
    rowsQuery.overrideTypes<Customer[], { merge: false }>(),
    isManager ? countStatus("Active") : Promise.resolve(null),
    isManager ? countStatus("Inactive") : Promise.resolve(null),
  ]);
  const error = rows.error ?? active?.error ?? inactive?.error;
  if (error || rows.count === null || (isManager && (active?.count == null || inactive?.count == null))) {
    console.error("Unable to load Customer Management.", {
      code: error?.code,
      message: error?.message ?? "Customer count was not returned.",
    });
    throw new Error("Unable to load customers.");
  }

  const customerNumbers = rows.data.map((customer) => customer.cust_no);
  const priceHistory = customerNumbers.length > 0
    ? await client
      .from("customer_product_pricehist")
      .select("cust_no,prod_code,eff_date,unit_price,status")
      .in("cust_no", customerNumbers)
      .overrideTypes<Record<string, unknown>[], { merge: false }>()
    : null;
  if (priceHistory?.error) {
    console.error("Unable to load Customer Product prices.", {
      code: priceHistory.error.code,
      message: priceHistory.error.message,
    });
    throw new Error("Unable to load customer prices.");
  }
  const currentPrices = getCurrentCustomerProductPrices(
    priceHistory?.data ?? [],
    customerNumbers,
    new Date().toISOString().slice(0, 10),
  );

  return {
    customers: rows.data.map((customer) => ({
      ...customer,
      currentPrices: currentPrices.get(customer.cust_no) ?? [],
    })),
    total: rows.count,
    pageSize: PAGE_SIZE,
    counts: isManager
      ? { Active: active!.count!, Inactive: inactive!.count!, All: active!.count! + inactive!.count! }
      : null,
  };
}
