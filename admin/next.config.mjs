/** @type {import('next').NextConfig} */
const isExport = process.env.GITHUB_PAGES === 'true';
const nextConfig = {
  reactStrictMode: true,
  turbopack: {},
  output: isExport ? 'export' : undefined,
  basePath: isExport ? '/tawsellni' : '',
  trailingSlash: isExport,
  eslint: { ignoreDuringBuilds: true },
  images: {
    unoptimized: isExport,
    // Business logos and service artwork live in Supabase Storage buckets whose
    // public URLs are `https://<project>.supabase.co/storage/v1/object/public/...`.
    remotePatterns: [{ protocol: 'https', hostname: '**.supabase.co' }],
  },
};

export default nextConfig;
