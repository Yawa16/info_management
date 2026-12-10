import Link from "next/link";
import SignOutActions from "@/components/SignOutActions";
import { requireApprovedUser } from "@/lib/auth/access";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type Metric = { value: string; error: boolean };

function metric(value: number | null, error: boolean): Metric {
  return { value: error || value === null ? "Unavailable" : value.toLocaleString("en-PH"), error };
}

export default async function DashboardPage() {
  const { user, role } = await requireApprovedUser();
  const supabase = await createSupabaseServerClient();
  const monthStart = new Date();
  monthStart.setDate(1);
  monthStart.setHours(0, 0, 0, 0);
  const monthDate = monthStart.toISOString().slice(0, 10);

  const [customers, products, employees, sales, payments] = await Promise.all([
    supabase.from("customer").select("*", { count: "exact", head: true }).eq("is_deleted", false),
    supabase.from("product").select("*", { count: "exact", head: true }).eq("is_deleted", false),
    supabase.from("employee").select("*", { count: "exact", head: true }).eq("is_deleted", false),
    supabase.from("sales").select("*", { count: "exact", head: true }).eq("is_deleted", false),
    supabase.from("payment").select("amount").eq("is_deleted", false).gte("paydate", monthDate),
  ]);

  const paymentTotal = payments.error
    ? null
    : (payments.data ?? []).reduce((total, row) => total + Number(row.amount ?? 0), 0);

  const cards = [
    { label: "Active customers", data: metric(customers.count, Boolean(customers.error)) },
    { label: "Active products", data: metric(products.count, Boolean(products.error)) },
    { label: "Employees", data: metric(employees.count, Boolean(employees.error)) },
    { label: "Sales transactions", data: metric(sales.count, Boolean(sales.error)) },
    {
      label: "Payments this month",
      data: { value: paymentTotal === null ? "Unavailable" : new Intl.NumberFormat("en-PH", { style: "currency", currency: "PHP" }).format(paymentTotal), error: paymentTotal === null },
    },
  ];

  const isManager = role === "admin" || role === "superadmin";

  return (
    <main style={{ minHeight: "100vh", background: "#faf9f5", color: "#202c29" }}>
      <header style={{ display: "flex", alignItems: "center", justifyContent: "space-between", gap: 16, padding: "18px clamp(20px, 4vw, 56px)", background: "#fff", borderBottom: "1px solid #e9e9e2" }}>
        <Link href="/dashboard" style={{ fontWeight: 750, fontSize: 20 }}>HOPE ERP</Link>
        <div style={{ display: "flex", alignItems: "center", gap: 16, flexWrap: "wrap" }}>
          <span style={{ color: "#58635d", fontSize: 13 }}>{user.email}</span>
          <span style={{ padding: "7px 12px", borderRadius: 20, background: "#f0ebfa", color: "#60458b", fontSize: 12, fontWeight: 700 }}>{role}</span>
          <SignOutActions />
        </div>
      </header>
      <section style={{ width: "min(1200px, calc(100% - 40px))", margin: "32px auto" }}>
        <p style={{ color: "#397e68", fontSize: 12, fontWeight: 700, letterSpacing: 1 }}>OVERVIEW</p>
        <h1 style={{ margin: "8px 0", fontSize: "clamp(28px, 4vw, 38px)" }}>Dashboard</h1>
        <p style={{ color: "#697571", marginTop: 0 }}>Welcome back{user.email ? `, ${user.email}` : ""}. Here is the latest information available from your ERP database.</p>
        <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fit, minmax(190px, 1fr))", gap: 14, marginTop: 28 }}>
          {cards.map((card) => (
            <article key={card.label} style={{ padding: 20, border: "1px solid #e5e2d3", borderRadius: 9, background: "#fffef5" }}>
              <p style={{ margin: 0, color: "#697571", fontSize: 13 }}>{card.label}</p>
              <p style={{ margin: "12px 0 0", fontSize: 27, fontWeight: 750, color: card.data.error ? "#a33b35" : "#202c29" }}>{card.data.value}</p>
              {card.data.error ? <small style={{ color: "#a33b35" }}>Could not load this metric. Check database permissions.</small> : null}
            </article>
          ))}
        </div>
        <section style={{ marginTop: 28, padding: 22, border: "1px solid #e5e2d3", borderRadius: 9, background: "#fff" }}>
          <h2 style={{ marginTop: 0, fontSize: 18 }}>Quick actions</h2>
          <div style={{ display: "flex", flexWrap: "wrap", gap: 12 }}>
            {isManager ? <Link href="/users" style={{ padding: "11px 16px", borderRadius: 6, background: "#397e68", color: "#fff", fontWeight: 650 }}>Manage users</Link> : null}
            <Link href="/" style={{ padding: "11px 16px", borderRadius: 6, border: "1px solid #d9ddd7" }}>Back to home</Link>
          </div>
          <p style={{ color: "#697571", fontSize: 13, marginBottom: 0 }}>Other ERP modules are not yet implemented in this repository build. They will be added against the existing database schema and access rules.</p>
        </section>
      </section>
    </main>
  );
}
