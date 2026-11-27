import type { Metadata } from "next";
import { DOCS, LegalPage } from "@/components/LegalPage";

export const metadata: Metadata = { title: "Medical Disclaimer", description: DOCS.find((d) => d.slug === "disclaimer")?.lead };

export default function Page() {
  return <LegalPage slug="disclaimer" />;
}
