import type { BrowserContext } from "@playwright/test";

// Hosts that are never blocked, even if a rule below would match: PayBack itself and Cloudflare (Turnstile).
const ALLOWED_DOMAINS = ["payback.de", "payback.net", "cloudflare.com", "cloudflareinsights.com"] as const;

// Third-party ad and tracking networks. A rule matches the domain itself and every subdomain.
const BLOCKED_DOMAINS = [
  // Google ads and analytics
  "doubleclick.net",
  "googlesyndication.com",
  "googleadservices.com",
  "google-analytics.com",
  "googletagmanager.com",
  "googletagservices.com",
  "adservice.google.com",
  "adservice.google.de",
  // Ad exchanges and networks
  "adnxs.com",
  "adform.net",
  "adsrvr.org",
  "amazon-adsystem.com",
  "casalemedia.com",
  "criteo.com",
  "criteo.net",
  "openx.net",
  "outbrain.com",
  "pubmatic.com",
  "rubiconproject.com",
  "smartadserver.com",
  "taboola.com",
  "yieldlab.net",
  "adscale.de",
  "theadex.com",
  "emetriq.de",
  "mookie1.com",
  // Analytics, tag managers and social pixels
  "demdex.net",
  "omtrdc.net",
  "everesttech.net",
  "scorecardresearch.com",
  "ioam.de",
  "hotjar.com",
  "clarity.ms",
  "bat.bing.com",
  "connect.facebook.net",
  "analytics.tiktok.com",
  "px.ads.linkedin.com",
  "snap.licdn.com",
] as const;

function matchesDomain(host: string, domain: string): boolean {
  return host === domain || host.endsWith(`.${domain}`);
}

export function isBlockedUrl(url: string | URL): boolean {
  let host: string;
  try {
    host = new URL(url).hostname.toLowerCase();
  } catch {
    return false;
  }
  if (ALLOWED_DOMAINS.some(domain => matchesDomain(host, domain))) return false;
  return BLOCKED_DOMAINS.some(domain => matchesDomain(host, domain));
}

// Aborts requests to ad and tracking hosts. This saves RAM and CPU (fewer iframes, scripts and pixels) and
// lets the coupon page's `load` event fire sooner. Only matching requests are intercepted; all others pass
// through untouched.
export async function blockAdsAndTrackers(context: BrowserContext): Promise<void> {
  await context.route(isBlockedUrl, route => route.abort("blockedbyclient"));
}
