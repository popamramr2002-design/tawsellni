/** @type {import('next').NextConfig} */
const isExport = process.env.GITHUB_PAGES === 'true';

// The path the panel is served from. '' on the Freebuff deployment, '/tawsellni'
// for the GitHub Pages export. scripts/generate-pwa.mjs applies the same rule to
// the manifest, and lib/pwa.ts reads it back through `env` below.
const basePath = isExport ? '/tawsellni' : '';

const nextConfig = {
  reactStrictMode: true,
  // The PWA files (manifest, service worker, icons) are absolute paths, so the
  // build has to know which base path it is served from.
  env: { NEXT_PUBLIC_BASE_PATH: basePath },
  turbopack: {},
  output: isExport ? 'export' : undefined,
  basePath,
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
