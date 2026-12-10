import ReportPrintButton from "@/components/ReportPrintButton";
import type { SalesReportFormValues } from "@/lib/reports/sales";

export default function TopSalesReportFilters({
  href,
  isManager,
  values,
}: {
  href: string;
  isManager: boolean;
  values: SalesReportFormValues;
}) {
  return (
    <form action={href} className="sales-report-filter-form" method="get">
      <label>
        Start date
        <input defaultValue={values.startDate} name="startDate" required type="date" />
      </label>
      <label>
        End date
        <input defaultValue={values.endDate} name="endDate" required type="date" />
      </label>
      <label>
        Top N (1–100)
        <input defaultValue={values.topN} max="100" min="1" name="topN" required type="number" />
      </label>
      {isManager && (
        <label>
          Sale record status
          <select name="status" defaultValue={values.status}>
            <option>Active</option>
            <option>Inactive</option>
            <option>All</option>
          </select>
        </label>
      )}
      <button className="report-print-button" type="submit">Run Report</button>
      <ReportPrintButton />
    </form>
  );
}
