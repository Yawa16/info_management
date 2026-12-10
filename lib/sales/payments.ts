import type { SupabaseClient } from "@supabase/supabase-js";

export type PaymentStatusFilter = "Active" | "Inactive" | "All";

export type SalePayment = {
  or_no: string;
  trans_no: string;
  pay_date: string | null;
  amount: number;
  status?: "Active" | "Inactive";
  stamp?: string;
};

export function paymentOptions(isManager: boolean, params: { status?: string | string[] }) {
  const status: PaymentStatusFilter =
    isManager && (params.status === "Inactive" || params.status === "All")
      ? params.status
      : "Active";
  return { status };
}

export function validatePaymentForm(formData: FormData) {
  const transNo = String(formData.get("transNo") ?? "").trim().toUpperCase();
  const receiptNumber = String(formData.get("receiptNumber") ?? "").trim();
  const paymentDate = String(formData.get("paymentDate") ?? "").trim();
  const amountText = String(formData.get("amount") ?? "").trim();

  if (!/^T-[0-9]{1,8}$/.test(transNo)) {
    return { error: "Choose a valid sale transaction." } as const;
  }
  if (!/^[A-Za-z0-9][A-Za-z0-9/_-]{0,9}$/.test(receiptNumber)) {
    return { error: "Enter a valid official receipt number (up to 10 characters)." } as const;
  }
  if (!/^\d{4}-\d{2}-\d{2}$/.test(paymentDate)) {
    return { error: "Enter a valid payment date." } as const;
  }
  const parsedDate = new Date(`${paymentDate}T00:00:00Z`);
  if (Number.isNaN(parsedDate.getTime()) || parsedDate.toISOString().slice(0, 10) !== paymentDate) {
    return { error: "Enter a valid payment date." } as const;
  }
  if (!/^(?:0|[1-9]\d*)(?:\.\d{1,2})?$/.test(amountText)) {
    return { error: "Enter a positive amount with up to two decimal places." } as const;
  }
  const amount = Number(amountText);
  if (!Number.isFinite(amount) || amount <= 0 || amount > 99999999.99) {
    return { error: "Payment amount must be between 0.01 and 99,999,999.99." } as const;
  }
  return { values: { transNo, receiptNumber, paymentDate, amount } } as const;
}

export async function loadSalePayments(
  client: SupabaseClient,
  transactionNumber: string,
  isManager: boolean,
  options: ReturnType<typeof paymentOptions>,
) {
  const status = isManager ? options.status : "Active";
  let rowsQuery = client
    .from("payment_management")
    .select(
      isManager ? "or_no,trans_no,pay_date,amount,status,stamp" : "or_no,trans_no,pay_date,amount",
    )
    .eq("trans_no", transactionNumber)
    .order("pay_date", { ascending: false })
    .order("or_no", { ascending: false });
  if (status !== "All") rowsQuery = rowsQuery.eq("status", status);

  const countStatus = (value: "Active" | "Inactive") =>
    client
      .from("payment_management")
      .select("or_no", { count: "exact", head: true })
      .eq("trans_no", transactionNumber)
      .eq("status", value);

  const [rows, active, inactive] = await Promise.all([
    rowsQuery.overrideTypes<SalePayment[], { merge: false }>(),
    isManager ? countStatus("Active") : Promise.resolve(null),
    isManager ? countStatus("Inactive") : Promise.resolve(null),
  ]);
  const error = rows.error ?? active?.error ?? inactive?.error;
  if (error || (isManager && (active?.count == null || inactive?.count == null))) {
    console.error("Unable to load payment history.", {
      code: error?.code,
      message: error?.message ?? "Payment counts were not returned.",
    });
    throw new Error("Unable to load payment history.");
  }
  if (!rows.data) throw new Error("Unable to load payment history.");

  const paidResult = await client
    .from("sale_payment_totals")
    .select("paid_amount")
    .eq("trans_no", transactionNumber)
    .maybeSingle()
    .overrideTypes<{ paid_amount: number } | null, { merge: false }>();
  if (paidResult.error) {
    console.error("Unable to calculate paid amount.", {
      code: paidResult.error.code,
      message: paidResult.error.message,
    });
    throw new Error("Unable to calculate paid amount.");
  }

  return {
    payments: rows.data,
    paidAmount: Number(paidResult.data?.paid_amount ?? 0),
    counts: isManager
      ? {
          Active: active!.count!,
          Inactive: inactive!.count!,
          All: active!.count! + inactive!.count!,
        }
      : null,
  };
}
