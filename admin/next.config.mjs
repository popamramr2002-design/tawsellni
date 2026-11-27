/** @type {import('next').NextConfig} */
const nextConfig = {
  reactStrictMode: true,
  // The dashboard talks to Supabase directly from the browser with the public anon key;
  // row level security limits every query to admin accounts.
  eslint: { ignoreDuringBuilds: true },
  images: {
    // Business logos and service artwork live in Supabase Storage buckets whose
    // public URLs are `https://<project>.supabase.co/storage/v1/object/public/...`.
    remotePatterns: [{ protocol: 'https', hostname: '**.supabase.co' }],
  },
};

export default nextConfig;
