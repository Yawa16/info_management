import Link from "next/link";
import ReportTools from "@/components/ReportTools";
import { requireRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { loadProductMasterList, reportStatusOptions } from "@/lib/reports/master";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

type SearchParams = { status?: string | string[] };

export default async function ProductMasterListPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const { snapshot } = await requireRight("reports", "product_master_list");
  const isManager = isManagerRole(snapshot.role);
  const options = reportStatusOptions(isManager, await searchParams);
  let result;
  try {
    result = await loadProductMasterList(
      createSupabaseAdminClient(),
      isManager,
      options.status,
    );
  } catch (error) {
    console.error("Product Master List page failed to load.", error);
    return (
      <main className="reports-page">
        <h1>Product Master List</h1>
        <p className="reports-error" role="alert">We could not load this report. Please try again or contact support.</p>
      </main>
    );
  }

  const currency = new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" });
  return (
    <main className="reports-page">
      <header className="reports-heading">
        <div>
          <p><Link className="reports-back" href="/reports">Back to Reports</Link></p>
          <h1>Product Master List</h1>
          <p>Latest active prices effective on or before today.</p>
        </div>
      </header>
      <section className="reports-panel" aria-label="Product Master List report">
        <ReportTools href="/reports/product-master-list" isManager={isManager} status={options.status} />
        <div className="reports-table-scroll">
          <table className="reports-table">
            <thead>
              <tr>
                <th scope="col">Product Code</th>
                <th scope="col">Description</th>
                <th scope="col">Unit</th>
                <th scope="col">Latest Active Price</th>
                <th scope="col">Effective Date</th>
                {isManager && <><th scope="col">Record Status</th><th scope="col">Stamp</th></>}
              </tr>
            </thead>
            <tbody>
              {result.products.map((product) => {
                const price = result.prices[product.prod_code];
                return (
                  <tr
                    className={product.status === "Inactive" ? "reports-inactive" : undefined}
                    key={product.prod_code}
                  >
                    <td>{product.prod_code}</td>
                    <td>{product.description ?? "—"}</td>
                    <td>{product.unit ?? "—"}</td>
                    <td>{price ? currency.format(price.unitPrice) : "—"}</td>
                    <td>{price?.effectiveDate ?? "—"}</td>
                    {isManager && (
                      <>
                        <td>{product.status}</td>
                        <td>{product.stamp}</td>
                      </>
                    )}
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
        {result.products.length === 0 && <p className="reports-empty">No products found.</p>}
      </section>
    </main>
  );
}
