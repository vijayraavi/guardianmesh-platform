import type { NextConfig } from "next";

// Static export (AB#926): `next build` writes plain HTML/CSS/JS to ./out,
// which Azure Static Web Apps Free can host without a server runtime.
const nextConfig: NextConfig = {
  output: "export",
  images: { unoptimized: true },
  trailingSlash: true,
  reactStrictMode: true,
};

export default nextConfig;
