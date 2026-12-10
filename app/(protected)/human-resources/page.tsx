import { redirect } from "next/navigation";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule } from "@/lib/auth/rights-check";

export default async function HumanResourcesPage() {
  const { snapshot } = await requireRight("human-resources");
  if (canAccessModule(snapshot, "human-resources", "employee_read")) {
    redirect("/human-resources/employees");
  }
  if (canAccessModule(snapshot, "human-resources", "job_read")) {
    redirect("/human-resources/jobs");
  }
  if (canAccessModule(snapshot, "human-resources", "department_read")) {
    redirect("/human-resources/departments");
  }
  redirect("/no-access");
}
