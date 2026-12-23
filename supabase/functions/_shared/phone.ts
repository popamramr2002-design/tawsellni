// One spelling of an Egyptian number, and the account it belongs to.
//
// Every phone account in this project is a Supabase Auth user whose email is the
// number at a reserved domain: Supabase has no phone+password sign-in, so the
// email is the handle the password hangs on. The mapping lives here, in one
// place, because `request-otp`, `verify-otp` and `login-with-password` must agree
// about it exactly — two spellings would create two accounts for one person.

/** The domain that marks a phone account. Never receives mail. */
export const PHONE_EMAIL_DOMAIN = 'phone.tawsellni.app';

/**
 * International form, digits only: `201012345678`.
 *
 * Accepts what a person types (`01012345678`, `+20 101 234 5678`, `1012345678`)
 * and returns one form, or null when it is not an Egyptian mobile.
 */
export function normalisePhone(raw: string): string | null {
  const digits = raw.replace(/[^\d]/g, '');
  let national: string | null = null;
  if (digits.startsWith('20') && digits.length === 12) national = digits.slice(2);
  else if (digits.startsWith('0') && digits.length === 11) national = digits.slice(1);
  else if (digits.length === 10) national = digits;

  // An Egyptian mobile is ten significant digits starting with 1 (010, 011,
  // 012, 015). Anything else is a landline or a typo, and accepting it would
  // create an account nobody can receive a code on.
  if (national === null || !/^1\d{9}$/.test(national)) return null;
  return `20${national}`;
}

/** The Auth email of a phone account. Input must already be normalised. */
export function phoneEmail(phone: string): string {
  return `${phone}@${PHONE_EMAIL_DOMAIN}`;
}

/** The password length the app asks for and the server accepts. */
export const PASSWORD_LENGTH = 8;

/** Eight digits, nothing else. */
export function isPasswordShape(value: string): boolean {
  return new RegExp(`^\\d{${PASSWORD_LENGTH}}$`).test(value);
}
