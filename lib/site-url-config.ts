type SiteUrlConfig = {
  siteUrl?: string;
  vercelEnvironment?: string;
  vercelUrl?: string;
  nodeEnvironment?: string;
};

export function resolveSiteUrl({
  siteUrl,
  vercelEnvironment,
  vercelUrl,
  nodeEnvironment,
}: SiteUrlConfig) {
  const previewUrl =
    vercelEnvironment === "preview" && vercelUrl
      ? `https://${vercelUrl}`
      : undefined;
  const configuredUrl = siteUrl || previewUrl;

  if (!configuredUrl) {
    throw new Error("Set NEXT_PUBLIC_SITE_URL in .env.local.");
  }

  const parsedUrl = new URL(configuredUrl);
  if (nodeEnvironment === "production" && parsedUrl.protocol !== "https:") {
    throw new Error("NEXT_PUBLIC_SITE_URL must use HTTPS in production.");
  }

  return parsedUrl.origin;
}
