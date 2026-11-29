# VeyaWell — web

The landing site for the VeyaWell iPhone app. Next.js 15 (App Router), React 19, TypeScript, exported as a static site.

```bash
cd web
npm install
npm run dev        # http://localhost:3000
npm run build      # static site in web/out
npm run typecheck
```

## What's here

- `components/Auge.tsx` — the whole page. It is Construct's "Auge" site, made VeyaWell's: the head pitch, the light that pours
  down and the motion are the design's own (leave the physics); the words, colours and sections are the app's.
- `components/DriftSky.tsx` — the app's splash background (Drift: the night sky, moon, stars and ranges), painted on a canvas
  and drifting slowly. It sits under the hero, and is still for people who ask for reduced motion.
- `public/hero` — the look-up figure and its depth map (the hero's head turns with the pointer).
- `public/art` — the app's own art for the sources shelf; `public/art/fitness` — My Fitness's diet plates (from the app's
  `Assets.xcassets/Diet`) and its 3D Lotties (fitness challenges and fitness areas); `public/art/health` — the area and
  challenge Lotties on And much more's cards. All copied from `client/Sources/VeyaWell/Resources`.
- `public/screens` — real app screens for the "Inside the app" shelf.
- `app/icon.png`, `app/apple-icon.png`, `app/opengraph-image.png` — made from the app icon and the hero.

## Before launch

1. Put the App Store link in `APP_STORE_URL` (`app/page.tsx`). Every download button opens it.
2. Set the real domain in `SITE` (`app/layout.tsx`) and uncomment the `apple-itunes-app` line for Safari's app banner.

The site has no waitlist and no sign-up form: every call to action is the download.
