import TopSalesReportScreen from "@/components/TopSalesReportScreen";

export default function TopProductsPage({
  searchParams,
}: {
  searchParams: Promise<{
    startDate?: string | string[];
    endDate?: string | string[];
    topN?: string | string[];
    status?: string | string[];
  }>;
}) {
  return <TopSalesReportScreen kind="products" searchParams={searchParams} />;
}
