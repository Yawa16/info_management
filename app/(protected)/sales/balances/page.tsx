import Link from "next/link";
import { requireRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import {
  balanceOptions,
  customerAggregateTotals,
  loadBalanceViews,
  type BalanceStatusFilter,
} from "@/lib/sales/balances";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

type SearchParams = {
  status?: string | string[];
  page?: string | string[];
  customerPage?: string | string[];
};

function balancesUrl(
  status: BalanceStatusFilter,
  page: number,
  customerPage: number,
) {
  const params = new URLSearchParams();
  if (status !== "Active") params.set("status", status);
  if (page > 1) params.set("page", String(page));
  if (customerPage > 1) params.set("customerPage", String(customerPage));
  const query = params.toString();
  return query ? `/sales/balances?${query}` : "/sales/balances";
}

function currency(value: number | string | null) {
  if (value === null || !Number.isFinite(Number(value))) return "Unavailable";
  return new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" }).format(Number(value));
}

export default async function SalesBalancesPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const { snapshot } = await requireRight("sales");
  const isManager = isManagerRole(snapshot.role);
  const options = balanceOptions(isManager, await searchParams);

  try {
    const result = await loadBalanceViews(createSupabaseAdminClient(), isManager, options);
    const statusUrl = (status: BalanceStatusFilter) =>
      balancesUrl(status, 1, options.customerPage);

    return (
      <main className="container sales-page">
        <header className="sales-heading">
          <div>
            <p><Link href="/sales">← Back to Sales</Link></p>
            <h1>Transaction and Customer Balances</h1>
            <p>Transaction balances are total minus active payments. Customer balances aggregate transaction balances.</p>
          </div>
        </header>

        <section className="sales-panel" aria-label="Transaction balances">
          <h2>Per Transaction</h2>
          {result.counts && (
            <nav className="sales-tabs" aria-label="Filter transactions by status">
              {(["Active", "Inactive", "All"] as const).map((status) => (
                <Link
                  key={status}
                  href={statusUrl(status)}
                  aria-current={options.status === status ? "page" : undefined}
                  className={options.status === status ? "is-current" : undefined}
                >
                  {status} ({result.counts![status]})
                </Link>
              ))}
            </nav>
          )}
          <div className="user-table-scroll">
            <table className="user-management-table sales-table">
              <thead><tr>
                <th>Transaction</th><th>Date</th><th>Customer</th><th>Total</th><th>Paid</th><th>Balance</th>
                {isManager && <><th>Status</th><th>Stamp</th></>}
              </tr></thead>
              <tbody>{result.transactions.map((row) => (
                <tr key={row.trans_no} className={row.status === "Inactive" ? "sales-inactive" : undefined}>
                  <td>{row.trans_no}</td><td>{row.sales_date ?? "—"}</td>
                  <td>{row.customer_name ?? row.cust_no ?? "—"}</td>
                  <td>{currency(row.sale_total)}</td><td>{currency(row.paid_amount)}</td>
                  <td>{currency(row.balance)}</td>
                  {isManager && <><td>{row.status}</td><td>{row.stamp ?? "—"}</td></>}
                </tr>
              ))}</tbody>
            </table>
          </div>
          {result.transactions.length === 0 && <p className="sales-empty">No transactions found.</p>}
          <nav className="sales-pagination" aria-label="Transaction balance pages">
            <span>{result.transactionTotal} transactions · page {options.page}</span>
            {options.page > 1 && <Link href={balancesUrl(options.status, options.page - 1, options.customerPage)}>Previous</Link>}
            {options.page * result.pageSize < result.transactionTotal && <Link href={balancesUrl(options.status, options.page + 1, options.customerPage)}>Next</Link>}
          </nav>
        </section>

        <section className="sales-panel" aria-label="Customer balances">
          <h2>Per Customer</h2>
          <p>Customer totals include active transactions; Admins and Superadmins also see inactive transactions in their aggregate.</p>
          <div className="user-table-scroll">
            <table className="user-management-table sales-table">
              <thead><tr>
                <th>Customer No.</th><th>Customer</th><th>Transactions</th><th>Sales Total</th><th>Paid</th><th>Balance</th>
                {isManager && <><th>Status</th><th>Stamp</th></>}
              </tr></thead>
              <tbody>{result.customers.map((customer) => {
                const totals = customerAggregateTotals(customer, isManager);
                const transactions = customer.active_transaction_count +
                  (isManager ? customer.inactive_transaction_count ?? 0 : 0);
                return (
                  <tr key={customer.cust_no} className={customer.status === "Inactive" ? "sales-inactive" : undefined}>
                    <td>{customer.cust_no}</td><td>{customer.cust_name ?? "—"}</td><td>{transactions}</td>
                    <td>{currency(totals.total)}</td><td>{currency(totals.paid)}</td><td>{currency(totals.balance)}</td>
                    {isManager && <><td>{customer.status}</td><td>{customer.stamp ?? "—"}</td></>}
                  </tr>
                );
              })}</tbody>
            </table>
          </div>
          {result.customers.length === 0 && <p className="sales-empty">No customer balances found.</p>}
          <nav className="sales-pagination" aria-label="Customer balance pages">
            <span>{result.customerTotal} customers · page {options.customerPage}</span>
            {options.customerPage > 1 && <Link href={balancesUrl(options.status, options.page, options.customerPage - 1)}>Previous</Link>}
            {options.customerPage * result.pageSize < result.customerTotal && <Link href={balancesUrl(options.status, options.page, options.customerPage + 1)}>Next</Link>}
          </nav>
        </section>
      </main>
    );
  } catch (error) {
    console.error("Sales balances page failed to load.", error);
    return (
      <main className="container sales-page">
        <h1>Transaction and Customer Balances</h1>
        <p className="sales-error" role="alert">We could not load balances. Please try again or contact support.</p>
      </main>
    );
  }
}
