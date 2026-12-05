import Site from "@/components/Site";
import StoreQr from "@/components/StoreQr";

/* The page is drawn in the browser (components/Site.tsx); the QR code for computers is drawn here, when the site is
   built, and handed to it. */
export default function Home() {
  return <Site qr={<StoreQr className="aug-qr-code" />} />;
}
