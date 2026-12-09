import type { ReactNode } from "react";
import HumanResourcesNavigation from "@/components/HumanResourcesNavigation";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule } from "@/lib/auth/rights-check";
import "./departments/departments.css";

export default async function HumanResourcesLayout({
  children,
}: Readonly<{ children: ReactNode }>) {
  const { snapshot } = await requireRight("human-resources");
  const sections = [
    { href: "/human-resources/employees", label: "Employees", action: "employee_read" },
    { href: "/human-resources/jobs", label: "Jobs", action: "job_read" },
    { href: "/human-resources/departments", label: "Departments", action: "department_read" },
  ]
    .filter((section) => canAccessModule(snapshot, "human-resources", section.action))
    .map(({ href, label }) => ({ href, label }));

  return (
    <>
      <HumanResourcesNavigation sections={sections} />
      {children}
    </>
  );
}
