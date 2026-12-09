"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { validateEmployeeJobHistoryForm } from "@/lib/human-resources/employee-job-history-form";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

const EMPLOYEE_NO_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$/;
const CODE_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$/;
const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

export type EmployeeJobHistoryEntry = {
  effective_date: string;
  job_code: string;
  job_desc: string | null;
  dept_code: string | null;
  dept_name: string | null;
  salary: number | null;
  status: "Active" | "Inactive";
  stamp: string;
  is_current: boolean;
};

export type EmployeeJobHistoryResult =
  | { status: "success"; rows?: EmployeeJobHistoryEntry[] }
  | { status: "error"; message: string };

function isValidDate(value: string) {
  if (!DATE_PATTERN.test(value)) return false;
  const date = new Date(`${value}T00:00:00.000Z`);
  return !Number.isNaN(date.valueOf()) && date.toISOString().slice(0, 10) === value;
}

function isValidEmployeeNo(value: unknown): value is string {
  return typeof value === "string" && EMPLOYEE_NO_PATTERN.test(value);
}

export async function loadEmployeeJobHistory(
  employeeNo: string,
): Promise<EmployeeJobHistoryResult> {
  const { user, role } = await requireApprovedUser();
  if (!isValidEmployeeNo(employeeNo)) {
    return { status: "error", message: "Invalid employee number." };
  }
  const [canReadEmployees, canViewHistory] = await Promise.all([
    hasRight(user.id, "human-resources", "employee_read"),
    hasRight(user.id, "human-resources", "job_history_view"),
  ]);
  if (!canReadEmployees || !canViewHistory) {
    return { status: "error", message: "You do not have permission to view Job History." };
  }

  const client = createSupabaseAdminClient();
  const employee = await client
    .from("employee_management")
    .select("emp_no,status")
    .eq("emp_no", employeeNo)
    .maybeSingle();
  if (employee.error) {
    console.error("Unable to verify Employee visibility for Job History.", {
      code: employee.error.code,
      message: employee.error.message,
    });
    return { status: "error", message: "Could not load Job History. Please try again." };
  }
  const isManager = isManagerRole(role);
  if (!employee.data || (employee.data.status !== "Active" && !isManager)) {
    return { status: "error", message: "You do not have permission to view Job History." };
  }

  let historyQuery = client
    .from("employee_job_history_management")
    .select("effective_date,job_code,job_desc,dept_code,dept_name,salary,status,stamp,is_current")
    .eq("emp_no", employeeNo)
    .order("effective_date", { ascending: true })
    .order("job_code", { ascending: true });
  if (!isManager) historyQuery = historyQuery.eq("status", "Active");
  const { data, error } = await historyQuery
    .overrideTypes<EmployeeJobHistoryEntry[], { merge: false }>();
  if (error || !data) {
    console.error("Unable to load Employee Job History.", {
      code: error?.code,
      message: error?.message ?? "Job History rows were not returned.",
    });
    return { status: "error", message: "Could not load Job History. Please try again." };
  }
  return {
    status: "success",
    rows: isManager
      ? data
      : data.map((entry) => ({ ...entry, status: "Active" as const, stamp: "" })),
  };
}

export async function saveEmployeeJobHistory(
  employeeNo: string,
  originalJobCode: string | null,
  originalEffectiveDate: string | null,
  formData: FormData,
): Promise<EmployeeJobHistoryResult> {
  const { user } = await requireApprovedUser();
  if (!isValidEmployeeNo(employeeNo)) {
    return { status: "error", message: "Invalid employee number." };
  }
  if ((originalJobCode === null) !== (originalEffectiveDate === null)) {
    return { status: "error", message: "Invalid original Job History key." };
  }
  const isEdit = originalJobCode !== null;
  if (
    originalJobCode !== null
    && (!CODE_PATTERN.test(originalJobCode)
      || originalEffectiveDate === null
      || !isValidDate(originalEffectiveDate))
  ) {
    return { status: "error", message: "Invalid original Job History key." };
  }

  const operation = isEdit ? "edit" : "add";
  if (!(await hasRight(user.id, "human-resources", `job_history_${operation}`))) {
    return {
      status: "error",
      message: `You do not have permission to ${operation} Job History.`,
    };
  }

  const validation = validateEmployeeJobHistoryForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };

  const { error } = await createSupabaseAdminClient().rpc("manage_employee_job_history", {
    p_actor_id: user.id,
    p_operation: operation,
    p_emp_no: employeeNo,
    p_original_job_code: originalJobCode,
    p_original_eff_date: originalEffectiveDate,
    p_job_code: validation.values.jobCode,
    p_dept_code: validation.values.departmentCode,
    p_eff_date: validation.values.effectiveDate,
    p_salary: validation.values.salary,
  });
  if (error) {
    console.error("Unable to save Employee Job History.", { code: error.code, message: error.message });
    if (error.message.includes("permission required")) {
      return { status: "error", message: "You do not have permission to save this Job History record." };
    }
    if (error.message.includes("already exists")) {
      return { status: "error", message: "A Job History record already exists for that effective date." };
    }
    if (error.message.includes("effective date")) {
      return { status: "error", message: "The effective date must be on or after the employee hire date." };
    }
    if (error.message.includes("not found") || error.message.includes("inactive")) {
      return { status: "error", message: "The employee or Job History record is no longer active. Refresh and try again." };
    }
    if (error.message.includes("Invalid Job History Job or Department")) {
      return { status: "error", message: "Select a valid active Job and Department." };
    }
    if (error.message.includes("Invalid Employee Job History")) {
      return { status: "error", message: "Check the effective date, Job, Department, and salary, then try again." };
    }
    return { status: "error", message: "Could not save this Job History record. Please try again." };
  }

  revalidatePath("/human-resources");
  revalidatePath("/human-resources/employees");
  return { status: "success" };
}

export async function deleteEmployeeJobHistory(
  employeeNo: string,
  jobCode: string,
  effectiveDate: string,
): Promise<EmployeeJobHistoryResult> {
  const { user } = await requireApprovedUser();
  if (!isValidEmployeeNo(employeeNo)) {
    return { status: "error", message: "Invalid employee number." };
  }
  if (!CODE_PATTERN.test(jobCode) || !isValidDate(effectiveDate)) {
    return { status: "error", message: "Invalid Job History key." };
  }
  if (!(await hasRight(user.id, "human-resources", "job_history_delete"))) {
    return { status: "error", message: "You do not have permission to delete Job History." };
  }

  const { error } = await createSupabaseAdminClient().rpc("manage_employee_job_history", {
    p_actor_id: user.id,
    p_operation: "delete",
    p_emp_no: employeeNo,
    p_original_job_code: jobCode,
    p_original_eff_date: effectiveDate,
    p_job_code: null,
    p_dept_code: null,
    p_eff_date: null,
    p_salary: null,
  });
  if (error) {
    console.error("Unable to delete Employee Job History.", { code: error.code, message: error.message });
    if (error.message.includes("permission required")) {
      return { status: "error", message: "You do not have permission to delete Job History." };
    }
    if (error.message.includes("not found") || error.message.includes("inactive")) {
      return { status: "error", message: "This Job History record is no longer active. Refresh and try again." };
    }
    return { status: "error", message: "Could not delete this Job History record. Please try again." };
  }

  revalidatePath("/human-resources");
  revalidatePath("/human-resources/employees");
  return { status: "success" };
}
