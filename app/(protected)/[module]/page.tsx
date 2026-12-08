import Link from "next/link";
import { notFound } from "next/navigation";
import { getModule } from "@/lib/auth/modules";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule } from "@/lib/auth/rights-check";

export default async function ModulePage({
  params,
}: {
  params: Promise<{ module: string }>;
}) {
  const { module: slug } = await params;
  const moduleDef = getModule(slug);
  if (!moduleDef) {
    notFound();
  }

  const { snapshot } = await requireRight(moduleDef.key);

  if (slug === "human-resources") {
    return (
      <main className="erp-module-page">
        <h1>{moduleDef.label}</h1>
        <p>Manage Human Resources records.</p>
        {canAccessModule(snapshot, moduleDef.key, "employee_read") && (
          <Link className="erp-back" href="/human-resources/employees">
            View Employees
          </Link>
        )}
        <Link className="erp-back" href="/dashboard">
          Back to Dashboard
        </Link>
      </main>
    );
  }

  return (
    <main className="erp-module-page">
      <h1>{moduleDef.label}</h1>
      <p>The {moduleDef.label} module screens are coming in a later task.</p>
      <Link className="erp-back" href="/dashboard">
        Back to Dashboard
      </Link>
    </main>
  );
}
