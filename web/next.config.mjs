/** Veya Health's landing site: a static export (`npm run build` writes ./out), so it can live on any static host. */
const nextConfig = {
  output: "export",
  images: { unoptimized: true },
  reactStrictMode: true,
};

export default nextConfig;
