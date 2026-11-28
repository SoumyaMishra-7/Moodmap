import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  images: { unoptimized: true },
  ...(process.env.MOODMAP_STANDALONE === "1" && { output: "standalone" }),
};

export default nextConfig;
