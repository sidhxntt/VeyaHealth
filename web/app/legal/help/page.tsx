import type { Metadata } from "next";
import { DOCS, LegalPage } from "@/components/LegalPage";

export const metadata: Metadata = { title: "Help & Support", description: DOCS.find((d) => d.slug === "help")?.lead };

export default function Page() {
  return <LegalPage slug="help" />;
}
