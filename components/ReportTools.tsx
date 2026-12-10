import Link from "next/link";
import ReportPrintButton from "@/components/ReportPrintButton";
import type { ReportStatusFilter } from "@/lib/reports/master";

export default function ReportTools({
  href,
  isManager,
  status,
}: {
  href: string;
  isManager: boolean;
  status: ReportStatusFilter;
}) {
  return (
    <div className="report-tools">
      {isManager && (
        <nav className="report-status-tabs" aria-label="Filter by record status">
          {(["Active", "Inactive", "All"] as const).map((value) => {
            const target = value === "Active" ? href : `${href}?status=${value}`;
            return (
              <Link
                aria-current={status === value ? "page" : undefined}
                className={status === value ? "is-current" : undefined}
                href={target}
                key={value}
              >
                {value}
              </Link>
            );
          })}
        </nav>
      )}
      <ReportPrintButton />
    </div>
  );
}
