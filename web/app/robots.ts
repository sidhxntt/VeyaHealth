import type { MetadataRoute } from "next";
import { SITE } from "@/lib/site";

/* Written to out/robots.txt when the site is built: everything may be read, and here's the sitemap. */
export const dynamic = "force-static";

export default function robots(): MetadataRoute.Robots {
  return { rules: [{ userAgent: "*", allow: "/" }], sitemap: `${SITE}/sitemap.xml` };
}
