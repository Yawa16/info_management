"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { validateSaleDetailForm } from "@/lib/sales/details";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export type SaleDetailResult = { status: "success" } | { status: "error"; message: string };

export async function addSaleDetail(formData: FormData): Promise<SaleDetailResult> {
  const { user } = await requireApprovedUser();
  if (!(await hasRight(user.id, "sales", "sale_detail_add"))) {
    return { status: "error", message: "You do not have permission to add sale details." };
  }
  const validation = validateSaleDetailForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };

  const { error } = await createSupabaseAdminClient().rpc("add_sale_detail", {
    p_actor_id: user.id,
    p_trans_no: validation.values.transNo,
    p_prod_code: validation.values.productCode,
    p_quantity: validation.values.quantity,
  });
  if (error) {
    console.error("Unable to add sale detail.", { code: error.code, message: error.message });
    return { status: "error", message: error.message.startsWith("No active product price")
      ? "No active product price exists for this sale date."
      : "Could not add this sale detail. Please try again." };
  }
  revalidatePath(`/sales/${validation.values.transNo}`);
  revalidatePath("/sales");
  return { status: "success" };
}

export async function editSaleDetail(
  transactionNumber: string,
  originalProductCode: string,
  formData: FormData,
): Promise<SaleDetailResult> {
  const { user } = await requireApprovedUser();
  if (!(await hasRight(user.id, "sales", "sale_detail_edit"))) {
    return { status: "error", message: "You do not have permission to edit sale details." };
  }
  formData.set("transNo", transactionNumber);
  const validation = validateSaleDetailForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };
  if (!/^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$/.test(originalProductCode)) {
    return { status: "error", message: "Invalid original product." };
  }

  const { error } = await createSupabaseAdminClient().rpc("edit_sale_detail", {
    p_actor_id: user.id,
    p_trans_no: validation.values.transNo,
    p_original_prod_code: originalProductCode.toUpperCase(),
    p_prod_code: validation.values.productCode,
    p_quantity: validation.values.quantity,
  });
  if (error) {
    console.error("Unable to edit sale detail.", { code: error.code, message: error.message });
    return { status: "error", message: "Could not edit this sale detail. Please try again." };
  }
  revalidatePath(`/sales/${validation.values.transNo}`);
  revalidatePath("/sales");
  return { status: "success" };
}

export async function deleteSaleDetail(
  transactionNumber: string,
  productCode: string,
): Promise<SaleDetailResult> {
  const { user } = await requireApprovedUser();
  if (!(await hasRight(user.id, "sales", "sale_detail_delete"))) {
    return { status: "error", message: "You do not have permission to delete sale details." };
  }
  if (!/^T-[0-9]{1,8}$/.test(transactionNumber)
    || !/^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$/.test(productCode)) {
    return { status: "error", message: "Invalid Sale Detail key." };
  }

  const { error } = await createSupabaseAdminClient().rpc("delete_sale_detail", {
    p_actor_id: user.id,
    p_trans_no: transactionNumber,
    p_prod_code: productCode.toUpperCase(),
  });
  if (error) {
    console.error("Unable to delete sale detail.", { code: error.code, message: error.message });
    return { status: "error", message: "Could not delete this sale detail. Please try again." };
  }
  revalidatePath(`/sales/${transactionNumber}`);
  revalidatePath("/sales");
  return { status: "success" };
}

export async function restoreSaleDetail(
  transactionNumber: string,
  productCode: string,
): Promise<SaleDetailResult> {
  const { user, role } = await requireApprovedUser();
  if (!isManagerRole(role)) {
    return { status: "error", message: "Only an Admin or Superadmin can restore sale details." };
  }
  if (!/^T-[0-9]{1,8}$/.test(transactionNumber)
    || !/^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$/.test(productCode)) {
    return { status: "error", message: "Invalid Sale Detail key." };
  }

  const { error } = await createSupabaseAdminClient().rpc("restore_sale_detail", {
    p_actor_id: user.id,
    p_trans_no: transactionNumber,
    p_prod_code: productCode.toUpperCase(),
  });
  if (error) {
    console.error("Unable to restore sale detail.", { code: error.code, message: error.message });
    if (error.message.includes("inactive") || error.message.includes("not found")) {
      return { status: "error", message: "This line or its sale/product is inactive. Restore the required records first." };
    }
    return { status: "error", message: "Could not restore this sale detail. Please try again." };
  }
  revalidatePath(`/sales/${transactionNumber}`);
  revalidatePath("/sales");
  return { status: "success" };
}
