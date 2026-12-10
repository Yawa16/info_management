"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { validateProductForm } from "@/lib/products/form";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export type ProductSaveResult = { status: "success"; productCode: string } | { status: "error"; message: string };
export type ProductDeleteResult = { status: "success" } | { status: "error"; message: string };
export type ProductRestoreResult = ProductDeleteResult;
export type ProductPriceResult = { status: "success" } | { status: "error"; message: string };

function isValidProductCode(productCode: string) {
  return /^P-[0-9]{1,8}$/i.test(productCode) || /^[A-Z]{2}[0-9]{4}$/i.test(productCode);
}

export async function deleteProductPrice(
  productCode: string,
  effectiveDate: string,
): Promise<ProductPriceResult> {
  const { user } = await requireApprovedUser();
  if (typeof productCode !== "string" || !isValidProductCode(productCode)) {
    return { status: "error", message: "Invalid product code." };
  }
  if (!/^\d{4}-\d{2}-\d{2}$/.test(effectiveDate)) {
    return { status: "error", message: "Invalid effective date." };
  }
  if (!(await hasRight(user.id, "products", "price_delete"))) {
    return { status: "error", message: "You do not have permission to delete prices." };
  }

  const parsed = new Date(`${effectiveDate}T00:00:00Z`);
  if (Number.isNaN(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== effectiveDate) {
    return { status: "error", message: "Invalid effective date." };
  }

  const { error } = await createSupabaseAdminClient().rpc("delete_product_price", {
    p_actor_id: user.id,
    p_prod_code: productCode.toUpperCase(),
    p_eff_date: effectiveDate,
  });
  if (error) {
    console.error("Unable to delete product price.", { code: error.code, message: error.message });
    if (error.message.includes("future")) {
      return { status: "error", message: "Scheduled prices are unavailable until the latest database migrations are applied." };
    }
    if (error.message.includes("inactive")) {
      return { status: "error", message: "This product or price is inactive. Refresh the page and try again." };
    }
    if (error.message.includes("not found")) {
      return { status: "error", message: "This product price could not be found." };
    }
    return { status: "error", message: "Could not delete this price. Please try again." };
  }
  revalidatePath("/products");
  return { status: "success" };
}

export async function editProductPrice(
  productCode: string,
  originalEffectiveDate: string,
  formData: FormData,
): Promise<ProductPriceResult> {
  const { user } = await requireApprovedUser();
  if (typeof productCode !== "string" || !isValidProductCode(productCode)) {
    return { status: "error", message: "Invalid product code." };
  }
  if (!(await hasRight(user.id, "products", "price_edit"))) {
    return { status: "error", message: "You do not have permission to edit prices." };
  }

  const effectiveDate = String(formData.get("effectiveDate") ?? "").trim();
  const unitPriceText = String(formData.get("unitPrice") ?? "").trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(originalEffectiveDate) || !/^\d{4}-\d{2}-\d{2}$/.test(effectiveDate)) {
    return { status: "error", message: "A valid effective date is required." };
  }
  if (!/^(?:0|[1-9]\d*)(?:\.\d{1,2})?$/.test(unitPriceText)) {
    return { status: "error", message: "Enter a valid unit price with up to two decimal places." };
  }
  const unitPrice = Number(unitPriceText);
  if (!Number.isFinite(unitPrice) || unitPrice <= 0 || unitPrice > 99999999.99) {
    return { status: "error", message: "Unit price must be greater than 0 and no more than 99,999,999.99." };
  }

  for (const date of [originalEffectiveDate, effectiveDate]) {
    const parsed = new Date(`${date}T00:00:00Z`);
    if (Number.isNaN(parsed.getTime()) || parsed.toISOString().slice(0, 10) !== date) {
      return { status: "error", message: "A valid effective date is required." };
    }
  }

  const { error } = await createSupabaseAdminClient().rpc("edit_product_price", {
    p_actor_id: user.id,
    p_prod_code: productCode.toUpperCase(),
    p_original_eff_date: originalEffectiveDate,
    p_eff_date: effectiveDate,
    p_unit_price: unitPrice,
  });
  if (error) {
    console.error("Unable to edit product price.", { code: error.code, message: error.message });
    if (error.message.includes("future")) {
      return { status: "error", message: "Scheduled prices are unavailable until the latest database migrations are applied." };
    }
    if (error.message.includes("already exists")) {
      return { status: "error", message: "A price already exists for this effective date." };
    }
    if (error.message.includes("not found")) {
      return { status: "error", message: "This product price could not be found." };
    }
    return { status: "error", message: "Could not edit this price. Please try again." };
  }
  revalidatePath("/products");
  return { status: "success" };
}

