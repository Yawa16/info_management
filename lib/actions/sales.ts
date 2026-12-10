"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { validateSaleForm } from "@/lib/sales/form";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export type CreateSaleResult =
  | { status: "success"; transactionNumber: string }
  | { status: "error"; message: string };

export async function createSale(formData: FormData): Promise<CreateSaleResult> {
  const { user } = await requireApprovedUser();
  if (!(await hasRight(user.id, "sales", "sale_add"))) {
    return { status: "error", message: "You do not have permission to add sales." };
  }

  const validation = validateSaleForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };

  const { data, error } = await createSupabaseAdminClient().rpc("create_sale_header", {
    p_actor_id: user.id,
    p_sales_date: validation.values.saleDate,
    p_cust_no: validation.values.customerNumber,
    p_emp_no: validation.values.employeeNumber,
  });
  if (error) {
    console.error("Unable to create sale.", { code: error.code, message: error.message });
    if (error.message.includes("not found") || error.message.includes("inactive")) {
      return { status: "error", message: "The selected customer or employee is no longer active. Refresh and try again." };
    }
    if (error.message.includes("permission")) {
      return { status: "error", message: "You do not have permission to add sales." };
    }
    return { status: "error", message: "Could not create this sale. Please try again." };
  }
  if (typeof data !== "string" || !data) {
    console.error("Sale creation returned no transaction number.");
    return { status: "error", message: "Could not create this sale. Please try again." };
  }

  revalidatePath("/sales");
  return { status: "success", transactionNumber: data };
}
