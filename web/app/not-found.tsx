import type { Metadata } from "next";
import Link from "next/link";
import ClayWord from "@/components/ClayWord";
import { APP_STORE_URL } from "@/lib/site";

/* A wrong address: the legal pages' night (the same ground, the clay word, the lilac accent), saying so plainly and
   offering the way back and the download. Exported as out/404.html, which Netlify serves for any missing page. */
export const metadata: Metadata = { title: "Page not found", robots: { index: false } };

export default function NotFound() {
  return (
    <main className="nf">
      <style>{css}</style>
      <Link href="/" className="nf-home" aria-label="Veya Health, home">
        <ClayWord className="nf-word" />
      </Link>
      <div className="nf-body">
        <p className="nf-k">404</p>
        <h1>This page isn&rsquo;t here.</h1>
        <p className="nf-lead">The link may be old, or have a typo in it. Everything about Veya Health is on the home page.</p>
        <div className="nf-btns">
          <Link href="/" className="nf-btn nf-main">Back to the site</Link>
          <a href={APP_STORE_URL} className="nf-btn">Download for iPhone</a>
        </div>
        <p className="nf-more">
          Looking for something else? <Link href="/legal/help">Help</Link> · <Link href="/legal/privacy">Privacy</Link> · <Link href="/legal/terms">Terms</Link>
        </p>
      </div>
    </main>
  );
}

const css = `
.nf{min-height:100svh;display:flex;flex-direction:column;padding:28px 24px 48px;color:#f3f7f8;
  background:radial-gradient(70% 50% at 80% 0%,#0b3440 0%,#06202a 40%,#04161d 100%);
  font-family:var(--font-sans),ui-sans-serif,system-ui,sans-serif;-webkit-font-smoothing:antialiased}
.nf-home{align-self:flex-start;display:inline-block;text-decoration:none;color:inherit;max-width:760px;width:100%;margin:0 auto}
.nf-word{font-size:34px}
.nf-body{flex:1;display:flex;flex-direction:column;justify-content:center;max-width:760px;width:100%;margin:0 auto;padding:64px 0}
.nf-k{margin:0;font-size:13px;font-weight:500;letter-spacing:.04em;text-transform:uppercase;color:#c4b6f6}
.nf h1{margin:14px 0 0;font-size:clamp(44px,8vw,84px);font-weight:500;letter-spacing:-.05em;line-height:.95}
.nf-lead{margin:24px 0 0;max-width:560px;font-size:19px;line-height:1.55;color:rgba(243,247,248,.78)}
.nf-btns{margin-top:36px;display:flex;flex-wrap:wrap;gap:12px}
.nf-btn{display:inline-flex;align-items:center;height:52px;padding:0 24px;border-radius:26px;font-size:16px;font-weight:600;text-decoration:none;
  color:#f3f7f8;background:rgba(255,255,255,.1);box-shadow:inset 0 0 0 1px rgba(255,255,255,.22);transition:transform .25s cubic-bezier(.3,1.4,.5,1),background-color .2s}
.nf-btn:hover{transform:translateY(-2px);background:rgba(255,255,255,.16)}
.nf-main,.nf-main:hover{background:#f3f7f8;color:#131316;box-shadow:none}
.nf a:focus-visible{outline:2px solid #f3f7f8;outline-offset:3px;border-radius:26px}
.nf-more{margin:40px 0 0;font-size:14px;line-height:1.6;color:rgba(243,247,248,.55)}
.nf-more a{color:#c4b6f6;text-decoration:none}
.nf-more a:hover{text-decoration:underline}
@media (max-width:640px){.nf-word{font-size:26px}.nf-lead{font-size:17px}.nf-btn{flex:1;justify-content:center}}
@media (prefers-reduced-motion:reduce){.nf-btn{transition:none}.nf-btn:hover{transform:none}}
`;
