import type { SupabaseClient } from "@supabase/supabase-js";
import { BASELINE_CUSTOMER_IDS } from "./baseline.js";

export type CustomerStatusFilter = "Active" | "Inactive" | "All";

export type Customer = {
  cust_no: string;
  cust_name: string | null;
  address: string | null;
  pay_terms: string | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

export function formatCustomerNumber(customerNumber: string) {
  const match = /^C-?(\d+)$/.exec(customerNumber);
  if (!match) return customerNumber;

  const number = Number(match[1]);
  return Number.isSafeInteger(number)
    ? `C-${String(number).padStart(3, "0")}`
    : customerNumber;
}

const PAGE_SIZE = 50;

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

function stampActor(stamp: string | undefined) {
  return stamp?.match(/^\S+\s+(\S+)\s+/)?.[1] ?? null;
}

function escapePostgrestValue(value: string) {
  return value
    .replace(/\\/g, "\\\\")
    .replace(/"/g, '\\"')
    .replace(/[%_*]/g, "\\$&");
}

async function loadStampActorNames(
  client: SupabaseClient,
  customers: Customer[],
) {
  const actors = [
    ...new Set(
      customers
        .map((customer) => stampActor(customer.stamp))
        .filter((actor): actor is string => actor !== null && actor.toLowerCase() !== "system"),
    ),
  ];
  if (actors.length === 0) return new Map<string, string>();

  const filters = actors.map((actor) => {
    if (/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(actor)) {
      return `id.eq.${actor}`;
    }
    const email = escapePostgrestValue(actor);
    return actor.includes("@")
      ? `email.eq."${email}"`
      : `email.ilike."${email}@%"`;
  });
  const { data, error } = await client
    .from("profiles")
    .select("id,first_name,email")
    .or(filters.join(","));

  if (error) {
    console.error("Unable to load Customer stamp actors.", {
      code: error.code,
      message: error.message,
    });
    throw new Error("Unable to load customer stamp actors.");
  }

  const names = new Map<string, string>();
  for (const profile of data ?? []) {
    const firstName = profile.first_name?.trim();
    if (!firstName) continue;
    names.set(profile.id.toLowerCase(), firstName);
    names.set(profile.email.toLowerCase(), firstName);
    names.set(profile.email.split("@")[0].toLowerCase(), firstName);
  }
  return names;
}

export function formatCustomerStamp(
  stamp: string | undefined,
  actorNames: Map<string, string>,
) {
  if (!stamp) return "—";
  const match = /^(\S+)\s+(\S+)\s+(.+)$/.exec(stamp);
  if (!match) return stamp;

  const [, action, actor, timestamp] = match;
  const displayName =
    actor.toLowerCase() === "system"
      ? "System"
      : actorNames.get(actor.toLowerCase()) ?? "Unknown account";
  return `${action} ${displayName} ${timestamp}`;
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
    .in("cust_no", BASELINE_CUSTOMER_IDS)
    .order("cust_no")
    .range(from, from + PAGE_SIZE - 1);
  if (status !== "All") rowsQuery = rowsQuery.eq("status", status);
  if (filter) rowsQuery = rowsQuery.or(filter);

  const countStatus = (value: "Active" | "Inactive") => {
    let query = client
      .from("customer")
      .select("cust_no", { count: "exact", head: true })
      .eq("status", value)
      .in("cust_no", BASELINE_CUSTOMER_IDS);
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

  const stampNames = isManager
    ? await loadStampActorNames(client, rows.data)
    : new Map<string, string>();

  return {
    customers: rows.data.map((customer) => ({
      ...customer,
      stamp: isManager ? formatCustomerStamp(customer.stamp, stampNames) : undefined,
    })),
    total: rows.count,
    pageSize: PAGE_SIZE,
    counts: isManager
      ? { Active: active!.count!, Inactive: inactive!.count!, All: active!.count! + inactive!.count! }
      : null,
  };
}
