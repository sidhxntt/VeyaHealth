import type { Metadata } from "next";
import { DOCS, LegalPage } from "@/components/LegalPage";

export const metadata: Metadata = { title: "Terms of Service", description: DOCS.find((d) => d.slug === "terms")?.lead };

export default function Page() {
  return <LegalPage slug="terms" />;
}
