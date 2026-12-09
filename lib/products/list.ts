import type { SupabaseClient } from "@supabase/supabase-js";
import { formatAuditStamp, loadStampActorNames } from "../audit/stamps.ts";

export { formatProductCode, formatProductPrice } from "./format.ts";

export type ProductStatusFilter = "Active" | "Inactive" | "All";

export type Product = {
  prod_code: string;
  description: string | null;
  unit: string | null;
  current_price: number | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

export type ProductPrice = {
  effectiveDate: string;
  unitPrice: number;
  status: "Active" | "Inactive";
  stamp: string;
};

export type CurrentProductPrice = Pick<ProductPrice, "effectiveDate" | "unitPrice">;
export type ProductPriceStatusFilter = "Active" | "Inactive" | "All";

export function getProductPriceHistory(
  rows: Record<string, unknown>[] | null,
  productCodes: string[],
  stampNames: ReadonlyMap<string, string> = new Map(),
) {
  const allowedProducts = new Set(productCodes);
  const prices: Record<string, ProductPrice[]> = {};
  for (const row of rows ?? []) {
    const productCode = String(row.prod_code ?? row.prodcode ?? "");
    if (!allowedProducts.has(productCode)) continue;
    const effectiveDate = String(row.eff_date ?? row.effdate ?? "");
    const unitPrice = Number(row.unit_price ?? row.unitprice);
    if (
      !/^\d{4}-\d{2}-\d{2}$/.test(effectiveDate)
      || !Number.isFinite(unitPrice)
      || unitPrice < 0
    ) continue;
    (prices[productCode] ??= []).push({
      effectiveDate,
      unitPrice,
      status: row.is_deleted === true || row.status === "Inactive" ? "Inactive" : "Active",
      stamp: formatAuditStamp(
        typeof row.stamp === "string" ? row.stamp : undefined,
        stampNames,
      ),
    });
  }
  for (const productPrices of Object.values(prices)) {
    productPrices.sort((left, right) => right.effectiveDate.localeCompare(left.effectiveDate));
  }
  return prices;
}

export function getProductPricesByStatus(
  prices: ProductPrice[],
  status: ProductPriceStatusFilter,
) {
  return status === "All" ? prices : prices.filter((price) => price.status === status);
}

export function getCurrentProductPrices(
  rows: Record<string, unknown>[] | null,
  productCodes: string[],
  asOfDate: string,
) {
  const history = getProductPriceHistory(rows, productCodes);
  const currentPrices: Record<string, CurrentProductPrice> = {};
  for (const [productCode, prices] of Object.entries(history)) {
    const current = prices.find(
      (price) => price.status === "Active"
        && price.effectiveDate <= asOfDate
        && price.unitPrice > 0,
    );
    if (current) {
      currentPrices[productCode] = {
        effectiveDate: current.effectiveDate,
        unitPrice: current.unitPrice,
      };
    }
  }
  return currentPrices;
}

const PAGE_SIZE = 50;
const SEARCH_COLUMNS = ["prod_code", "description", "unit"];

export function productListOptions(
  isManager: boolean,
  params: { q?: string | string[]; status?: string | string[]; page?: string | string[] },
) {
  const search = typeof params.q === "string" ? params.q.trim().slice(0, 100) : "";
  const status: ProductStatusFilter =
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
  return SEARCH_COLUMNS.map((column) => `${column}.ilike.${pattern}`).join(",");
}

export async function loadProducts(
  client: SupabaseClient,
  isManager: boolean,
  options: ReturnType<typeof productListOptions>,
) {
  const { search, page } = options;
  // Do not trust a caller to have normalized the status.
  const status = isManager ? options.status : "Active";
  const filter = search ? searchFilter(search) : null;
  const from = (page - 1) * PAGE_SIZE;
  let rowsQuery = client
    .from("product")
    .select(
      isManager ? "prod_code,description,unit,status,stamp" : "prod_code,description,unit",
      { count: "exact" },
    )
    .order("prod_code")
    .range(from, from + PAGE_SIZE - 1);
  if (status !== "All") rowsQuery = rowsQuery.eq("status", status);
  if (filter) rowsQuery = rowsQuery.or(filter);

  const countStatus = (value: "Active" | "Inactive") => {
    let query = client.from("product").select("prod_code", { count: "exact", head: true }).eq("status", value);
    if (filter) query = query.or(filter);
    return query;
  };

  const [rows, active, inactive] = await Promise.all([
    rowsQuery.overrideTypes<Product[], { merge: false }>(),
    isManager ? countStatus("Active") : Promise.resolve(null),
    isManager ? countStatus("Inactive") : Promise.resolve(null),
  ]);
  const error = rows.error ?? active?.error ?? inactive?.error;
  if (error || rows.count === null || (isManager && (active?.count == null || inactive?.count == null))) {
    console.error("Unable to load Product Management.", {
      code: error?.code,
      message: error?.message ?? "Product count was not returned.",
    });
    throw new Error("Unable to load products.");
  }

  const productCodes = rows.data.map((product) => product.prod_code);
  const today = new Date().toISOString().slice(0, 10);
  const priceRows = productCodes.length
    ? await client
        .from("pricehist")
        .select("prodcode,effdate,unitprice,status,stamp,is_deleted")
        .in("prodcode", productCodes)
        .order("effdate", { ascending: false })
        .overrideTypes<Record<string, unknown>[], { merge: false }>()
    : { data: [], error: null };
  if (priceRows.error) {
    console.error("Unable to load Product Management prices.", {
      code: priceRows.error.code,
      message: priceRows.error.message,
    });
    throw new Error("Unable to load products.");
  }

  const stampNames = await loadStampActorNames(
    client,
    [
      ...(isManager ? rows.data.map((product) => product.stamp) : []),
      ...priceRows.data.map((price) => typeof price.stamp === "string" ? price.stamp : undefined),
    ],
    "Product",
  );
  const prices = getCurrentProductPrices(priceRows.data, productCodes, today);
  const priceHistory = getProductPriceHistory(priceRows.data, productCodes, stampNames);

  return {
    products: rows.data.map((product) => ({
      ...product,
      current_price: prices[product.prod_code]?.unitPrice ?? null,
      stamp: isManager ? formatAuditStamp(product.stamp, stampNames) : undefined,
    })),
    prices,
    priceHistory,
    total: rows.count,
    pageSize: PAGE_SIZE,
    counts: isManager
      ? { Active: active!.count!, Inactive: inactive!.count!, All: active!.count! + inactive!.count! }
      : null,
  };
}
