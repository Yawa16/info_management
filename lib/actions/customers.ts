"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { validateCustomerForm } from "@/lib/customers/form";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export type CustomerSaveResult = { status: "success" } | { status: "error"; message: string };

export async function addCustomerProductPrice(
  customerNumber: string,
  formData: FormData,
): Promise<CustomerSaveResult> {
  const { user } = await requireApprovedUser();
  if (
    typeof customerNumber !== "string"
    || customerNumber.length > 10
    || !/^[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*$/.test(customerNumber)
  ) {
    return { status: "error", message: "Invalid customer number." };
  }
  if (!(await hasRight(user.id, "customers", "price_add"))) {
    return { status: "error", message: "You do not have permission to add customer prices." };
  }

  const productCode = String(formData.get("productCode") ?? "").trim().toUpperCase();
  const effectiveDate = String(formData.get("effectiveDate") ?? "").trim();
  const unitPriceText = String(formData.get("unitPrice") ?? "").trim();
  if (!/^(?:P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$/.test(productCode)) {
    return { status: "error", message: "Invalid product code." };
  }
  if (!/^\d{4}-\d{2}-\d{2}$/.test(effectiveDate)) {
    return { status: "error", message: "A valid effective date is required." };
  }
  if (!/^(?:0|[1-9]\d*)(?:\.\d{1,2})?$/.test(unitPriceText)) {
    return { status: "error", message: "Enter a valid unit price with up to two decimal places." };
  }
  const effective = new Date(`${effectiveDate}T00:00:00Z`);
  if (Number.isNaN(effective.getTime()) || effective.toISOString().slice(0, 10) !== effectiveDate) {
    return { status: "error", message: "A valid effective date is required." };
  }
  const unitPrice = Number(unitPriceText);
  if (!Number.isFinite(unitPrice) || unitPrice <= 0 || unitPrice > 99999999.99) {
    return { status: "error", message: "Unit price must be greater than 0 and no more than 99,999,999.99." };
  }

  const { error } = await createSupabaseAdminClient().rpc("add_customer_product_price", {
    p_actor_id: user.id,
    p_cust_no: customerNumber,
    p_prod_code: productCode,
    p_eff_date: effectiveDate,
    p_unit_price: unitPrice,
  });
  if (error) {
    console.error("Unable to add customer product price.", { code: error.code, message: error.message });
    if (error.message.includes("duplicate") || error.message.includes("already exists")) {
      return { status: "error", message: "A price already exists for this customer, product, and effective date." };
    }
    if (error.message.includes("future")) {
      return { status: "error", message: "The effective date cannot be in the future." };
    }
    if (error.message.includes("not found") || error.message.includes("inactive")) {
      return { status: "error", message: "The customer or product is no longer active. Please refresh and try again." };
    }
    return { status: "error", message: "Could not add this price. Please try again." };
  }
  revalidatePath("/customers");
  return { status: "success" };
}

export async function saveCustomer(
  customerNumber: string | null,
  formData: FormData,
): Promise<CustomerSaveResult> {
  const { user } = await requireApprovedUser();
  if (customerNumber !== null && (typeof customerNumber !== "string" || !customerNumber.trim() || customerNumber.length > 10)) {
    return { status: "error", message: "Invalid customer number." };
  }
  const action = customerNumber === null ? "add" : "edit";
  if (!(await hasRight(user.id, "customers", action))) {
    return { status: "error", message: "You do not have permission to save this customer." };
  }

  const validation = validateCustomerForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };

  const { error } = await createSupabaseAdminClient().rpc("save_customer_form", {
    p_actor_id: user.id,
    p_cust_no: customerNumber,
    p_name: validation.values.name,
    p_address: validation.values.address || null,
    p_pay_terms: validation.values.payTerms || null,
  });
  if (error) {
    console.error("Unable to save customer.", { code: error.code, message: error.message });
    return { status: "error", message: "Could not save this customer. It may have changed or become inactive. Please refresh and try again." };
  }
  revalidatePath("/customers");
  return { status: "success" };
}

export async function changeCustomerStatus(
  customerNumber: string,
  operation: "delete" | "restore",
): Promise<CustomerSaveResult> {
  const { user, role } = await requireApprovedUser();
  if (typeof customerNumber !== "string" || !customerNumber.trim() || customerNumber.length > 10) {
    return { status: "error", message: "Invalid customer number." };
  }
  if (operation !== "delete" && operation !== "restore") {
    return { status: "error", message: "Invalid customer action." };
  }
  if (operation === "delete" && !(await hasRight(user.id, "customers", "delete"))) {
    return { status: "error", message: "You do not have permission to delete this customer." };
  }
  if (operation === "restore" && !isManagerRole(role)) {
    return { status: "error", message: "Only an Admin or Superadmin can restore customers." };
  }

  const { error } = await createSupabaseAdminClient().rpc("change_customer_status", {
    p_actor_id: user.id,
    p_cust_no: customerNumber,
    p_operation: operation,
  });
  if (error) {
    console.error("Unable to change customer status.", { code: error.code, message: error.message });
    const activeSales = /^S2DBA04_CUSTOMER_HAS_ACTIVE_SALES:\s*customer\s+.+?\s+has\s+(\d+)\s+active sale\(s\);/i.exec(error.message);
    if (activeSales) {
      return {
        status: "error",
        message: `Could not deactivate this customer and its ${activeSales[1]} active sales. No changes were made. Please refresh and try again.`,
      };
    }
    if (error.message.startsWith("Cannot delete customer row:")) {
      return { status: "error", message: "This customer cannot be deleted while active sales are linked to it." };
    }
    return { status: "error", message: "Could not update this customer. It may have changed. Please refresh and try again." };
  }
  revalidatePath("/customers");
  return { status: "success" };
}
