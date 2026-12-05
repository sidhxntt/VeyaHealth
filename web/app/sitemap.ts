import type { MetadataRoute } from "next";
import { DOCS, UPDATED } from "@/components/LegalPage";
import { SITE } from "@/lib/site";

/* Written to out/sitemap.xml when the site is built: the page, and each legal page (dated by its own update). */
export const dynamic = "force-static";

export default function sitemap(): MetadataRoute.Sitemap {
  const date = new Date(`${UPDATED} UTC`);
  const legal = Number.isNaN(date.getTime()) ? undefined : date;
  return [
    { url: `${SITE}/`, changeFrequency: "monthly", priority: 1 },
    ...DOCS.map((d) => ({ url: `${SITE}/legal/${d.slug}`, lastModified: legal, changeFrequency: "yearly" as const, priority: 0.4 })),
  ];
}
