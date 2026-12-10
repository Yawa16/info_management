import Link from "next/link";
import { requireApprovedUser } from "@/lib/auth/access";
import { MODULES } from "@/lib/auth/modules";
import { getDashboardStats, getAccessSnapshot } from "@/lib/auth/permissions";
import { canAccessModule, isManagerRole } from "@/lib/auth/rights-check";

export const dynamic = "force-dynamic";

type Tile = {
  key: string;
  label: string;
  icon: string;
  href: string;
  allowed: boolean;
  hint: string;
};

function formatPayments(value: number | null) {
  if (value === null) return "—";
  return new Intl.NumberFormat("en-PH", {
    style: "currency",
    currency: "PHP",
    maximumFractionDigits: 0,
  }).format(value);
}

export default async function DashboardPage() {
  const { role, user } = await requireApprovedUser();
  const snapshot = (await getAccessSnapshot(user.id)) ?? {
    role,
    rightCodes: [],
    moduleCodes: [],
  };
  const stats = await getDashboardStats(snapshot);
  const firstName =
    typeof user.user_metadata.first_name === "string"
      ? user.user_metadata.first_name.trim()
      : "";
  const greetingName = firstName || user.email?.split("@")[0] || "there";
  const isManager = isManagerRole(role);
  const isSuperadmin = role === "superadmin";

  const tiles: Tile[] = [
    ...MODULES.map((module) => {
      const allowed = canAccessModule(snapshot, module.key);
      return {
        key: module.key,
        label: module.tileLabel,
        icon: module.icon,
        href: module.href,
        allowed,
        hint: "Ask an Admin to grant you access to this module",
      };
    }),
    {
      key: "users",
      label: "Manage Users",
      icon: "▣",
      href: "/users",
      allowed: isManager,
      hint: "Only Admins and Superadmins can manage users",
    },
    ...(isSuperadmin
      ? [
          {
            key: "system-settings",
            label: "System Settings",
            icon: "⚙",
            href: "/system-settings",
            allowed: true,
            hint: "",
          },
        ]
      : []),
  ];
  const metricCards = [
    {
      key: "customers",
      label: "Total Customers",
      value: stats.customers.value,
      caption:
        stats.customers.inactive === null ||
        stats.customers.inactive === undefined
          ? "Inactive count unavailable"
          : `${stats.customers.inactive} inactive`,
      allowed: canAccessModule(snapshot, "customers"),
    },
    {
      key: "products",
      label: "Products",
      value: stats.products.value,
      caption: stats.products.caption,
      allowed: canAccessModule(snapshot, "products"),
    },
    {
      key: "employees",
      label: "Employees",
      value: stats.employees.value,
      caption: stats.employees.caption,
      allowed: canAccessModule(snapshot, "human-resources"),
    },
    {
      key: "sales",
      label: "Active Sales",
      value: stats.sales.value,
      caption: "Active transactions",
      allowed: canAccessModule(snapshot, "sales"),
    },
    {
      key: "payments",
      label: "Payments (MTD)",
      value: formatPayments(stats.payments.value),
      caption: stats.payments.caption,
      allowed: canAccessModule(snapshot, "sales"),
    },
  ].filter((metric) => metric.allowed);

  return (
    <main className="erp-dashboard">
      <header className="erp-page-heading dashboard-page-heading">
        <h1>Dashboard</h1>
      </header>

      <section className="erp-welcome">
        <h2>Welcome back, {greetingName}!</h2>
        <p>
          {isSuperadmin
            ? "You have full system access. You can manage all modules and assign roles to any user."
            : isManager
              ? "Manage user accounts and access your available modules."
              : "Your workspace is ready. Choose an available module to get started."}
        </p>
      </section>

      <section aria-label="Business summary" className="erp-metric-grid">
        {metricCards.map((metric) => (
          <article className="erp-metric-card" key={metric.key}>
            <p>{metric.label}</p>
            <strong>
              {metric.value === null ? "—" : metric.value}
            </strong>
            <small>{metric.caption}</small>
          </article>
        ))}
      </section>

      <section aria-labelledby="quick-actions-title" className="erp-quick-actions">
        <h2 id="quick-actions-title">Quick Actions</h2>
        <div className="erp-quick-action-grid">
          {tiles.map((tile) => {
            return tile.allowed ? (
              <Link className="erp-quick-action" href={tile.href} key={tile.key}>
                <span aria-hidden="true">{tile.icon}</span>
                {tile.label}
              </Link>
            ) : (
              <button
                aria-disabled="true"
                className="erp-quick-action"
                key={tile.key}
                title={tile.hint}
                type="button"
                disabled
              >
                <span aria-hidden="true">{tile.icon}</span>
                {tile.label}
              </button>
            );
          })}
        </div>
      </section>
    </main>
  );
}
