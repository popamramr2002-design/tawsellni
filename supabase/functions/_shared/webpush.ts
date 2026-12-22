// Web Push for the admin panel — VAPID (RFC 8292) + aes128gcm (RFC 8291).
//
// Why this file exists instead of `npm:web-push`: the npm package sends through
// `node:https`, and the Edge Runtime's outbound path is `fetch`. Everything here
// is WebCrypto plus fetch, so it runs unchanged in the Edge Runtime, in Deno, and
// in Node 22 (which is how it is tested — see webpush_test.ts).
//
// Nothing in this file reads Deno.env: the caller passes the VAPID key pair, so
// the crypto is testable without a runtime.
//
// Record layout (aes128gcm, RFC 8188 §2.1):
//   salt(16) | rs(4, big endian) | idlen(1) | keyid(idlen) | ciphertext
// where keyid is the ephemeral P-256 public key and the plaintext carries the
// 0x02 "last record" delimiter that RFC 8188 §2 requires.

const encoder = new TextEncoder();

/** A browser's PushSubscription, as the database stores it. */
export type PushTarget = {
  endpoint: string;
  /** base64url, 65-byte uncompressed P-256 point */
  p256dh: string;
  /** base64url, 16-byte auth secret */
  auth: string;
};

export type VapidConfig = {
  /** base64url, 65-byte uncompressed P-256 point */
  publicKey: string;
  /** base64url, 32-byte private scalar */
  privateKey: string;
  /** `mailto:` address or https URL identifying the sender to the push service */
  subject: string;
};

export type PushResult = {
  ok: boolean;
  status: number;
  /** 404/410: the browser threw the subscription away. The row is dead. */
  gone: boolean;
  error?: string;
};

/* --------------------------------------------------------------- base64url */

