"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { validatePaymentForm } from "@/lib/sales/payments";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export type RecordPaymentResult = { status: "success" } | { status: "error"; message: string };

export async function recordSalePayment(formData: FormData): Promise<RecordPaymentResult> {
  const { user } = await requireApprovedUser();
  if (!(await hasRight(user.id, "sales", "sale_add"))) {
    return { status: "error", message: "You do not have permission to record payments." };
  }

  const validation = validatePaymentForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };

  const { error } = await createSupabaseAdminClient().rpc("record_sale_payment", {
    p_actor_id: user.id,
    p_trans_no: validation.values.transNo,
    p_or_no: validation.values.receiptNumber,
    p_pay_date: validation.values.paymentDate,
    p_amount: validation.values.amount,
  });
  if (error) {
    console.error("Unable to record sale payment.", { code: error.code, message: error.message });
    if (error.message.includes("already exists")) {
      return { status: "error", message: "That official receipt number has already been used." };
    }
    if (error.message.includes("sale not found") || error.message.includes("inactive")) {
      return { status: "error", message: "This sale is no longer active. Refresh and try again." };
    }
    if (error.message.includes("permission")) {
      return { status: "error", message: "You do not have permission to record payments." };
    }
    return { status: "error", message: "Could not record this payment. Please try again." };
  }

  revalidatePath(`/sales/${validation.values.transNo}/payments`);
  revalidatePath(`/sales/${validation.values.transNo}`);
  revalidatePath("/sales");
  return { status: "success" };
}
