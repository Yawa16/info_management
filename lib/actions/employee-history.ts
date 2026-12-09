"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import { formatAuditStamp, loadStampActorNames } from "@/lib/audit/stamps";
import { validateEmployeeHistoryForm } from "@/lib/human-resources/employee-history-form";
import { loadHrDisplayCodes } from "@/lib/human-resources/display-codes";

const EMPLOYEE_NO_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_-]{0,9}$/;
const EFFECTIVE_DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

function isValidDate(value: string) {
  if (!EFFECTIVE_DATE_PATTERN.test(value)) return false;
  const date = new Date(`${value}T00:00:00.000Z`);
  return !Number.isNaN(date.valueOf()) && date.toISOString().slice(0, 10) === value;
}

export type EmployeeHistoryRow = {
  effective_date: string;
  job_code: string;
  display_job_code: string;
  job_desc: string | null;
  dept_code: string;
  display_dept_code: string;
  dept_name: string | null;
  salary: number;
  status: "Active" | "Inactive";
  stamp: string;
};

type EmployeeHistoryRowRecord = Omit<EmployeeHistoryRow, "display_job_code" | "display_dept_code">;

export type EmployeeHistoryData = {
  rows: EmployeeHistoryRow[];
  jobs: Array<{ job_code: string; display_code: string; job_desc: string | null }>;
  departments: Array<{ dept_code: string; display_code: string; dept_name: string | null }>;
};

export type EmployeeHistoryActionResult =
  | { status: "success"; data?: EmployeeHistoryData }
  | { status: "error"; message: string };

function isValidEmployeeNo(employeeNo: string) {
  return typeof employeeNo === "string" && EMPLOYEE_NO_PATTERN.test(employeeNo);
}

export async function getEmployeeHistory(
  employeeNo: string,
): Promise<EmployeeHistoryActionResult> {
  const { user } = await requireApprovedUser();
  if (!isValidEmployeeNo(employeeNo)) {
    return { status: "error", message: "Invalid employee number." };
  }
  if (!(await hasRight(user.id, "human-resources", "job_history_view"))) {
    return { status: "error", message: "You do not have permission to view Job History." };
  }

  const client = createSupabaseAdminClient();
  const [history, jobs, departments, canAdd, canEdit] = await Promise.all([
    client
      .from("employee_job_history_management")
      .select("effective_date,job_code,job_desc,dept_code,dept_name,salary,status,stamp")
      .eq("emp_no", employeeNo.toUpperCase())
      .order("effective_date", { ascending: false })
      .overrideTypes<EmployeeHistoryRowRecord[], { merge: false }>(),
    client
      .from("employee_form_jobs")
      .select("job_code,job_desc")
      .eq("status", "Active")
      .order("job_code")
      .overrideTypes<Array<{ job_code: string; job_desc: string | null }>, { merge: false }>(),
    client
      .from("employee_form_departments")
      .select("dept_code,dept_name")
      .eq("status", "Active")
      .order("dept_code")
      .overrideTypes<Array<{ dept_code: string; dept_name: string | null }>, { merge: false }>(),
    hasRight(user.id, "human-resources", "job_history_add"),
    hasRight(user.id, "human-resources", "job_history_edit"),
  ]);
  const error = history.error ?? jobs.error ?? departments.error;
  if (error) {
    console.error("Unable to load Employee Job History.", {
      code: error.code,
      message: error.message,
    });
    return { status: "error", message: "Could not load Job History. Please try again." };
  }
  if (!history.data || !jobs.data || !departments.data) {
    console.error("Employee Job History query did not return data.");
    return { status: "error", message: "Could not load Job History. Please try again." };
  }

  const stampNames = await loadStampActorNames(
    client,
    history.data.map((row) => row.stamp),
    "Employee Job History",
  );
  const [jobDisplayCodes, departmentDisplayCodes] = await Promise.all([
    loadHrDisplayCodes(client, "job", [
      ...history.data.map((row) => row.job_code),
      ...(canAdd || canEdit ? jobs.data.map((job) => job.job_code) : []),
    ]),
    loadHrDisplayCodes(client, "department", [
      ...history.data.map((row) => row.dept_code),
      ...(canAdd || canEdit ? departments.data.map((department) => department.dept_code) : []),
    ]),
  ]);
  return {
    status: "success",
    data: {
      rows: history.data.map((row) => ({
        ...row,
        display_job_code: jobDisplayCodes.get(row.job_code)!,
        display_dept_code: departmentDisplayCodes.get(row.dept_code)!,
        stamp: formatAuditStamp(row.stamp, stampNames),
      })),
      jobs: canAdd || canEdit
        ? jobs.data.map((job) => ({
            ...job,
            display_code: jobDisplayCodes.get(job.job_code)!,
          }))
        : [],
      departments: canAdd || canEdit
        ? departments.data.map((department) => ({
            ...department,
            display_code: departmentDisplayCodes.get(department.dept_code)!,
          }))
        : [],
    },
  };
}