export function base64UrlToBytes(value: string): Uint8Array {
  const normalised = value.replace(/-/g, '+').replace(/_/g, '/');
  const padded = normalised + '='.repeat((4 - (normalised.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

export function bytesToBase64Url(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i += 1) binary += String.fromCharCode(bytes[i]);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function concatBytes(...parts: Uint8Array[]): Uint8Array {
  const total = parts.reduce((sum, part) => sum + part.length, 0);
  const out = new Uint8Array(total);
  let offset = 0;
  for (const part of parts) {
    out.set(part, offset);
    offset += part.length;
  }
  return out;
}

/* -------------------------------------------------------------------- HKDF */

async function hmac(keyBytes: Uint8Array, data: Uint8Array): Promise<Uint8Array> {
  const key = await crypto.subtle.importKey('raw', keyBytes, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const signature = await crypto.subtle.sign('HMAC', key, data);
  return new Uint8Array(signature);
}

/** HKDF-Extract (RFC 5869 §2.2): one HMAC over the input keying material. */
export function hkdfExtract(salt: Uint8Array, ikm: Uint8Array): Promise<Uint8Array> {
  return hmac(salt, ikm);
}

/** HKDF-Expand (RFC 5869 §2.3). */
export async function hkdfExpand(prk: Uint8Array, info: Uint8Array, length: number): Promise<Uint8Array> {
  const out = new Uint8Array(length);
  let block = new Uint8Array(0);
  let offset = 0;
  let counter = 1;
  while (offset < length) {
    block = await hmac(prk, concatBytes(block, info, new Uint8Array([counter])));
    const take = Math.min(block.length, length - offset);
    out.set(block.subarray(0, take), offset);
    offset += take;
    counter += 1;
  }
  return out;
}

/* ------------------------------------------------------- payload encryption */

export type EncryptOptions = {
  /** Fixed salt for tests. Random 16 bytes when omitted. */
  salt?: Uint8Array;
  /** Fixed ephemeral key pair for tests. Generated when omitted. */
  ephemeralKeyPair?: CryptoKeyPair;
};

/**
 * Encrypts one push payload for one subscription (RFC 8291 §3.4).
 *
 * The returned bytes are the whole request body: the receiver derives the same
 * key material from its private key and the auth secret, and AES-128-GCM
 * authenticates the record.
 */
export async function encryptPayload(
  p256dh: string,
  auth: string,
  payload: Uint8Array,
  options: EncryptOptions = {},
): Promise<Uint8Array> {
  const uaPublic = base64UrlToBytes(p256dh);
  if (uaPublic.length !== 65 || uaPublic[0] !== 4) throw new Error('p256dh_invalid');

  const authSecret = base64UrlToBytes(auth);
  if (authSecret.length < 16) throw new Error('auth_secret_invalid');

  const salt = options.salt ?? crypto.getRandomValues(new Uint8Array(16));
  const pair =
    options.ephemeralKeyPair ??
    ((await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, ['deriveBits'])) as CryptoKeyPair);

  const asPublic = new Uint8Array(await crypto.subtle.exportKey('raw', pair.publicKey));

  const uaKey = await crypto.subtle.importKey(
    'raw',
    uaPublic,
    { name: 'ECDH', namedCurve: 'P-256' },
    false,
    [],
  );
  const ecdhSecret = new Uint8Array(
    await crypto.subtle.deriveBits({ name: 'ECDH', public: uaKey }, pair.privateKey, 256),
  );

  // PRK_key = HKDF-Extract(auth_secret, ecdh_secret)
  const prkKey = await hkdfExtract(authSecret, ecdhSecret);
  // IKM = HKDF-Expand(PRK_key, "WebPush: info" || 0x00 || ua_public || as_public, 32)
  const ikm = await hkdfExpand(
    prkKey,
    concatBytes(encoder.encode('WebPush: info'), new Uint8Array([0]), uaPublic, asPublic),
    32,
  );
  // PRK = HKDF-Extract(salt, IKM)
  const prk = await hkdfExtract(salt, ikm);
  // The trailing 0x00 is the HKDF info separator from RFC 8188 §2.2/§2.3; the
  // 0x01 is the T(1) counter byte of HKDF-Expand. Leaving the 0x00 out yields a
  // different key, which the push service accepts and the phone then rejects.
  const cek = await hkdfExpand(
    prk,
    concatBytes(encoder.encode('Content-Encoding: aes128gcm'), new Uint8Array([0])),
    16,
  );
  const nonce = await hkdfExpand(
    prk,
    concatBytes(encoder.encode('Content-Encoding: nonce'), new Uint8Array([0])),
    12,
  );

  // 0x02 marks the final record; without it a strict receiver rejects the push.
  const plaintext = concatBytes(payload, new Uint8Array([2]));

  const aesKey = await crypto.subtle.importKey('raw', cek, 'AES-GCM', false, ['encrypt']);
  const ciphertext = new Uint8Array(
    await crypto.subtle.encrypt({ name: 'AES-GCM', iv: nonce, tagLength: 128 }, aesKey, plaintext),
  );

  // rs = 4096: the record size the receiver uses to slice the body.
  const recordSize = new Uint8Array([0x00, 0x00, 0x10, 0x00]);
  return concatBytes(salt, recordSize, new Uint8Array([asPublic.length]), asPublic, ciphertext);
}

/* -------------------------------------------------------------------- VAPID */

/** Imports the VAPID private scalar as an ECDSA key, rebuilding the JWK from both halves. */
async function importVapidKey(vapid: VapidConfig): Promise<CryptoKey> {
  const publicKey = base64UrlToBytes(vapid.publicKey);
  if (publicKey.length !== 65 || publicKey[0] !== 4) throw new Error('vapid_public_key_invalid');

  const privateKey = base64UrlToBytes(vapid.privateKey);
  if (privateKey.length !== 32) throw new Error('vapid_private_key_invalid');

  return await crypto.subtle.importKey(
    'jwk',
    {
      kty: 'EC',
      crv: 'P-256',
      ext: true,
      d: bytesToBase64Url(privateKey),
      x: bytesToBase64Url(publicKey.subarray(1, 33)),
      y: bytesToBase64Url(publicKey.subarray(33, 65)),
    },
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );
}

/**
 * The `Authorization` header for one push service (RFC 8292 §3).
 *
 * `aud` is the endpoint's origin, not the full URL: a token minted for one push
 * service is rejected by another.
 */
export async function vapidAuthorization(
  endpoint: string,
  vapid: VapidConfig,
  now: number = Date.now(),
): Promise<string> {
  const audience = new URL(endpoint).origin;
  const header = bytesToBase64Url(encoder.encode(JSON.stringify({ typ: 'JWT', alg: 'ES256' })));
  const claims = bytesToBase64Url(
    encoder.encode(
      JSON.stringify({
        aud: audience,
        // 12 hours: short enough to stay inside every push service's 24h cap,
        // long enough that a clock skew of minutes never matters.
        exp: Math.floor(now / 1000) + 12 * 60 * 60,
        sub: vapid.subject,
      }),
    ),
  );
  const signingInput = `${header}.${claims}`;
  const key = await importVapidKey(vapid);
  // WebCrypto returns the raw 64-byte r||s pair, which is exactly what JWS wants.
  const signature = new Uint8Array(
    await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, encoder.encode(signingInput)),
  );
  return `vapid t=${signingInput}.${bytesToBase64Url(signature)}, k=${vapid.publicKey}`;
}

/* -------------------------------------------------------------------- send */

export type SendOptions = {
  /** Seconds the push service keeps the message for a device that is offline. */
  ttlSeconds?: number;
  timeoutMs?: number;
};

/**
 * Sends one notification to one subscription.
 *
 * Never throws for a push-service refusal: the caller decides what to do with
 * `gone` (delete the row) versus a transient failure (keep it, record the error).
 */
export async function sendPush(
  target: PushTarget,
  payload: unknown,
  vapid: VapidConfig,
  options: SendOptions = {},
): Promise<PushResult> {
  let body: Uint8Array;
  let authorization: string;
  try {
    body = await encryptPayload(target.p256dh, target.auth, encoder.encode(JSON.stringify(payload)));
    authorization = await vapidAuthorization(target.endpoint, vapid);
  } catch (error) {
    return { ok: false, status: 0, gone: false, error: error instanceof Error ? error.message : 'encrypt_failed' };
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), options.timeoutMs ?? 10_000);
  try {
    const response = await fetch(target.endpoint, {
      method: 'POST',
      headers: {
        Authorization: authorization,
        'Content-Encoding': 'aes128gcm',
        'Content-Type': 'application/octet-stream',
        TTL: String(options.ttlSeconds ?? 600),
        // The owner wants this now, not when the phone next feels like it.
        Urgency: 'high',
      },
      body,
      signal: controller.signal,
    });

    if (response.ok) return { ok: true, status: response.status, gone: false };

    // Read a short slice of the body for the log; push services answer with text.
    let detail = '';
    try {
      detail = (await response.text()).slice(0, 200);
    } catch {
      detail = '';
    }
    return {
      ok: false,
      status: response.status,
      gone: response.status === 404 || response.status === 410,
      error: detail || `http_${response.status}`,
    };
  } catch (error) {
    return {
      ok: false,
      status: 0,
      gone: false,
      error: error instanceof Error ? error.message : 'network_error',
    };
  } finally {
    clearTimeout(timer);
  }
}
