"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { validateSaleForm } from "@/lib/sales/form";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export type CreateSaleResult =
  | { status: "success"; transactionNumber: string }
  | { status: "error"; message: string };
export type SaleStatusResult = { status: "success" } | { status: "error"; message: string };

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

export async function changeSaleStatus(
  transactionNumber: string,
  operation: "delete" | "restore",
): Promise<SaleStatusResult> {
  const { user, role } = await requireApprovedUser();
  if (typeof transactionNumber !== "string" || !/^T-[0-9]{1,8}$/.test(transactionNumber)) {
    return { status: "error", message: "Invalid transaction number." };
  }
  if (operation !== "delete" && operation !== "restore") {
    return { status: "error", message: "Invalid sale action." };
  }
  if (operation === "delete" && !(await hasRight(user.id, "sales", "sale_delete"))) {
    return { status: "error", message: "You do not have permission to delete this sale." };
  }
  if (operation === "restore" && !isManagerRole(role)) {
    return { status: "error", message: "Only an Admin or Superadmin can restore sales." };
  }

  const { error } = await createSupabaseAdminClient().rpc("change_sale_status", {
    p_actor_id: user.id,
    p_trans_no: transactionNumber,
    p_operation: operation,
  });
  if (error) {
    console.error("Unable to change sale status.", { code: error.code, message: error.message });
    if (error.message.includes("permission")) {
      return { status: "error", message: "You do not have permission to change this sale." };
    }
    if (error.message.includes("inactive") || error.message.includes("Active Sale")) {
      return { status: "error", message: "This sale has changed or is no longer eligible. Refresh and try again." };
    }
    return { status: "error", message: "Could not update this sale. Please try again." };
  }
  revalidatePath("/sales");
  revalidatePath(`/sales/${transactionNumber}`);
  return { status: "success" };
}
