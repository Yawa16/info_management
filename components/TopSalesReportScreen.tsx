import type { ReactNode } from "react";
import Link from "next/link";
import TopSalesReportFilters from "@/components/TopSalesReportFilters";
import { requireRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import {
  loadSalesReportData,
  parseSalesReportFilters,
  rankTopCustomers,
  rankTopProducts,
  rankTopSales,
} from "@/lib/reports/sales";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

type ReportKind = "customers" | "products" | "sales";
type SearchParams = {
  startDate?: string | string[];
  endDate?: string | string[];
  topN?: string | string[];
  status?: string | string[];
};

const REPORTS = {
  customers: {
    action: "top_customers",
    href: "/reports/top-customers",
    title: "Top Customers",
    subtitle: "Customers ranked by sales amount.",
  },
  products: {
    action: "top_products",
    href: "/reports/top-products",
    title: "Top Products",
    subtitle: "Products ranked by quantity sold, with calculated sales amount.",
  },
  sales: {
    action: "top_sales",
    href: "/reports/top-sales",
    title: "Top Sales",
    subtitle: "Individual transactions ranked by active sale-detail totals.",
  },
} as const;

function customerTable(rows: ReturnType<typeof rankTopCustomers>, currency: Intl.NumberFormat) {
  return (
    <table className="reports-table">
      <thead><tr><th>Rank</th><th>Customer No.</th><th>Customer</th><th>Sales Amount</th></tr></thead>
      <tbody>{rows.map((row, index) => (
        <tr key={row.cust_no}>
          <td>{index + 1}</td><td>{row.cust_no}</td><td>{row.customer_name ?? "—"}</td>
          <td>{currency.format(row.sales_amount)}</td>
        </tr>
      ))}</tbody>
    </table>
  );
}

function productTable(rows: ReturnType<typeof rankTopProducts>, currency: Intl.NumberFormat) {
  return (
    <table className="reports-table">
      <thead><tr><th>Rank</th><th>Product Code</th><th>Product</th><th>Quantity Sold</th><th>Sales Amount</th></tr></thead>
      <tbody>{rows.map((row, index) => (
        <tr key={row.prod_code}>
          <td>{index + 1}</td><td>{row.prod_code}</td><td>{row.product_description ?? "—"}</td>
          <td>{row.quantity_sold.toLocaleString("en-PH", { maximumFractionDigits: 2 })}</td>
          <td>{currency.format(row.sales_amount)}</td>
        </tr>
      ))}</tbody>
    </table>
  );
}

function salesTable(rows: ReturnType<typeof rankTopSales>, isManager: boolean, currency: Intl.NumberFormat) {
  return (
    <table className="reports-table">
      <thead>
        <tr>
          <th>Rank</th><th>Transaction No.</th><th>Sale Date</th><th>Customer</th><th>Employee</th><th>Calculated Total</th>
          {isManager && <><th>Record Status</th><th>Stamp</th></>}
        </tr>
      </thead>
      <tbody>{rows.map((row, index) => (
        <tr className={row.status === "Inactive" ? "reports-inactive" : undefined} key={row.trans_no}>
          <td>{index + 1}</td><td>{row.trans_no}</td><td>{row.sales_date}</td>
          <td>{row.customer_name ?? row.cust_no ?? "—"}</td>
          <td>{row.employee_name ?? row.emp_no ?? "—"}</td>
          <td>{currency.format(row.sales_amount)}</td>
          {isManager && <><td>{row.status}</td><td>{row.stamp}</td></>}
        </tr>
      ))}</tbody>
    </table>
  );
}

export default async function TopSalesReportScreen({
  kind,
  searchParams,
}: {
  kind: ReportKind;
  searchParams: Promise<SearchParams>;
}) {
  const report = REPORTS[kind];
  const { snapshot } = await requireRight("reports", report.action);
  const isManager = isManagerRole(snapshot.role);
  const parsed = parseSalesReportFilters(isManager, await searchParams);
  const values = parsed.formValues;
  let error = "error" in parsed ? parsed.error : "";
  let table: ReactNode = null;
  let rowCount = 0;
  const currency = new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" });

  if (parsed.filters) {
    const filters = parsed.filters;
    try {
      const data = await loadSalesReportData(createSupabaseAdminClient(), isManager, filters);
      if (kind === "customers") {
        const rows = rankTopCustomers(data, filters.topN);
        rowCount = rows.length;
        table = customerTable(rows, currency);
      } else if (kind === "products") {
        const rows = rankTopProducts(data, filters.topN);
        rowCount = rows.length;
        table = productTable(rows, currency);
      } else {
        const rows = rankTopSales(data, filters.topN);
        rowCount = rows.length;
        table = salesTable(rows, isManager, currency);
      }
    } catch (loadError) {
      console.error(`${report.title} report failed to load.`, loadError);
      error = "We could not load this report. Please try again or contact support.";
    }
  }

  return (
    <main className="reports-page">
      <header className="reports-heading">
        <div>
          <p><Link className="reports-back" href="/reports">Back to Reports</Link></p>
          <h1>{report.title}</h1>
          <p>{report.subtitle}</p>
        </div>
      </header>
      <section className="reports-panel" aria-label={`${report.title} report`}>
        <TopSalesReportFilters
          href={report.href}
          isManager={isManager}
          values={values}
        />
        {error && <p className="reports-error" role="alert">{error}</p>}
        {!error && (
          <>
            <p className="reports-description">
              {rowCount} result{rowCount === 1 ? "" : "s"} · {values.startDate} to {values.endDate} · Top {values.topN}
              {isManager && ` · Sale status: ${values.status}`}
            </p>
            <div className="reports-table-scroll">
              {table ?? <p className="reports-empty">No report rows found.</p>}
            </div>
          </>
        )}
      </section>
    </main>
  );
}
