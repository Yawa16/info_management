"use server";

import { revalidatePath } from "next/cache";
import { requireApprovedUser } from "@/lib/auth/access";
import { hasRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { validateJobForm } from "@/lib/human-resources/form";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

export type JobActionResult =
  | { status: "success" }
  | { status: "error"; message: string };

const JOB_CODE_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_-]{0,3}$/;

export async function saveJob(
  jobCode: string | null,
  formData: FormData,
): Promise<JobActionResult> {
  const { user } = await requireApprovedUser();
  if (jobCode !== null && (typeof jobCode !== "string" || !JOB_CODE_PATTERN.test(jobCode))) {
    return { status: "error", message: "Invalid job code." };
  }
  const action = jobCode === null ? "job_add" : "job_edit";
  if (!(await hasRight(user.id, "human-resources", action))) {
    return { status: "error", message: "You do not have permission to save this job." };
  }

  const validation = validateJobForm(formData);
  if (validation.error !== undefined) return { status: "error", message: validation.error };
  if (jobCode !== null && validation.values.code !== jobCode.toUpperCase()) {
    return { status: "error", message: "The job code cannot be changed while editing." };
  }

  const { error } = await createSupabaseAdminClient().rpc("save_job_form", {
    p_actor_id: user.id,
    p_job_code: validation.values.code,
    p_job_desc: validation.values.description,
    p_is_edit: jobCode !== null,
  });
  if (error) {
    console.error("Unable to save job.", { code: error.code, message: error.message });
    if (error.code === "23505" || error.message.includes("already exists")) {
      return { status: "error", message: "A job already uses this code." };
    }
    if (error.message.includes("not found") || error.message.includes("inactive")) {
      return { status: "error", message: "This job is no longer active. Please refresh and try again." };
    }
    return {
      status: "error",
      message: "Could not save this job. Please refresh and try again.",
    };
  }

  revalidatePath("/human-resources");
  revalidatePath("/human-resources/jobs");
  return { status: "success" };
}

export async function changeJobStatus(
  jobCode: string,
  operation: "delete" | "restore",
): Promise<JobActionResult> {
  const { user, role } = await requireApprovedUser();
  if (typeof jobCode !== "string" || !JOB_CODE_PATTERN.test(jobCode)) {
    return { status: "error", message: "Invalid job code." };
  }
  if (operation !== "delete" && operation !== "restore") {
    return { status: "error", message: "Invalid job action." };
  }
  if (operation === "delete" && !(await hasRight(user.id, "human-resources", "job_delete"))) {
    return { status: "error", message: "You do not have permission to delete this job." };
  }
  if (operation === "restore" && !isManagerRole(role)) {
    return { status: "error", message: "Only an Admin or Superadmin can restore jobs." };
  }

  const { error } = await createSupabaseAdminClient().rpc("change_job_status", {
    p_actor_id: user.id,
    p_job_code: jobCode.toUpperCase(),
    p_operation: operation,
  });
  if (error) {
    console.error("Unable to change job status.", { code: error.code, message: error.message });
    return {
      status: "error",
      message: "Could not update this job. It may have changed; please refresh and try again.",
    };
  }

  revalidatePath("/human-resources");
  revalidatePath("/human-resources/jobs");
  return { status: "success" };
}
