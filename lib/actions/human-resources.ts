"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { validateDepartmentForm } from "@/lib/human-resources/form";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export type DepartmentSaveResult =
  | { status: "success" }
  | { status: "error"; message: string };

const DEPARTMENT_CODE_PATTERN = /^[A-Za-z0-9]{1,3}$/;

export async function saveDepartment(
  departmentCode: string | null,
  formData: FormData,
): Promise<DepartmentSaveResult> {
  const { user } = await requireApprovedUser();
  if (
    departmentCode !== null &&
    (typeof departmentCode !== "string" ||
      departmentCode.length > 3 ||
      !DEPARTMENT_CODE_PATTERN.test(departmentCode))
  ) {
    return { status: "error", message: "Invalid department code." };
  }
  const action = departmentCode === null ? "department_add" : "department_edit";
  if (!(await hasRight(user.id, "human-resources", action))) {
    return { status: "error", message: "You do not have permission to save this department." };
  }

  const validation = validateDepartmentForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };
  if (departmentCode !== null && validation.values.code !== departmentCode.toUpperCase()) {
    return { status: "error", message: "The department code cannot be changed while editing." };
  }

  const { error } = await createSupabaseAdminClient().rpc("save_department_form", {
    p_actor_id: user.id,
    p_dept_code: validation.values.code,
    p_dept_name: validation.values.name,
    p_is_edit: departmentCode !== null,
  });
  if (error) {
    console.error("Unable to save department.", { code: error.code, message: error.message });
    if (error.message.includes("already exists")) {
      return { status: "error", message: "A department already uses this code." };
    }
    return {
      status: "error",
      message: "Could not save this department. It may have changed; please refresh and try again.",
    };
  }

  revalidatePath("/human-resources");
  revalidatePath("/human-resources/departments");
  return { status: "success" };
}

export async function changeDepartmentStatus(
  departmentCode: string,
  operation: "delete" | "restore",
): Promise<DepartmentSaveResult> {
  const { user, role } = await requireApprovedUser();
  if (
    typeof departmentCode !== "string" ||
    departmentCode.length > 3 ||
    !DEPARTMENT_CODE_PATTERN.test(departmentCode)
  ) {
    return { status: "error", message: "Invalid department code." };
  }
  if (operation !== "delete" && operation !== "restore") {
    return { status: "error", message: "Invalid department action." };
  }
  if (
    operation === "delete" &&
    !(await hasRight(user.id, "human-resources", "department_delete"))
  ) {
    return { status: "error", message: "You do not have permission to delete this department." };
  }
  if (operation === "restore" && !isManagerRole(role)) {
    return { status: "error", message: "Only an Admin or Superadmin can restore departments." };
  }

  const { error } = await createSupabaseAdminClient().rpc("change_department_status", {
    p_actor_id: user.id,
    p_dept_code: departmentCode.toUpperCase(),
    p_operation: operation,
  });
  if (error) {
    console.error("Unable to change department status.", {
      code: error.code,
      message: error.message,
    });
    return {
      status: "error",
      message: "Could not update this department. It may have changed; please refresh and try again.",
    };
  }

  revalidatePath("/human-resources");
  revalidatePath("/human-resources/departments");
  return { status: "success" };
}
