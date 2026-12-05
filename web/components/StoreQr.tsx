// The App Store link as a QR code, for visitors on a computer: they point their iPhone's camera at it. Drawn when the
// site is built (this is a server component, so the `qrcode` package never reaches the browser) as one SVG path, dark
// squares on white with the four-module quiet zone scanners need. No outside service is asked for it.

import QRCode from "qrcode";
import { APP_STORE_URL } from "@/lib/site";

export default function StoreQr({ className, url = APP_STORE_URL }: { className?: string; url?: string }) {
  const { modules } = QRCode.create(url, { errorCorrectionLevel: "M" });
  const n = modules.size, quiet = 4, side = n + quiet * 2;
  let d = "";
  for (let r = 0; r < n; r++) {
    for (let c = 0; c < n; c++) {
      if (modules.get(r, c)) d += `M${c + quiet} ${r + quiet}h1v1h-1z`;
    }
  }
  return (
    <svg className={className} viewBox={`0 0 ${side} ${side}`} shapeRendering="crispEdges" role="img" aria-label="QR code for Veya Health on the App Store">
      <rect width={side} height={side} fill="#fff" />
      <path d={d} fill="#04161d" />
    </svg>
  );
}
