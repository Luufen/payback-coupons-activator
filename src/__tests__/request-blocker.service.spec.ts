import { test, expect } from "./fixtures/chrome.fixture";
import { blockAdsAndTrackers, isBlockedUrl } from "../services/request-blocker.service";

test.describe("isBlockedUrl", () => {
  test("blocks ad and tracking hosts and their subdomains", () => {
    expect(isBlockedUrl("https://securepubads.g.doubleclick.net/tag/js/gpt.js")).toBe(true);
    expect(isBlockedUrl("https://www.googletagmanager.com/gtm.js?id=GTM-X")).toBe(true);
    expect(isBlockedUrl("https://connect.facebook.net/en_US/fbevents.js")).toBe(true);
    expect(isBlockedUrl("https://DE.IOAM.DE/tx.io")).toBe(true);
  });

  test("never blocks PayBack or Cloudflare", () => {
    expect(isBlockedUrl("https://www.payback.de/coupons")).toBe(false);
    expect(isBlockedUrl("https://challenges.cloudflare.com/turnstile/v0/api.js")).toBe(false);
    expect(isBlockedUrl("https://static.cloudflareinsights.com/beacon.min.js")).toBe(false);
  });

  test("does not match look-alike hosts or invalid URLs", () => {
    expect(isBlockedUrl("https://notdoubleclick.net/")).toBe(false);
    expect(isBlockedUrl("https://www.facebook.net/")).toBe(false);
    expect(isBlockedUrl("not a url")).toBe(false);
  });
});

test("aborts blocked requests and lets all others through", async ({ browser }) => {
  const context = await browser.newContext();
  // Serves every https request locally, so the test never reaches the network.
  await context.route(/^https:\/\//, route =>
    route.fulfill({ status: 200, contentType: "text/html", body: "<!doctype html><title>ok</title>" }),
  );
  await blockAdsAndTrackers(context);

  const page = await context.newPage();
  await page.goto("https://www.payback.de/");
  const results = await page.evaluate(async () => {
    const probe = (url: string) =>
      fetch(url, { mode: "no-cors" }).then(
        () => "ok",
        () => "blocked",
      );
    return {
      payback: await probe("https://www.payback.de/api"),
      cloudflare: await probe("https://challenges.cloudflare.com/turnstile/v0/api.js"),
      ad: await probe("https://securepubads.g.doubleclick.net/gpt.js"),
    };
  });
  await context.close();

  expect(results).toEqual({ payback: "ok", cloudflare: "ok", ad: "blocked" });
});
