import { redirect } from "next/navigation";

export default function SetPasswordPage(): never {
  redirect("/login?notice=password-setup");
}
