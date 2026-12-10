import type { SupabaseClient } from "@supabase/supabase-js";

export type BalanceStatusFilter = "Active" | "Inactive" | "All";

export type TransactionBalance = {
  trans_no: string;
  sales_date: string | null;
  cust_no: string | null;
  customer_name: string | null;
  sale_total: number | string | null;
  paid_amount: number | string;
  balance: number | string | null;
  status?: "Active" | "Inactive";
  stamp?: string | null;
};

export type CustomerBalance = {
  cust_no: string;
  cust_name: string | null;
  active_transaction_count: number;
  active_total: number | string | null;
  active_paid_amount: number | string;
  active_balance: number | string | null;
  inactive_transaction_count?: number;
  inactive_total?: number | string | null;
  inactive_paid_amount?: number | string;
  inactive_balance?: number | string | null;
  status?: "Active" | "Inactive";
  stamp?: string | null;
};

const PAGE_SIZE = 50;

function parsePage(value: string | string[] | undefined) {
  const parsed = typeof value === "string" ? Number(value) : 1;
  return Number.isSafeInteger(parsed) && parsed > 0 && parsed <= 100000 ? parsed : 1;
}

export function balanceOptions(
  isManager: boolean,
  params: {
    status?: string | string[];
    page?: string | string[];
    customerPage?: string | string[];
  },
) {
  const status: BalanceStatusFilter =
    isManager && (params.status === "Inactive" || params.status === "All")
      ? params.status
      : "Active";
  return {
    status,
    page: parsePage(params.page),
    customerPage: parsePage(params.customerPage),
  };
}

export async function loadBalanceViews(
  client: SupabaseClient,
  isManager: boolean,
  options: ReturnType<typeof balanceOptions>,
) {
  const offset = (options.page - 1) * PAGE_SIZE;
  let transactionQuery = client
    .from("transaction_balance_management")
    .select(
      isManager
        ? "trans_no,sales_date,cust_no,customer_name,sale_total,paid_amount,balance,status,stamp"
        : "trans_no,sales_date,cust_no,customer_name,sale_total,paid_amount,balance",
      { count: "exact" },
    )
    .order("sales_date", { ascending: false })
    .order("trans_no", { ascending: false })
    .range(offset, offset + PAGE_SIZE - 1);
  if (options.status !== "All") transactionQuery = transactionQuery.eq("status", options.status);

  const countStatus = (status: "Active" | "Inactive") =>
    client
      .from("transaction_balance_management")
      .select("trans_no", { count: "exact", head: true })
      .eq("status", status);

  let customerQuery = client
    .from("customer_balance_management")
    .select(
      isManager
        ? "cust_no,cust_name,active_transaction_count,active_total,active_paid_amount,active_balance,inactive_transaction_count,inactive_total,inactive_paid_amount,inactive_balance,status,stamp"
        : "cust_no,cust_name,active_transaction_count,active_total,active_paid_amount,active_balance",
      { count: "exact" },
    )
    .order("cust_no")
    .range((options.customerPage - 1) * PAGE_SIZE, options.customerPage * PAGE_SIZE - 1);
  if (!isManager) customerQuery = customerQuery.eq("status", "Active");

  const [transactions, customers, active, inactive] = await Promise.all([
    transactionQuery.overrideTypes<TransactionBalance[], { merge: false }>(),
    customerQuery.overrideTypes<CustomerBalance[], { merge: false }>(),
    isManager ? countStatus("Active") : Promise.resolve(null),
    isManager ? countStatus("Inactive") : Promise.resolve(null),
  ]);
  const error = transactions.error ?? customers.error ?? active?.error ?? inactive?.error;
  if (
    error ||
    transactions.count === null ||
    customers.count === null ||
    (isManager && (active?.count == null || inactive?.count == null))
  ) {
    console.error("Unable to load sales balances.", {
      code: error?.code,
      message: error?.message ?? "Balance counts were not returned.",
    });
    throw new Error("Unable to load sales balances.");
  }

  return {
    transactions: transactions.data,
    transactionTotal: transactions.count,
    customers: customers.data,
    customerTotal: customers.count,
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

export function customerAggregateTotals(customer: CustomerBalance, isManager: boolean) {
  const activeTotal = customer.active_total === null ? null : Number(customer.active_total);
  const activePaid = Number(customer.active_paid_amount);
  const activeBalance = customer.active_balance === null ? null : Number(customer.active_balance);
  if (!isManager) return { total: activeTotal, paid: activePaid, balance: activeBalance };

  const inactiveTotal = customer.inactive_total === null ? null : Number(customer.inactive_total);
  const inactivePaid = Number(customer.inactive_paid_amount);
  const inactiveBalance = customer.inactive_balance === null ? null : Number(customer.inactive_balance);
  return {
    total:
      activeTotal === null || inactiveTotal === null
        ? null
        : Number((activeTotal + inactiveTotal).toFixed(2)),
    paid: Number((activePaid + inactivePaid).toFixed(2)),
    balance:
      activeBalance === null || inactiveBalance === null
        ? null
        : Number((activeBalance + inactiveBalance).toFixed(2)),
  };
}
