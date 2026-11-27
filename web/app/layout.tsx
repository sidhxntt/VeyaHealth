import type { Metadata, Viewport } from "next";
import "@fontsource-variable/inter-tight";
import "@fontsource-variable/archivo/wdth.css";
import "./globals.css";

const SITE = "https://veyawell.app";
const TITLE = "VeyaWell — Know what your body needs next";
const DESCRIPTION =
  "VeyaWell analyses your labs, sleep, medicines, steps and symptoms together in one cross-metric Health Profile, and Care+ tells you exactly what to do next. For iPhone, works with Apple Health.";

export const metadata: Metadata = {
  metadataBase: new URL(SITE),
  title: { default: TITLE, template: "%s · VeyaWell" },
  description: DESCRIPTION,
  applicationName: "VeyaWell",
  keywords: ["health app", "cross-metric health report", "AI health assistant", "lab report reader", "health records", "Apple Health", "India health", "iPhone"],
  openGraph: { type: "website", siteName: "VeyaWell", title: TITLE, description: DESCRIPTION, url: "/" },
  twitter: { card: "summary_large_image", title: TITLE, description: DESCRIPTION },
  // When the app is live, add its id so Safari shows the App Store banner:
  // other: { "apple-itunes-app": "app-id=YOUR_APP_ID" },
};

export const viewport: Viewport = { themeColor: "#04161D", colorScheme: "light" };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
