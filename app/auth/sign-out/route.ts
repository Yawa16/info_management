import { NextRequest, NextResponse } from "next/server";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { getSiteUrl } from "@/lib/site-url";

const allowedNotices = new Set([
  "blocked",
  "password-setup",
  "pending",
  "rejected",
  "unavailable",
]);

export async function GET(request: NextRequest) {
  const requestedNotice = request.nextUrl.searchParams.get("notice");
  const notice =
    requestedNotice && allowedNotices.has(requestedNotice)
      ? requestedNotice
      : "unavailable";

  const supabase = await createSupabaseServerClient();
  const { error } = await supabase.auth.signOut();
  if (error) {
    console.error("Unable to sign out account before redirecting.", {
      code: error.code,
      message: error.message,
    });
  }

  return NextResponse.redirect(
    new URL(`/login?notice=${notice}`, getSiteUrl()),
  );
}
