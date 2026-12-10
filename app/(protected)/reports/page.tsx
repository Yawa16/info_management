import Link from "next/link";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule } from "@/lib/auth/rights-check";

const reports = [
  {
    action: "product_master_list",
    href: "/reports/product-master-list",
    title: "Product Master List",
    description: "Active products and their latest applicable active prices.",
  },
  {
    action: "active_employees",
    href: "/reports/active-employees",
    title: "Active Employees",
    description: "Employees who have not separated from the company.",
  },
  {
    action: "all_employees",
    href: "/reports/all-employees",
    title: "All Employees",
    description: "All employees, including separated employees.",
  },
  {
    action: "top_customers",
    href: "/reports/top-customers",
    title: "Top Customers",
    description: "Customers ranked by sales amount in a date range.",
  },
  {
    action: "top_products",
    href: "/reports/top-products",
    title: "Top Products",
    description: "Products ranked by quantity and sales amount.",
  },
  {
    action: "employee_job_history",
    href: "/reports/employee-job-history",
    title: "Employee Job History",
    description: "Employee assignments ordered by effective date, with salary restricted by HR permission.",
  },
  {
    action: "top_sales",
    href: "/reports/top-sales",
    title: "Top Sales",
    description: "Individual sales ranked by calculated active detail totals.",
  },
] as const;

export default async function ReportsPage() {
  const { snapshot } = await requireRight("reports");
  const availableReports = reports.filter((report) =>
    canAccessModule(snapshot, "reports", report.action),
  );

  return (
    <main className="reports-page">
      <header className="reports-heading">
        <div>
          <h1>Reports</h1>
          <p>Read-only reports available to your account.</p>
        </div>
        <Link className="reports-back" href="/dashboard">Back to Dashboard</Link>
      </header>
      <section className="reports-panel" aria-label="Available reports">
        <div className="reports-list">
          {availableReports.map((report) => (
            <Link className="reports-card" href={report.href} key={report.action}>
              <strong>{report.title}</strong>
              <span className="reports-description">{report.description}</span>
            </Link>
          ))}
        </div>
      </section>
    </main>
  );
}
