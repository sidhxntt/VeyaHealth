/* The site's fixed facts, in one place: its address, and the app on the App Store. */

/** Where the site lives. robots.txt, the sitemap and the share image's links are built from it. */
export const SITE = "https://veya-health.netlify.app";

/** Veya Health's App Store id. */
export const APP_ID = "6842892933";

/** Every "Download" button opens this, in the same tab (in-app browsers such as Instagram's block new windows). */
export const APP_STORE_URL = `https://apps.apple.com/app/id${APP_ID}`;
