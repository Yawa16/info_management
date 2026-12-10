import Link from "next/link";
import SaleDetailForm from "@/components/SaleDetailForm";
import SaleDetailDeleteButton from "@/components/SaleDetailDeleteButton";
import SaleDetailRestoreButton from "@/components/SaleDetailRestoreButton";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule, isManagerRole } from "@/lib/auth/rights-check";
import { loadSaleDetails, saleDetailOptions, type SaleDetailStatusFilter } from "@/lib/sales/details";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

type Params = { transNo: string };
type SearchParams = { status?: string | string[] };

export default async function SaleDetailsPage({
  params,
  searchParams,
}: {
  params: Promise<Params>;
  searchParams: Promise<SearchParams>;
}) {
  const { snapshot } = await requireRight("sales", "sale_detail_view");
  const { transNo } = await params;
  const transactionNumber = decodeURIComponent(transNo).toUpperCase();
  const isManager = isManagerRole(snapshot.role);
  const canAdd = canAccessModule(snapshot, "sales", "sale_detail_add");
  const canEdit = canAccessModule(snapshot, "sales", "sale_detail_edit");
  const canDelete = canAccessModule(snapshot, "sales", "sale_detail_delete");
  const options = saleDetailOptions(isManager, await searchParams);

  try {
    const client = createSupabaseAdminClient();
    const saleResultPromise = isManager
      ? client
          .from("sales_management")
          .select("trans_no,sales_date,cust_no,customer_name,emp_no,employee_name,sale_total,status,stamp")
          .eq("trans_no", transactionNumber)
          .maybeSingle()
      : client
          .from("sales_management")
          .select("trans_no,sales_date,cust_no,customer_name,emp_no,employee_name,sale_total")
          .eq("trans_no", transactionNumber)
          .eq("status", "Active")
          .maybeSingle();

    const [saleResult, detailResult, productResult] = await Promise.all([
      saleResultPromise,
      loadSaleDetails(client, transactionNumber, isManager, options),
      canAdd
        ? client
            .from("product")
            .select("prod_code,description")
            .eq("status", "Active")
            .order("prod_code")
            .overrideTypes<Array<{ prod_code: string; description: string | null }>, { merge: false }>()
        : Promise.resolve({ data: [], error: null }),
    ]);
    if (saleResult.error || !saleResult.data) throw new Error("Unable to load sale header.");
    if (productResult.error) throw new Error("Unable to load products.");

    const sale = saleResult.data as {
      trans_no: string;
      sales_date: string | null;
      cust_no: string | null;
      customer_name: string | null;
      emp_no: string | null;
      employee_name: string | null;
      status?: "Active" | "Inactive";
      stamp?: string | null;
    };
    const saleActive = !isManager || sale.status === "Active";

    const detailUrl = (status: SaleDetailStatusFilter) =>
      status === "Active"
        ? `/sales/${encodeURIComponent(transactionNumber)}`
        : `/sales/${encodeURIComponent(transactionNumber)}?status=${status}`;

    return (
      <main className="container sales-page">
        <header className="sales-heading">
          <div>
            <p><Link href="/sales">← Back to Sales</Link></p>
            <h1>Sale Details — {sale.trans_no}</h1>
            <p>{sale.sales_date ?? "No sale date"} · {sale.customer_name ?? sale.cust_no ?? "Unknown customer"} · {sale.employee_name ?? sale.emp_no ?? "Unknown employee"}</p>
            <p><Link href={`/sales/${encodeURIComponent(transactionNumber)}/payments`}>View payment history</Link></p>
          </div>
          {isManager && <p>{sale.status} · {sale.stamp ?? "—"}</p>}
          {canAdd && saleActive && <SaleDetailForm transactionNumber={transactionNumber} products={productResult.data ?? []} />}
        </header>
        <section className="sales-panel" aria-label="Sale detail lines">
          {detailResult.counts && (
            <nav className="sales-tabs" aria-label="Filter sale detail lines">
              {(["Active", "Inactive", "All"] as const).map((status) => (
                <Link
                  key={status}
                  href={detailUrl(status)}
                  aria-current={options.status === status ? "page" : undefined}
                  className={options.status === status ? "is-current" : undefined}
                >
                  {status} ({detailResult.counts![status]})
                </Link>
              ))}
            </nav>
          )}
          <div className="user-table-scroll">
            <table className="user-management-table sales-table">
              <thead>
                <tr>
                  <th scope="col">Product</th>
                  <th scope="col">Quantity</th>
                  <th scope="col">Unit Price</th>
                  <th scope="col">Line Total</th>
                  {isManager && <><th scope="col">Status</th><th scope="col">Stamp</th></>}
                  {(canEdit || canDelete || isManager) && <th scope="col">Actions</th>}
                </tr>
              </thead>
              <tbody>
                {detailResult.lines.map((line) => (
                  <tr key={line.prod_code} className={line.status === "Inactive" ? "sales-inactive" : undefined}>
                    <td>{line.prod_code}{line.product_description ? ` — ${line.product_description}` : ""}</td>
                    <td>{Number(line.quantity).toLocaleString("en-PH", { maximumFractionDigits: 2 })}</td>
                    <td>{line.unit_price === null ? "Price unavailable" : new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" }).format(Number(line.unit_price))}</td>
                    <td>{line.line_total === null ? "Price unavailable" : new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" }).format(Number(line.line_total))}</td>
                    {isManager && (
                      <>
                        <td><span className={`sales-status-badge ${line.status === "Active" ? "sales-status-active" : "sales-status-inactive"}`}>{line.status}</span></td>
                        <td>{line.stamp ?? "—"}</td>
                      </>
                    )}
                    {(canEdit || canDelete || isManager) && (
                      <td>
                        {saleActive && canEdit && line.status !== "Inactive" && (
                          <SaleDetailForm
                            transactionNumber={transactionNumber}
                            products={productResult.data ?? []}
                            line={{ prod_code: line.prod_code, quantity: Number(line.quantity) }}
                          />
                        )}
                        {saleActive && canDelete && line.status !== "Inactive" && (
                          <SaleDetailDeleteButton transactionNumber={transactionNumber} productCode={line.prod_code} />
                        )}
                        {saleActive && isManager && line.status === "Inactive" && (
                          <SaleDetailRestoreButton transactionNumber={transactionNumber} productCode={line.prod_code} />
                        )}
                      </td>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {detailResult.lines.length === 0 && <p className="sales-empty">No sale detail lines found.</p>}
          <p className="sales-success">Sale Total: {new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" }).format(detailResult.saleTotal)}</p>
        </section>
      </main>
    );
  } catch (error) {
    console.error("Sale Details page failed to load.", error);
    return (
      <main className="container sales-page">
        <h1>Sale Details</h1>
        <p className="sales-error" role="alert">We could not load this sale. Please try again or contact support.</p>
      </main>
    );
  }
}
