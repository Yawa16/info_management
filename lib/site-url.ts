import "server-only";

import { resolveSiteUrl } from "@/lib/site-url-config";

export function getSiteUrl() {
  return resolveSiteUrl({
    siteUrl: process.env.NEXT_PUBLIC_SITE_URL,
    vercelEnvironment: process.env.VERCEL_ENV,
    vercelUrl: process.env.VERCEL_URL,
    nodeEnvironment: process.env.NODE_ENV,
  });
}

export function getPasswordRecoveryRedirectUrl() {
  return new URL(
    "/auth/callback?flow=recovery&next=/reset-password/update",
    getSiteUrl(),
  ).toString();
}
