import TopSalesReportScreen from "@/components/TopSalesReportScreen";

export default function TopCustomersPage({
  searchParams,
}: {
  searchParams: Promise<{
    startDate?: string | string[];
    endDate?: string | string[];
    topN?: string | string[];
    status?: string | string[];
  }>;
}) {
  return <TopSalesReportScreen kind="customers" searchParams={searchParams} />;
}
