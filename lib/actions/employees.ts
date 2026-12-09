"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { validateEmployeeForm } from "@/lib/human-resources/employee-form";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export type EmployeeActionResult =
  | { status: "success" }
  | { status: "error"; message: string };

const EMPLOYEE_NO_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$/;

export async function saveEmployee(
  employeeNo: string | null,
  formData: FormData,
): Promise<EmployeeActionResult> {
  const { user } = await requireApprovedUser();
  if (employeeNo !== null && (typeof employeeNo !== "string" || !EMPLOYEE_NO_PATTERN.test(employeeNo))) {
    return { status: "error", message: "Invalid employee number." };
  }

  const action = employeeNo === null ? "employee_add" : "employee_edit";
  if (!(await hasRight(user.id, "human-resources", action))) {
    return {
      status: "error",
      message: `You do not have permission to ${employeeNo === null ? "add" : "edit"} this employee.`,
    };
  }

  const client = createSupabaseAdminClient();
  const { data: limits, error: limitsError } = await client
    .from("employee_form_config")
    .select("emp_no_max_length,first_name_max_length,last_name_max_length")
    .single();
  if (limitsError || !limits) {
    console.error("Unable to load Employee form validation limits.", {
      code: limitsError?.code,
      message: limitsError?.message ?? "Employee form limits were not returned.",
    });
    return { status: "error", message: "Could not validate this employee form. Please try again." };
  }

  const validation = validateEmployeeForm(formData, {
    employeeNo: limits.emp_no_max_length,
    firstName: limits.first_name_max_length,
    lastName: limits.last_name_max_length,
  }, employeeNo !== null);
  if (validation.error !== undefined) return { status: "error", message: validation.error };
  if (employeeNo !== null && validation.values.employeeNo !== employeeNo.toUpperCase()) {
    return { status: "error", message: "The employee number cannot be changed while editing." };
  }

  let salary = validation.values.salary;
  if (
    employeeNo !== null
    && salary === null
    && !(await hasRight(user.id, "human-resources", "job_history_view"))
  ) {
    const assignment = await client
      .from("employee_form_current_assignments")
      .select("salary")
      .eq("emp_no", employeeNo)
      .maybeSingle();
    if (assignment.error || !assignment.data) {
      console.error("Unable to preserve the Employee assignment during edit.", {
        code: assignment.error?.code,
        message: assignment.error?.message ?? "Current assignment was not returned.",
      });
      return {
        status: "error",
        message: "Could not save this employee without changing the current Job History. Please try again.",
      };
    }
    salary = assignment.data.salary;
  }

  const { error } = await client.rpc("save_employee_form", {
    p_actor_id: user.id,
    p_emp_no: validation.values.employeeNo,
    p_first_name: validation.values.firstName,
    p_last_name: validation.values.lastName,
    p_gender: validation.values.gender,
    p_birth_date: validation.values.birthDate,
    p_hire_date: validation.values.hireDate,
    p_sep_date: validation.values.separationDate,
    p_job_code: validation.values.jobCode,
    p_dept_code: validation.values.departmentCode,
    p_eff_date: validation.values.effectiveDate,
    p_salary: salary,
    p_is_edit: employeeNo !== null,
  });
  if (error) {
    console.error("Unable to save employee.", { code: error.code, message: error.message });
    if (
      error.code === "23505"
      && (error.message.includes("employee_pkey") || error.message.includes("employee_emp_no"))
    ) {
      return { status: "error", message: "An employee already uses this number." };
    }
    if (error.code === "23505" && error.message.includes("jobhistory")) {
      return {
        status: "error",
        message: "A JobHistory assignment already exists for that effective date. Choose a later date.",
      };
    }
    if (error.message.includes("permission required")) {
      return { status: "error", message: "You do not have permission to save this employee." };
    }
    if (error.message.includes("not found") || error.message.includes("inactive")) {
      return { status: "error", message: "The employee or selected Job/Department is no longer active. Refresh and try again." };
    }
    if (error.message.includes("effective date")) {
      return { status: "error", message: "A changed Job/Department assignment must have an effective date after the latest assignment." };
    }
    if (error.message.includes("Invalid employee fields")) {
      return { status: "error", message: "Check the employee number, names, gender, and dates, then try again." };
    }
    if (error.message.includes("Invalid Job or Department")) {
      return { status: "error", message: "Select an active Job and Department." };
    }
    return { status: "error", message: "Could not save this employee. Please refresh and try again." };
  }

  revalidatePath("/human-resources");
  revalidatePath("/human-resources/employees");
  return { status: "success" };
}

export async function deleteEmployee(employeeNo: string): Promise<EmployeeActionResult> {
  const { user } = await requireApprovedUser();
  if (typeof employeeNo !== "string" || !EMPLOYEE_NO_PATTERN.test(employeeNo)) {
    return { status: "error", message: "Invalid employee number." };
  }
  if (!(await hasRight(user.id, "human-resources", "employee_delete"))) {
    return { status: "error", message: "You do not have permission to delete employees." };
  }

  const { error } = await createSupabaseAdminClient().rpc("soft_delete_employee", {
    p_actor_id: user.id,
    p_emp_no: employeeNo.toUpperCase(),
  });
  if (error) {
    console.error("Unable to delete employee.", { code: error.code, message: error.message });
    if (error.message.includes("not found or already inactive")) {
      return { status: "error", message: "This employee is no longer active. Refresh and try again." };
    }
    return { status: "error", message: "Could not delete this employee. Please try again." };
  }

  revalidatePath("/human-resources");
  revalidatePath("/human-resources/employees");
  return { status: "success" };
}

export async function restoreEmployee(employeeNo: string): Promise<EmployeeActionResult> {
  const { user, role } = await requireApprovedUser();
  if (typeof employeeNo !== "string" || !EMPLOYEE_NO_PATTERN.test(employeeNo)) {
    return { status: "error", message: "Invalid employee number." };
  }
  if (!isManagerRole(role)) {
    return { status: "error", message: "Only an Admin or Superadmin can restore employees." };
  }

  const { error } = await createSupabaseAdminClient().rpc("restore_employee", {
    p_actor_id: user.id,
    p_emp_no: employeeNo.toUpperCase(),
  });
  if (error) {
    console.error("Unable to restore employee.", { code: error.code, message: error.message });
    if (error.message.includes("not found or already active")) {
      return { status: "error", message: "This employee is no longer inactive. Refresh and try again." };
    }
    return { status: "error", message: "Could not restore this employee. Please try again." };
  }

  revalidatePath("/human-resources");
  revalidatePath("/human-resources/employees");
  return { status: "success" };
}
