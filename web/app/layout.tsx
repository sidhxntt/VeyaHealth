import type { Metadata, Viewport } from "next";
import "@fontsource-variable/inter-tight";
import "@fontsource-variable/archivo/wdth.css";
import "./globals.css";
import { APP_ID, APP_STORE_URL, SITE } from "@/lib/site";

const TITLE = "Veya Health — Know what your body needs next";
const DESCRIPTION =
  "Veya Health analyses your labs, sleep, medicines, steps and symptoms together in one cross-metric Health Profile, and Care+ tells you exactly what to do next. For iPhone, works with Apple Health.";

export const metadata: Metadata = {
  metadataBase: new URL(SITE),
  title: { default: TITLE, template: "%s · Veya Health" },
  description: DESCRIPTION,
  applicationName: "Veya Health",
  keywords: ["health app", "cross-metric health report", "AI health assistant", "lab report reader", "health records", "Apple Health", "India health", "iPhone"],
  openGraph: { type: "website", siteName: "Veya Health", title: TITLE, description: DESCRIPTION, url: "/" },
  twitter: { card: "summary_large_image", title: TITLE, description: DESCRIPTION },
  // Safari on iPhone shows the App Store banner for it
  other: { "apple-itunes-app": `app-id=${APP_ID}` },
};

export const viewport: Viewport = { themeColor: "#04161D", colorScheme: "light" };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>
        {/* Browsers older than about 2022 (no container queries) can't lay the page out; they get the link plainly */}
        <p className="old-browser">Your browser is too old to show this page properly. <a href={APP_STORE_URL}>Get Veya Health on the App Store</a>.</p>
        {children}
      </body>
    </html>
  );
}
