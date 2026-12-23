// The login code, in one place.
//
// It is six digits: the owner reads it off the dashboard and types it into
// WhatsApp by hand, so it has to be short enough to pass on and long enough that
// guessing it is hopeless — as long as guessing is *limited*. That is the other
// half of this change: `login_guard.ts` counts the guesses.
//
// Six digits is 1,000,000 possibilities. With five wrong tries per number per
// fifteen minutes (and twenty per IP), the chance of hitting a live code is
// around 1 in 200,000 per window, and the code itself dies after five minutes.

/** The code the app asks for and the server issues. */
export const OTP_LENGTH = 6;

/** Six digits, nothing else: a code pasted with spaces or a stray letter is not one. */
export function isOtpCode(value: string): boolean {
  return new RegExp(`^\\d{${OTP_LENGTH}}$`).test(value);
}

/**
 * A code from the platform's cryptographic random source.
 *
 * `Math.random()` was what the four-digit code used. It is not a CSPRNG, and the
 * seed of a V8 instance can be recovered from a handful of outputs, which is a
 * poor foundation for a value whose whole job is to be unguessable. Rejection
 * sampling keeps every code equally likely instead of bending the tail of the
 * range into the last few values.
 */
export function generateOtpCode(length: number = OTP_LENGTH): string {
  const max = 10 ** length;
  const limit = Math.floor(0x100000000 / max) * max; // largest exact multiple below 2^32
  const buffer = new Uint32Array(1);
  let value: number;
  do {
    crypto.getRandomValues(buffer);
    value = buffer[0];
  } while (value >= limit);
  return String(value % max).padStart(length, '0');
}

/** SHA-256, lowercase hex — the form `otp_requests.code_hash` stores. */
export async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value));
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

/**
 * The hash a code is stored and checked under.
 *
 * The phone is part of the input, so a hash lifted from one row cannot be
 * replayed against another number; the pepper is the secret that makes the
 * stored column useless without the server's environment.
 */
export function hashOtpCode(phone: string, code: string, pepper: string): Promise<string> {
  return sha256Hex(`${phone}:${code}:${pepper}`);
}

/**
 * Whether a code is too obvious to be somebody's password.
 *
 * This guards the *password* (eight digits), not the issued code: the code is
 * random, but a person choosing "00000000" or "12345678" has chosen the first
 * entry of every guessing list. Rejecting them is a kindness, said out loud, not
 * a silent refusal.
 */
export function weakPasswordReason(code: string): 'repeated' | 'sequence' | null {
  if (/^(\d)\1+$/.test(code)) return 'repeated';
  const digits = code.split('').map(Number);
  const up = digits.every((d, i) => i === 0 || d === digits[i - 1] + 1);
  const down = digits.every((d, i) => i === 0 || d === digits[i - 1] - 1);
  return up || down ? 'sequence' : null;
}