export async function addProductPrice(
  productCode: string,
  formData: FormData,
): Promise<ProductPriceResult> {
  const { user } = await requireApprovedUser();
  if (typeof productCode !== "string" || !isValidProductCode(productCode)) {
    return { status: "error", message: "Invalid product code." };
  }
  if (!(await hasRight(user.id, "products", "price_add"))) {
    return { status: "error", message: "You do not have permission to add prices." };
  }

  const effectiveDate = String(formData.get("effectiveDate") ?? "").trim();
  const unitPriceText = String(formData.get("unitPrice") ?? "").trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(effectiveDate)) {
    return { status: "error", message: "A valid effective date is required." };
  }
  if (!/^(?:0|[1-9]\d*)(?:\.\d{1,2})?$/.test(unitPriceText)) {
    return { status: "error", message: "Enter a valid unit price with up to two decimal places." };
  }
  const unitPrice = Number(unitPriceText);
  if (!Number.isFinite(unitPrice) || unitPrice <= 0 || unitPrice > 99999999.99) {
    return { status: "error", message: "Unit price must be greater than 0 and no more than 99,999,999.99." };
  }

  const effective = new Date(`${effectiveDate}T00:00:00Z`);
  if (Number.isNaN(effective.getTime()) || effective.toISOString().slice(0, 10) !== effectiveDate) {
    return { status: "error", message: "A valid effective date is required." };
  }

  const { error } = await createSupabaseAdminClient().rpc("add_product_price", {
    p_actor_id: user.id,
    p_prod_code: productCode.toUpperCase(),
    p_eff_date: effectiveDate,
    p_unit_price: unitPrice,
  });
  if (error) {
    console.error("Unable to add product price.", { code: error.code, message: error.message });
    if (error.message.includes("duplicate") || error.message.includes("already exists")) {
      return { status: "error", message: "A price already exists for this product and effective date." };
    }
    if (error.message.includes("future")) {
      return { status: "error", message: "Scheduled prices are unavailable until the latest database migrations are applied." };
    }
    return { status: "error", message: "Could not add this price. Please try again." };
  }
  revalidatePath("/products");
  return { status: "success" };
}

export async function createProduct(formData: FormData): Promise<ProductSaveResult> {
  const { user } = await requireApprovedUser();
  if (!(await hasRight(user.id, "products", "add"))) {
    return { status: "error", message: "You do not have permission to add products." };
  }

  const validation = validateProductForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };

  const { data, error } = await createSupabaseAdminClient().rpc("save_product_form", {
    p_actor_id: user.id,
    p_description: validation.values.description,
    p_unit: validation.values.unit,
  });
  if (error) {
    console.error("Unable to create product.", { code: error.code, message: error.message });
    return { status: "error", message: "Could not create this product. Please try again." };
  }
  revalidatePath("/products");
  return { status: "success", productCode: data as string };
}

export async function editProduct(
  productCode: string,
  formData: FormData,
): Promise<ProductSaveResult> {
  const { user } = await requireApprovedUser();
  if (typeof productCode !== "string" || !/^P-[0-9]{1,8}$/i.test(productCode)) {
    return { status: "error", message: "Invalid product code." };
  }
  if (!(await hasRight(user.id, "products", "edit"))) {
    return { status: "error", message: "You do not have permission to edit products." };
  }

  const validation = validateProductForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };

  const { error } = await createSupabaseAdminClient().rpc("edit_product_form", {
    p_actor_id: user.id,
    p_prod_code: productCode.toUpperCase(),
    p_description: validation.values.description,
    p_unit: validation.values.unit,
  });
  if (error) {
    console.error("Unable to edit product.", { code: error.code, message: error.message });
    return { status: "error", message: "Could not edit this product. Please try again." };
  }
  revalidatePath("/products");
  return { status: "success", productCode: productCode.toUpperCase() };
}

export async function deleteProduct(productCode: string): Promise<ProductDeleteResult> {
  const { user } = await requireApprovedUser();
  if (typeof productCode !== "string" || !/^P-[0-9]{1,8}$/i.test(productCode)) {
    return { status: "error", message: "Invalid product code." };
  }
  if (!(await hasRight(user.id, "products", "delete"))) {
    return { status: "error", message: "You do not have permission to delete products." };
  }

  const { error } = await createSupabaseAdminClient().rpc("soft_delete_product", {
    p_actor_id: user.id,
    p_prod_code: productCode.toUpperCase(),
  });
  if (error) {
    console.error("Unable to delete product.", { code: error.code, message: error.message });
    if (error.message.startsWith("Cannot delete product row:")) {
      return { status: "error", message: "This product cannot be deleted while active sales are linked to it." };
    }
    return { status: "error", message: "Could not delete this product. Please try again." };
  }
  revalidatePath("/products");
  return { status: "success" };
}

export async function restoreProduct(productCode: string): Promise<ProductRestoreResult> {
  const { user, role } = await requireApprovedUser();
  if (typeof productCode !== "string" || !/^P-[0-9]{1,8}$/i.test(productCode)) {
    return { status: "error", message: "Invalid product code." };
  }
  if (!isManagerRole(role)) {
    return { status: "error", message: "Only an Admin or Superadmin can restore products." };
  }

  const { error } = await createSupabaseAdminClient().rpc("restore_product", {
    p_actor_id: user.id,
    p_prod_code: productCode.toUpperCase(),
  });
  if (error) {
    console.error("Unable to restore product.", { code: error.code, message: error.message });
    if (error.message.startsWith("Product not found or already active.")) {
      return { status: "error", message: "This product is no longer inactive. Please refresh and try again." };
    }
    return { status: "error", message: "Could not restore this product. Please try again." };
  }
  revalidatePath("/products");
  return { status: "success" };
}
