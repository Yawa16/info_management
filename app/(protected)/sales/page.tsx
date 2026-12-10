import Link from "next/link";
import SaleForm from "@/components/SaleForm";
import SaleStatusButton from "@/components/SaleStatusButton";
import ListSearch from "@/components/ListSearch";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule, isManagerRole } from "@/lib/auth/rights-check";
import { loadSales, salesListOptions, type SaleStatusFilter } from "@/lib/sales/list";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import "./sales.css";

type SearchParams = { q?: string | string[]; status?: string | string[]; page?: string | string[] };
type SaleCustomerOption = { cust_no: string; cust_name: string | null };
type SaleEmployeeOption = { emp_no: string; first_name: string | null; last_name: string | null };

function salesUrl(search: string, status: SaleStatusFilter, page?: number) {
  const params = new URLSearchParams();
  if (search) params.set("q", search);
  if (status !== "Active") params.set("status", status);
  if (page && page > 1) params.set("page", String(page));
  const query = params.toString();
  return query ? `/sales?${query}` : "/sales";
}

export default async function SalesPage({ searchParams }: { searchParams: Promise<SearchParams> }) {
  const { snapshot } = await requireRight("sales");
  const isManager = isManagerRole(snapshot.role);
  const canAdd = canAccessModule(snapshot, "sales", "sale_add");
  const canDelete = canAccessModule(snapshot, "sales", "sale_delete");
  const options = salesListOptions(isManager, await searchParams);
  let result;
  let customers: SaleCustomerOption[] = [];
  let employees: SaleEmployeeOption[] = [];

  try {
    const client = createSupabaseAdminClient();
    result = await loadSales(client, isManager, options);
    if (canAdd) {
      const [customerResult, employeeResult] = await Promise.all([
        client
          .from("customer")
          .select("cust_no,cust_name")
          .eq("status", "Active")
          .order("cust_no")
          .overrideTypes<SaleCustomerOption[], { merge: false }>(),
        client
          .from("employee_management")
          .select("emp_no,first_name,last_name")
          .eq("status", "Active")
          .order("emp_no")
          .overrideTypes<SaleEmployeeOption[], { merge: false }>(),
      ]);
      const error = customerResult.error ?? employeeResult.error;
      if (error || customerResult.data === null || employeeResult.data === null) {
        console.error("Unable to load options for a new sale.", {
          code: error?.code,
          message: error?.message ?? "Active customer or employee options were not returned.",
        });
        throw new Error("Unable to load active sale options.");
      }
      customers = customerResult.data;
      employees = employeeResult.data;
    }
  } catch (error) {
    console.error("Sales page failed to load.", error);
    return (
      <main className="container sales-page">
        <h1>Sales</h1>
        <p className="sales-error" role="alert">
          We could not load sales. Please try again or contact support.
        </p>
      </main>
    );
  }

  return (
    <main className="container sales-page">
      <header className="sales-heading">
        <div>
          <h1>Sales</h1>
          <p>Find sales and create new transactions.</p>
        </div>
        <div className="sales-heading-actions">
          {canAccessModule(snapshot, "sales") && <Link className="sales-add" href="/sales/balances">View Balances</Link>}
          {canAdd && <SaleForm customers={customers} employees={employees} />}
        </div>
      </header>
      <section className="sales-panel" aria-label="Sales list">
        <ListSearch search={options.search} label="Search sales" placeholder="Transaction, date, customer or employee" />
        {result.counts && (
          <nav className="sales-tabs" aria-label="Filter sales by status">
            {(["Active", "Inactive", "All"] as const).map((status) => (
              <Link
                key={status}
                href={salesUrl(options.search, status)}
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
            <thead>
              <tr>
                <th scope="col">Transaction No</th>
                <th scope="col">Payments</th>
                <th scope="col">Sale Date</th>
                <th scope="col">Customer</th>
                <th scope="col">Employee</th>
                <th scope="col">Total</th>
                {isManager && <><th scope="col">Status</th><th scope="col">Stamp</th></>}
                {(canDelete || isManager) && <th scope="col">Actions</th>}
              </tr>
            </thead>
            <tbody>
              {result.sales.map((sale) => (
                <tr key={sale.trans_no} className={sale.status === "Inactive" ? "sales-inactive" : undefined}>
                  <td>
                    <Link href={`/sales/${encodeURIComponent(sale.trans_no)}`}>{sale.trans_no}</Link>
                  </td>
                  <td><Link href={`/sales/${encodeURIComponent(sale.trans_no)}/payments`}>View Payments</Link></td>
                  <td>{sale.sales_date ?? "—"}</td>
                  <td>{sale.customer_name ? `${sale.cust_no ?? ""} ${sale.customer_name}`.trim() : sale.cust_no ?? "—"}</td>
                  <td>{sale.employee_name ? `${sale.emp_no ?? ""} ${sale.employee_name}`.trim() : sale.emp_no ?? "—"}</td>
                  <td>
                    {sale.sale_total === null
                      ? "Price unavailable"
                      : new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" }).format(Number(sale.sale_total))}
                  </td>
                  {isManager && (
                    <>
                      <td><span className={`sales-status-badge ${sale.status === "Active" ? "sales-status-active" : "sales-status-inactive"}`}>{sale.status}</span></td>
                      <td>{sale.stamp ?? "—"}</td>
                    </>
                  )}
                  {(canDelete || isManager) && (
                    <td>
                      {sale.status === "Inactive"
                        ? isManager && <SaleStatusButton transactionNumber={sale.trans_no} operation="restore" />
                        : canDelete && <SaleStatusButton transactionNumber={sale.trans_no} operation="delete" />}
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {result.sales.length === 0 && <p className="sales-empty">No sales found.</p>}
        <nav className="sales-pagination" aria-label="Sales pages">
          <span>{result.total} {result.total === 1 ? "sale" : "sales"}</span>
          {options.page > 1 && <Link href={salesUrl(options.search, options.status, options.page - 1)}>Previous</Link>}
          <span>Page {options.page}</span>
          {options.page * result.pageSize < result.total && <Link href={salesUrl(options.search, options.status, options.page + 1)}>Next</Link>}
        </nav>
      </section>
    </main>
  );
}
