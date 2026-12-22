#!/usr/bin/env node
/**
 * Generates a VAPID key pair for the admin panel's Web Push.
 *
 *   node scripts/generate-vapid-keys.mjs
 *
 * The public key is committed in `admin/lib/push.ts` (`VAPID_PUBLIC_KEY`), where
 * the panel reads it: it is public by design, and committing it keeps the Pages
 * build free of a GitHub secret. The private key goes into the Edge Function
 * secrets and nowhere else:
 *
 *   supabase secrets set VAPID_PRIVATE_KEY=... VAPID_SUBJECT=mailto:you@example.com
 *
 * Rotating the pair invalidates every stored subscription: the panel notices the
 * key mismatch on the next visit and re-subscribes that device, so the owner only
 * has to open the panel once on each device after a rotation.
 *
 * No dependencies: WebCrypto is in Node 18+.
 */
import { webcrypto } from 'node:crypto';

const { subtle } = webcrypto;

const toBase64Url = (bytes) => Buffer.from(bytes).toString('base64url');

const pair = await subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
const publicKey = new Uint8Array(await subtle.exportKey('raw', pair.publicKey)); // 65 bytes, uncompressed
const privateJwk = await subtle.exportKey('jwk', pair.privateKey);

// The VAPID private key is the 32-byte scalar, not the whole JWK.
const privateKey = Buffer.from(privateJwk.d, 'base64url');

console.log(`VAPID_PUBLIC_KEY=${toBase64Url(publicKey)}`);
console.log(`VAPID_PRIVATE_KEY=${toBase64Url(privateKey)}`);
console.log('');
console.log('Panel (public, safe to commit): paste into admin/lib/push.ts');
console.log(`  VAPID_PUBLIC_KEY = '${toBase64Url(publicKey)}';`);
console.log('');
console.log('Edge Function secrets:');
console.log(`  supabase secrets set VAPID_PUBLIC_KEY=${toBase64Url(publicKey)} \\`);
console.log(`    VAPID_PRIVATE_KEY=${toBase64Url(privateKey)} \\`);
console.log('    VAPID_SUBJECT=mailto:you@example.com \\');
console.log('    PUSH_WEBHOOK_SECRET=$(openssl rand -hex 32)');
