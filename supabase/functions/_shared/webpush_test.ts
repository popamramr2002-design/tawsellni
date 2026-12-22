// Checks the Web Push crypto against the published vectors, because a push
// payload that is encrypted slightly wrong fails silently: the push service
// accepts it, the phone drops it, and nothing anywhere says why.
//
//   deno test --allow-none supabase/functions/_shared/webpush_test.ts
//
// No network and no Deno.env: the module under test takes its keys as arguments.
import {
  base64UrlToBytes,
  bytesToBase64Url,
  concatBytes,
  encryptPayload,
  vapidAuthorization,
  type VapidConfig,
} from './webpush.ts';

const assertEquals = (actual: unknown, expected: unknown, label: string): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`${label}: expected ${b}, got ${a}`);
};

const encoder = new TextEncoder();
const decoder = new TextDecoder();

/** The example subscription from RFC 8291 §5. */
const RFC = {
  uaPublic: 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4',
  uaPrivate: 'q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94',
  auth: 'BTBZMqHH6r4Tts7J_aSIgg',
  asPublic: 'BP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A8',
  asPrivate: 'yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw',
  salt: 'DGv6ra1nlYgDCS1FRnbzlw',
  plaintext: 'When I grow up, I want to be a watermelon',
  record:
    'DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN',
};

/** Builds the ephemeral key pair from the RFC's own halves, so the salt and key match. */
async function rfcEphemeral(): Promise<CryptoKeyPair> {
  const publicKey = base64UrlToBytes(RFC.asPublic);
  const jwk: JsonWebKey = {
    kty: 'EC',
    crv: 'P-256',
    ext: true,
    d: RFC.asPrivate,
    x: bytesToBase64Url(publicKey.subarray(1, 33)),
    y: bytesToBase64Url(publicKey.subarray(33, 65)),
  };
  const privateKey = await crypto.subtle.importKey('jwk', jwk, { name: 'ECDH', namedCurve: 'P-256' }, false, [
    'deriveBits',
  ]);
  const raw = await crypto.subtle.importKey(
    'raw',
    publicKey,
    { name: 'ECDH', namedCurve: 'P-256' },
    true,
    [],
  );
  return { privateKey, publicKey: raw } as unknown as CryptoKeyPair;
}

/**
 * The receiving half, written straight from RFC 8188 §2.1 and RFC 8291 §3.4:
 * the same derivations in the other direction. It is here so a test can prove
 * the browser will be able to read what we send.
 */
