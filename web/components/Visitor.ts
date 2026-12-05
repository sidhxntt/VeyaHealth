"use client";
// Who's visiting, as far as the page needs to know: what they're on (the app is for iPhone only, so Android gets a
// plain note and a computer gets a code to scan) and whether they're in India (the help line on Mind is India's).
// Worked out in the browser after the page loads; the exported HTML is the iPhone-in-India page, which is most
// visitors, so nothing jumps for them.

import { useEffect, useState } from "react";

export type Device = "iphone" | "ipad" | "android" | "phone" | "computer";
export type Visitor = { device: Device; india: boolean; canCall: boolean };

/** iPhone and iPod; iPad, including iPadOS that says it's a Mac; Android; any other phone; else a computer. */
export function deviceOf(ua: string, touchPoints: number): Device {
  if (/iPhone|iPod/i.test(ua)) return "iphone";
  if (/iPad/i.test(ua) || (/Macintosh/i.test(ua) && touchPoints > 1)) return "ipad";
  if (/Android/i.test(ua)) return "android";
  if (/Mobi|Windows Phone|BlackBerry|Opera Mini/i.test(ua)) return "phone";
  return "computer";
}

/** India by the clock's time zone (Asia/Kolkata, or its old name), or by a language set for India (en-IN, hi-IN…). */
export function inIndia(timeZone: string, languages: readonly string[]): boolean {
  if (timeZone === "Asia/Kolkata" || timeZone === "Asia/Calcutta") return true;
  return languages.some((l) => /-IN$/i.test(l));
}

/** null until the page has loaded in the browser (the exported HTML, and the first render, assume an iPhone in India). */
export function useVisitor(): Visitor | null {
  const [visitor, setVisitor] = useState<Visitor | null>(null);
  useEffect(() => {
    const device = deviceOf(navigator.userAgent, navigator.maxTouchPoints ?? 0);
    let zone = "";
    try { zone = Intl.DateTimeFormat().resolvedOptions().timeZone ?? ""; } catch { /* no Intl: go by language */ }
    const langs = navigator.languages?.length ? navigator.languages : [navigator.language ?? ""];
    setVisitor({ device, india: inIndia(zone, langs), canCall: device === "iphone" || device === "android" || device === "phone" });
  }, []);
  return visitor;
}
