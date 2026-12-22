/**
 * The admin panel's install paths, in one place.
 *
 * `NEXT_PUBLIC_BASE_PATH` comes from `env` in next.config.mjs, which reads the
 * same `basePath` the panel is built with ('' on the Freebuff deployment,
 * '/tawsellni' for the GitHub Pages export). Everything the PWA needs — the
 * manifest link, the icons, the service worker and its scope — is derived from
 * it here, so a build can never point the manifest at a path it is not served
 * from.
 */
const RAW = process.env.NEXT_PUBLIC_BASE_PATH ?? '';

/** '' at the domain root, '/tawsellni' on GitHub Pages. No trailing slash. */
export const BASE_PATH = RAW.replace(/\/+$/, '');

/** The scope the installed app owns: always ends with a slash. */
export const APP_SCOPE = `${BASE_PATH}/`;

export const MANIFEST_PATH = `${BASE_PATH}/manifest.webmanifest`;
export const SERVICE_WORKER_PATH = `${BASE_PATH}/sw.js`;

/** Absolute URL of one icon in public/icons/. */
export const iconPath = (name: string): string => `${BASE_PATH}/icons/${name}`;
