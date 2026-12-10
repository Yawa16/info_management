import Link from "next/link";
import SignOutActions from "@/components/SignOutActions";

export default function DashboardPage() {
  return (
    <main className="container" style={{ paddingBlock: "4rem" }}>
      <h1>Welcome to Hope.</h1>
      <p>Your account is approved and ready to use.</p>
      <p>
        <Link href="/users">Manage pending User approvals</Link>
      </p>
      <SignOutActions />
    </main>
  );
}
