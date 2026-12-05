# Veya Health — web

The landing site for the Veya Health iPhone app. Next.js 15 (App Router), React 19, TypeScript, exported as a static site.

```bash
cd web
npm install
npm run dev        # http://localhost:3000
npm run build      # static site in web/out
npm run typecheck
```

## What's here

- `app/page.tsx` → `components/Site.tsx` → `components/Auge.tsx`: the page. `lib/site.ts` holds the site's address and
  the App Store link (`APP_STORE_URL`); every download button goes there in the same tab, since in-app browsers
  (Instagram, WhatsApp) block new windows. The big buttons are real links, so they work with JavaScript off.
- `components/Visitor.ts` — what the visitor is on and whether they're in India (by time zone or an `-IN` language),
  worked out after load. Android gets "iPhone only", a computer gets a QR code by the last download button, and Mind's
  help line is Tele-MANAS (14416, a `tel:` link only on a phone) in India and findahelpline.com elsewhere.
- `components/StoreQr.tsx` — that QR code, drawn at build time with the `qrcode` package (a server component, so
  nothing reaches the browser and no outside service is used).
- `app/not-found.tsx` (exported as `404.html`), `app/robots.ts` and `app/sitemap.ts` (exported as `robots.txt` and
  `sitemap.xml`, built from `SITE`).
- `components/Auge.tsx` — the whole page. It is Construct's "Auge" site, made Veya Health's: the head pitch, the light that pours
  down and the motion are the design's own (leave the physics); the words, colours and sections are the app's.
- `components/DriftSky.tsx` — the app's splash background (Drift: the night sky, moon, stars and ranges), painted on a canvas
  and drifting slowly. It sits under the hero, and is still for people who ask for reduced motion.
- `public/hero` — the look-up figure and its depth map (the hero's head turns with the pointer).
- `public/art` — the app's own art for the sources shelf; `public/art/fitness` — My Fitness's diet plates (from the app's
  `Assets.xcassets/Diet`); `public/art/health` — the area and
  challenge Lotties on And much more's cards. All copied from `client/Sources/VeyaHealth/Resources`.
- `public/screens` — real app screens for the "Inside the app" shelf.
- `app/icon.png`, `app/apple-icon.png`, `app/opengraph-image.png` — made from the app icon and the hero.

## Before launch

- If the site moves to its own domain, change `SITE` in `lib/site.ts` (robots.txt, the sitemap and the share links
  follow it).
- What the site says the app reads from Apple Health (sleep, steps, resting heart rate; food and weigh-ins both ways)
  must match the app. Active calories, workouts and other vitals are marked "coming soon" until the app reads them.

## Browsers

The page is laid out with container queries and container units (Safari 16, Chrome 105, Firefox 110 and later, so
every iPhone that can run the app). Older browsers get a plain line at the top with the App Store link, since the
page under it won't lay out right. Where CSS `zoom` is missing (Firefox before 126) Care+'s talk box is scaled with a transform instead,
and How it works' stack is simply left at its own size.

The site has no waitlist and no sign-up form: every call to action is the download.
