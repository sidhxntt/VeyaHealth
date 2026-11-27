import type { Metadata } from "next";
import { DOCS, LegalPage } from "@/components/LegalPage";

export const metadata: Metadata = { title: "Privacy Policy", description: DOCS.find((d) => d.slug === "privacy")?.lead };

export default function Page() {
  return <LegalPage slug="privacy" />;
}
