"use client";

import Auge from "@/components/Auge";
import SoundToggle from "@/components/SoundToggle";

/** Set this to the App Store link once the app is live. Every "Download" button opens it. */
const APP_STORE_URL = "https://apps.apple.com/app/idYOUR_APP_ID";

export default function Home() {
  return (
    <main>
      <Auge
        flow
        onCta={(which) => {
          if (which === "start") window.open(APP_STORE_URL, "_blank", "noopener,noreferrer");
          else document.getElementById("inside")?.scrollIntoView({ behavior: "smooth", block: "start" });
        }}
      />
      <SoundToggle />
    </main>
  );
}
