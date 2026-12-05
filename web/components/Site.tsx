"use client";

import type { ReactNode } from "react";
import Auge from "./Auge";
import SoundToggle from "./SoundToggle";
import { APP_STORE_URL } from "@/lib/site";

/* The landing page. Every download button goes to the App Store in the same tab: the big ones are real links (they
   work with JavaScript off), the small ones (the menu's, the round phone button, the Health Profile's) go there from
   here. A new window is never opened, since Instagram's, WhatsApp's and other in-app browsers block it. */
export default function Site({ qr }: { qr?: ReactNode }) {
  return (
    <main>
      <Auge
        flow
        store={APP_STORE_URL}
        qr={qr}
        onCta={(which) => {
          if (which === "start") window.location.href = APP_STORE_URL;
          else document.getElementById("inside")?.scrollIntoView({ behavior: "smooth", block: "start" });
        }}
      />
      <SoundToggle />
    </main>
  );
}