async function decryptForTest(record: Uint8Array, uaPrivateKey: CryptoKey, authSecret: Uint8Array): Promise<string> {
  const salt = record.subarray(0, 16);
  const idLength = record[20];
  const asPublic = record.subarray(21, 21 + idLength);
  const ciphertext = record.subarray(21 + idLength);

  const uaPublicRaw = new Uint8Array(
    await crypto.subtle.exportKey('raw', await derivePublicFromPrivate(uaPrivateKey)),
  );
  const asKey = await crypto.subtle.importKey('raw', asPublic, { name: 'ECDH', namedCurve: 'P-256' }, false, []);
  const ecdhSecret = new Uint8Array(
    await crypto.subtle.deriveBits({ name: 'ECDH', public: asKey }, uaPrivateKey, 256),
  );

  const hmac = async (key: Uint8Array, data: Uint8Array): Promise<Uint8Array> => {
    const imported = await crypto.subtle.importKey('raw', key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    return new Uint8Array(await crypto.subtle.sign('HMAC', imported, data));
  };
  const expand = async (prk: Uint8Array, info: Uint8Array, length: number): Promise<Uint8Array> => {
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
  };

  const prkKey = await hmac(authSecret, ecdhSecret);
  const ikm = await expand(
    prkKey,
    concatBytes(encoder.encode('WebPush: info'), new Uint8Array([0]), uaPublicRaw, asPublic),
    32,
  );
  const prk = await hmac(salt, ikm);
  // RFC 8188 §2.2/§2.3: the info string carries its own 0x00 separator, then
  // the 0x01 counter byte of HKDF-Expand.
  const cek = await expand(prk, concatBytes(encoder.encode('Content-Encoding: aes128gcm'), new Uint8Array([0])), 16);
  const nonce = await expand(prk, concatBytes(encoder.encode('Content-Encoding: nonce'), new Uint8Array([0])), 12);

  const aesKey = await crypto.subtle.importKey('raw', cek, 'AES-GCM', false, ['decrypt']);
  const plaintext = new Uint8Array(
    await crypto.subtle.decrypt({ name: 'AES-GCM', iv: nonce, tagLength: 128 }, aesKey, ciphertext),
  );
  // Drop the 0x02 padding delimiter of the last record.
  const end = plaintext[plaintext.length - 1] === 2 ? plaintext.length - 1 : plaintext.length;
  return decoder.decode(plaintext.subarray(0, end));
}

async function derivePublicFromPrivate(privateKey: CryptoKey): Promise<CryptoKey> {
  const jwk = await crypto.subtle.exportKey('jwk', privateKey);
  return await crypto.subtle.importKey(
    'jwk',
    { kty: 'EC', crv: 'P-256', ext: true, x: jwk.x, y: jwk.y },
    { name: 'ECDH', namedCurve: 'P-256' },
    true,
    [],
  );
}

Deno.test('RFC 8291 §5: the record matches byte for byte', async () => {
  const record = await encryptPayload(RFC.uaPublic, RFC.auth, encoder.encode(RFC.plaintext), {
    salt: base64UrlToBytes(RFC.salt),
    ephemeralKeyPair: await rfcEphemeral(),
  });
  assertEquals(bytesToBase64Url(record), RFC.record, 'aes128gcm record');
});

Deno.test('a payload encrypted for a subscription decrypts back to the same JSON', async () => {
  // A fresh browser-side key pair, exactly what `pushManager.subscribe` makes.
  const uaKeys = (await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, true, [
    'deriveBits',
  ])) as CryptoKeyPair;
  const uaPublic = bytesToBase64Url(new Uint8Array(await crypto.subtle.exportKey('raw', uaKeys.publicKey)));
  const authSecret = crypto.getRandomValues(new Uint8Array(16));
  const payload = { title: 'كود دخول مطلوب — 01012345678', body: 'اضغط لفتح أكواد الدخول', url: 'otp/' };

  const record = await encryptPayload(uaPublic, bytesToBase64Url(authSecret), encoder.encode(JSON.stringify(payload)));
  const back = await decryptForTest(record, uaKeys.privateKey, authSecret);
  assertEquals(JSON.parse(back), payload, 'round trip');
});

Deno.test('the VAPID header is an ES256 JWT for the endpoint origin', async () => {
  const keys = (await crypto.subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, [
    'sign',
  ])) as CryptoKeyPair;
  const vapid: VapidConfig = {
    publicKey: bytesToBase64Url(new Uint8Array(await crypto.subtle.exportKey('raw', keys.publicKey))),
    privateKey: bytesToBase64Url(
      base64UrlToBytes((await crypto.subtle.exportKey('jwk', keys.privateKey)).d as string),
    ),
    subject: 'mailto:owner@example.com',
  };

  const header = await vapidAuthorization('https://fcm.googleapis.com/fcm/send/abc123', vapid, 1_700_000_000_000);
  const match = /^vapid t=([^,]+), k=(.+)$/.exec(header);
  if (!match) throw new Error(`unexpected header shape: ${header}`);

  const [headerPart, claimsPart, signaturePart] = match[1].split('.');
  assertEquals(JSON.parse(decoder.decode(base64UrlToBytes(headerPart))), { typ: 'JWT', alg: 'ES256' }, 'JWT header');
  assertEquals(
    JSON.parse(decoder.decode(base64UrlToBytes(claimsPart))),
    { aud: 'https://fcm.googleapis.com', exp: 1_700_000_000 + 12 * 60 * 60, sub: 'mailto:owner@example.com' },
    'JWT claims',
  );
  assertEquals(base64UrlToBytes(signaturePart).length, 64, 'raw r||s signature');
  assertEquals(match[2], vapid.publicKey, 'k parameter carries the public key');
});
