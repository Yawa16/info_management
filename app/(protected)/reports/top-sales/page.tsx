import TopSalesReportScreen from "@/components/TopSalesReportScreen";

export default function TopSalesPage({
  searchParams,
}: {
  searchParams: Promise<{
    startDate?: string | string[];
    endDate?: string | string[];
    topN?: string | string[];
    status?: string | string[];
  }>;
}) {
  return <TopSalesReportScreen kind="sales" searchParams={searchParams} />;
}
