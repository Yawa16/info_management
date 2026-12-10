import { redirect } from "next/navigation";
import { getProfileAccess } from "@/lib/auth/access";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { updateUserAccount } from "@/lib/actions/user-admin";
import ApproveUserForm from "@/components/ApproveUserForm";
import CreateUserForm from "@/components/CreateUserForm";
import WorkspaceNav from "@/components/WorkspaceNav";

export const dynamic = "force-dynamic";

export default async function UsersPage() {
  const supabase = await createSupabaseServerClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const access = await getProfileAccess(user.id);
  if (access.status !== "approved" || !["admin", "superadmin"].includes(access.role ?? "")) {
    redirect("/dashboard");
  }

  const db = createSupabaseAdminClient();
  const [pending, approved] = await Promise.all([
    db.from("profiles")
      .select("id,first_name,last_name,email")
      .eq("role", "user")
      .eq("approval_status", "pending")
      .order("first_name"),
    db.from("profiles")
      .select("id,first_name,last_name,email,role,approval_status,is_blocked,created_at")
      .eq("approval_status", "approved")
      .order("created_at", { ascending: false }),
  ]);

  return (
    <>
      <WorkspaceNav email={user.email ?? ""} role={access.role ?? "user"} />
      <main className="container" style={{ paddingBlock: "38px 70px" }}>
        <p className="eyebrow">ADMINISTRATION</p>
        <h1 style={{ fontSize: 34, margin: "8px 0" }}>User Management</h1>
        <p style={{ color: "var(--muted)" }}>
          Create accounts, review registration requests, and manage account access.
        </p>

        <section style={panel}>
          <h2 style={heading}>Create a user</h2>
          <CreateUserForm />
        </section>

        <section style={panel}>
          <h2 style={heading}>Pending approvals ({pending.data?.length ?? 0})</h2>
          {pending.error ? (
            <p role="alert">Could not load pending accounts: {pending.error.message}</p>
          ) : pending.data?.length ? (
            pending.data.map((p) => (
              <div key={p.id} style={userRow}>
                <div>
                  <b>{p.first_name} {p.last_name}</b>
                  <p style={muted}>{p.email}</p>
                </div>
                <ApproveUserForm
                  userId={p.id}
                  name={p.first_name + " " + p.last_name}
                  email={p.email}
                />
              </div>
            ))
          ) : (
            <p style={muted}>No pending user accounts.</p>
          )}
        </section>

        <section style={panel}>
          <h2 style={heading}>Registered users ({approved.data?.length ?? 0})</h2>
          {approved.error ? (
            <p role="alert">Could not load accounts: {approved.error.message}</p>
          ) : approved.data?.length ? (
            approved.data.map((p) => (
              <div key={p.id} style={userRow}>
                <div style={{ minWidth: 180 }}>
                  <b>{p.first_name} {p.last_name}</b>
                  <p style={muted}>{p.email}</p>
                  <small style={{ color: p.is_blocked ? "#a63232" : "#397e68" }}>
                    {p.role} · {p.is_blocked ? "Blocked" : "Active"}
                  </small>
                </div>
                {p.role === "superadmin" ? (
                  <span>Protected account</span>
                ) : (
                  <div style={{ display: "flex", gap: 8, flexWrap: "wrap", alignItems: "center" }}>
                    <form action={updateUserAccount}>
                      <input type="hidden" name="userId" value={p.id} />
                      <input type="hidden" name="operation" value={p.is_blocked ? "unblock" : "block"} />
                      <button className="button button-secondary button-small" type="submit">
                        {p.is_blocked ? "Unblock" : "Block"}
                      </button>
                    </form>
                    {access.role === "superadmin" ? (
                      <form action={updateUserAccount}>
                        <input type="hidden" name="userId" value={p.id} />
                        <input type="hidden" name="operation" value={p.role === "admin" ? "make-user" : "make-admin"} />
                        <button className="button button-secondary button-small" type="submit">
                          {p.role === "admin" ? "Make User" : "Make Admin"}
                        </button>
                      </form>
                    ) : null}
                  </div>
                )}
              </div>
            ))
          ) : (
            <p style={muted}>No registered users.</p>
          )}
        </section>
      </main>
    </>
  );
}

const panel = {
  background: "#fff",
  border: "1px solid var(--line)",
  borderRadius: 10,
  padding: 22,
  marginTop: 22,
} as const;
const heading = { marginTop: 0, fontSize: 19 } as const;
const muted = { margin: "4px 0", color: "var(--muted)", fontSize: 13 } as const;
const userRow = {
  display: "flex",
  alignItems: "center",
  justifyContent: "space-between",
  gap: 16,
  flexWrap: "wrap",
  paddingBlock: 15,
  borderBottom: "1px solid var(--line)",
} as const;
