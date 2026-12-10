"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { validateCustomerForm } from "@/lib/customers/form";
import { isValidCustomerPriceDate, validateCustomerProductPriceForm } from "@/lib/customers/price-form";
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

  const validation = validateCustomerProductPriceForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };

  const { error } = await createSupabaseAdminClient().rpc("add_customer_product_price", {
    p_actor_id: user.id,
    p_cust_no: customerNumber,
    p_prod_code: validation.values.productCode,
    p_eff_date: validation.values.effectiveDate,
    p_unit_price: validation.values.unitPrice,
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

export async function editCustomerProductPrice(
  customerNumber: string,
  productCode: string,
  originalEffectiveDate: string,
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
  const normalizedProductCode = typeof productCode === "string" ? productCode.toUpperCase() : "";
  if (!/^(?:P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$/.test(normalizedProductCode)) {
    return { status: "error", message: "Invalid product code." };
  }
  if (!(await hasRight(user.id, "customers", "price_edit"))) {
    return { status: "error", message: "You do not have permission to edit customer prices." };
  }
  if (!isValidCustomerPriceDate(originalEffectiveDate)) {
    return { status: "error", message: "A valid original effective date is required." };
  }

  const validation = validateCustomerProductPriceForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };
  if (validation.values.productCode !== normalizedProductCode) {
    return { status: "error", message: "The Product cannot be changed while editing a price." };
  }

  const { error } = await createSupabaseAdminClient().rpc("edit_customer_product_price", {
    p_actor_id: user.id,
    p_cust_no: customerNumber,
    p_prod_code: normalizedProductCode,
    p_original_eff_date: originalEffectiveDate,
    p_eff_date: validation.values.effectiveDate,
    p_unit_price: validation.values.unitPrice,
  });
  if (error) {
    console.error("Unable to edit customer product price.", { code: error.code, message: error.message });
    if (error.message.includes("duplicate") || error.message.includes("already exists")) {
      return { status: "error", message: "A price already exists for this customer, product, and effective date." };
    }
    if (error.message.includes("future")) {
      return { status: "error", message: "The effective date cannot be in the future." };
    }
    if (error.message.includes("not found") || error.message.includes("inactive")) {
      return { status: "error", message: "This customer price is no longer active. Please refresh and try again." };
    }
    return { status: "error", message: "Could not edit this price. Please try again." };
  }
  revalidatePath("/customers");
  return { status: "success" };
}

export async function deleteCustomerProductPrice(
  customerNumber: string,
  productCode: string,
  effectiveDate: string,
): Promise<CustomerSaveResult> {
  const { user } = await requireApprovedUser();
  if (
    typeof customerNumber !== "string"
    || customerNumber.length > 10
    || !/^[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*$/.test(customerNumber)
  ) {
    return { status: "error", message: "Invalid customer number." };
  }
  const normalizedProductCode = typeof productCode === "string" ? productCode.toUpperCase() : "";
  if (!/^(?:P-[0-9]{1,8}|[A-Z]{2}[0-9]{4})$/.test(normalizedProductCode)) {
    return { status: "error", message: "Invalid product code." };
  }
  if (!isValidCustomerPriceDate(effectiveDate)) {
    return { status: "error", message: "Invalid effective date." };
  }
  if (!(await hasRight(user.id, "customers", "price_delete"))) {
    return { status: "error", message: "You do not have permission to delete customer prices." };
  }

  const { error } = await createSupabaseAdminClient().rpc("delete_customer_product_price", {
    p_actor_id: user.id,
    p_cust_no: customerNumber,
    p_prod_code: normalizedProductCode,
    p_eff_date: effectiveDate,
  });
  if (error) {
    console.error("Unable to delete customer product price.", { code: error.code, message: error.message });
    if (error.message.includes("not found") || error.message.includes("inactive")) {
      return { status: "error", message: "This customer price is no longer active. Please refresh and try again." };
    }
    if (error.message.includes("future")) {
      return { status: "error", message: "The effective date cannot be in the future." };
    }
    return { status: "error", message: "Could not delete this price. Please try again." };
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
