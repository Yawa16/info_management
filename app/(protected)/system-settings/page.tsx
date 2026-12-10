import Link from "next/link";
import { requireManager } from "@/lib/auth/permissions";

export default async function SystemSettingsPage() {
  await requireManager(true);

  return (
    <main className="erp-module-page">
      <h1>System Settings</h1>
      <p>Manage system-wide information and auditing.</p>
      <p><Link className="erp-back" href="/audit-log">Open Audit Log Viewer</Link></p>
      <Link className="erp-back" href="/dashboard">
        Back to Dashboard
      </Link>
    </main>
  );
}
