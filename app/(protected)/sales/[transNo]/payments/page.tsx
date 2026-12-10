import Link from "next/link";
import SalePaymentForm from "@/components/SalePaymentForm";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule, isManagerRole } from "@/lib/auth/rights-check";
import { loadSalePayments, paymentOptions, type PaymentStatusFilter } from "@/lib/sales/payments";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

type Params = { transNo: string };
type SearchParams = { status?: string | string[] };

export default async function SalePaymentsPage({
  params,
  searchParams,
}: {
  params: Promise<Params>;
  searchParams: Promise<SearchParams>;
}) {
  const { snapshot } = await requireRight("sales");
  const { transNo } = await params;
  const transactionNumber = decodeURIComponent(transNo).toUpperCase();
  const isManager = isManagerRole(snapshot.role);
  const canRecord = canAccessModule(snapshot, "sales", "sale_add");
  const options = paymentOptions(isManager, await searchParams);

  if (!/^T-[0-9]{1,8}$/.test(transactionNumber)) {
    return (
      <main className="container sales-page">
        <h1>Payment History</h1>
        <p className="sales-error" role="alert">Invalid sale transaction.</p>
      </main>
    );
  }

  try {
    const client = createSupabaseAdminClient();
    const saleResultPromise = isManager
      ? client
          .from("sales_management")
          .select("trans_no,sales_date,customer_name,status")
          .eq("trans_no", transactionNumber)
          .maybeSingle()
      : client
          .from("sales_management")
          .select("trans_no,sales_date,customer_name")
          .eq("trans_no", transactionNumber)
          .eq("status", "Active")
          .maybeSingle();
    const [saleResult, paymentResult] = await Promise.all([
      saleResultPromise,
      loadSalePayments(client, transactionNumber, isManager, options),
    ]);
    if (saleResult.error || !saleResult.data) throw new Error("Unable to load sale.");
    const sale = saleResult.data;
    const saleIsActive = !("status" in sale) || sale.status !== "Inactive";
    const statusUrl = (status: PaymentStatusFilter) =>
      status === "Active"
        ? `/sales/${encodeURIComponent(transactionNumber)}/payments`
        : `/sales/${encodeURIComponent(transactionNumber)}/payments?status=${status}`;
    const currency = new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" });

    return (
      <main className="container sales-page">
        <header className="sales-heading">
          <div>
            <p><Link href="/sales">← Back to Sales</Link></p>
            <h1>Payment History — {sale.trans_no}</h1>
            <p>{sale.sales_date ?? "No sale date"} · {sale.customer_name ?? "Unknown customer"}</p>
          </div>
          {canRecord && saleIsActive && <SalePaymentForm transactionNumber={transactionNumber} />}
        </header>
        <section className="sales-panel" aria-label="Payment history">
          <p className="sales-success">
            Paid amount (active payments): {currency.format(paymentResult.paidAmount)}
          </p>
          {paymentResult.counts && (
            <nav className="sales-tabs" aria-label="Filter payments by status">
              {(["Active", "Inactive", "All"] as const).map((status) => (
                <Link
                  key={status}
                  href={statusUrl(status)}
                  aria-current={options.status === status ? "page" : undefined}
                  className={options.status === status ? "is-current" : undefined}
                >
                  {status} ({paymentResult.counts![status]})
                </Link>
              ))}
            </nav>
          )}
          <div className="user-table-scroll">
            <table className="user-management-table sales-table">
              <thead>
                <tr>
                  <th scope="col">Official Receipt No.</th>
                  <th scope="col">Payment Date</th>
                  <th scope="col">Amount</th>
                  {isManager && <><th scope="col">Status</th><th scope="col">Stamp</th></>}
                </tr>
              </thead>
              <tbody>
                {paymentResult.payments.map((payment) => (
                  <tr key={payment.or_no} className={payment.status === "Inactive" ? "sales-inactive" : undefined}>
                    <td>{payment.or_no}</td>
                    <td>{payment.pay_date ?? "—"}</td>
                    <td>{currency.format(Number(payment.amount))}</td>
                    {isManager && (
                      <>
                        <td><span className={`sales-status-badge ${payment.status === "Active" ? "sales-status-active" : "sales-status-inactive"}`}>{payment.status}</span></td>
                        <td>{payment.stamp ?? "—"}</td>
                      </>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {paymentResult.payments.length === 0 && <p className="sales-empty">No payments found for this sale.</p>}
        </section>
      </main>
    );
  } catch (error) {
    console.error("Payment History page failed to load.", error);
    return (
      <main className="container sales-page">
        <h1>Payment History</h1>
        <p className="sales-error" role="alert">We could not load payment history. Please try again or contact support.</p>
      </main>
    );
  }
}