export async function saveEmployeeHistory(
  employeeNo: string,
  originalEffectiveDate: string | null,
  formData: FormData,
): Promise<EmployeeHistoryActionResult> {
  const { user } = await requireApprovedUser();
  if (!isValidEmployeeNo(employeeNo)) {
    return { status: "error", message: "Invalid employee number." };
  }
  if (
    originalEffectiveDate !== null && !isValidDate(originalEffectiveDate)
  ) {
    return { status: "error", message: "Invalid original effective date." };
  }

  const isEdit = originalEffectiveDate !== null;
  const action = isEdit ? "job_history_edit" : "job_history_add";
  if (!(await hasRight(user.id, "human-resources", action))) {
    return {
      status: "error",
      message: `You do not have permission to ${isEdit ? "edit" : "add"} Job History.`,
    };
  }

  const validation = validateEmployeeHistoryForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };

  const { error } = await createSupabaseAdminClient().rpc("save_employee_job_history", {
    p_actor_id: user.id,
    p_emp_no: employeeNo.toUpperCase(),
    p_original_eff_date: originalEffectiveDate,
    p_eff_date: validation.values.effectiveDate,
    p_job_code: validation.values.jobCode,
    p_dept_code: validation.values.departmentCode,
    p_salary: validation.values.salary,
    p_is_edit: isEdit,
  });
  if (error) {
    console.error("Unable to save Employee Job History.", { code: error.code, message: error.message });
    if (error.message.includes("permission required")) {
      return { status: "error", message: "You do not have permission to save this Job History record." };
    }
    if (error.message.includes("not found") || error.message.includes("inactive")) {
      return { status: "error", message: "The employee or selected Job/Department is no longer active. Refresh and try again." };
    }
    if (error.code === "23505") {
      return { status: "error", message: "A Job History record already exists for that effective date." };
    }
    if (error.message.includes("effective date")) {
      return { status: "error", message: "The effective date must be on or after the employee hire date." };
    }
    if (error.message.includes("Invalid Job History")) {
      return { status: "error", message: "Check the effective date, Job, Department, and salary, then try again." };
    }
    return { status: "error", message: "Could not save this Job History record. Please try again." };
  }

  revalidatePath("/human-resources/employees");
  return { status: "success" };
}

export async function deleteEmployeeHistory(
  employeeNo: string,
  effectiveDate: string,
): Promise<EmployeeHistoryActionResult> {
  const { user } = await requireApprovedUser();
  if (!isValidEmployeeNo(employeeNo)) {
    return { status: "error", message: "Invalid employee number." };
  }
  if (
    !isValidDate(effectiveDate)
  ) {
    return { status: "error", message: "Invalid effective date." };
  }
  if (!(await hasRight(user.id, "human-resources", "job_history_delete"))) {
    return { status: "error", message: "You do not have permission to delete Job History." };
  }

  const { error } = await createSupabaseAdminClient().rpc("soft_delete_employee_job_history", {
    p_actor_id: user.id,
    p_emp_no: employeeNo.toUpperCase(),
    p_eff_date: effectiveDate,
  });
  if (error) {
    console.error("Unable to delete Employee Job History.", { code: error.code, message: error.message });
    if (error.message.includes("permission required")) {
      return { status: "error", message: "You do not have permission to delete Job History." };
    }
    if (error.message.includes("not found or already inactive")) {
      return { status: "error", message: "This Job History record is no longer active. Refresh and try again." };
    }
    return { status: "error", message: "Could not delete this Job History record. Please try again." };
  }

  revalidatePath("/human-resources/employees");
  return { status: "success" };
}
