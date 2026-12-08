import Link from "next/link";
import { requireRight } from "@/lib/auth/permissions";

export default async function HumanResourcesPage() {
  await requireRight("human-resources");

  return (
    <main className="container hr-home">
      <header className="hr-home-heading">
        <p className="hr-eyebrow">Human Resources</p>
        <h1>People and organization</h1>
        <p>Manage the departments, jobs, and employee records used across Hope, Inc.</p>
      </header>
      <section aria-label="Human Resources tools" className="hr-tools">
        <Link className="hr-tool-card" href="/human-resources/departments">
          <span aria-hidden="true" className="hr-tool-icon">🏢</span>
          <span>
            <strong>Departments</strong>
            <small>Search, add, edit, and manage department records.</small>
          </span>
          <span aria-hidden="true" className="hr-tool-arrow">→</span>
        </Link>
      </section>
    </main>
  );
}
