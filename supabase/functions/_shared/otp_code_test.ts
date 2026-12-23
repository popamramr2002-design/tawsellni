import {
  generateOtpCode,
  hashOtpCode,
  isOtpCode,
  OTP_LENGTH,
  weakPasswordReason,
} from './otp_code.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

const assert = (condition: boolean, message: string): void => {
  if (!condition) throw new Error(message);
};

Deno.test('a generated code is six digits', () => {
  for (let i = 0; i < 500; i++) {
    const code = generateOtpCode();
    assertEquals(code.length, OTP_LENGTH);
    assert(isOtpCode(code), `not a six-digit code: ${code}`);
  }
});

Deno.test('a four-digit code is no longer accepted', () => {
  assertEquals(isOtpCode('1234'), false);
  assertEquals(isOtpCode('12345'), false);
  assertEquals(isOtpCode('1234567'), false);
  assertEquals(isOtpCode('12345a'), false);
  assertEquals(isOtpCode(' 123456'), false);
  assertEquals(isOtpCode('123456'), true);
});

Deno.test('the generator can reach both ends of the range', () => {
  // Not a distribution proof, only that padding and the modulo are right: over
  // 4000 draws a six-digit string starting with 0 or 9 must appear.
  const seen = new Set<string>();
  for (let i = 0; i < 4000; i++) seen.add(generateOtpCode()[0]);
  assert(seen.size >= 8, `first digits were only ${[...seen].join(',')}`);
  assert(seen.has('0'), 'no code started with 0 — padding is wrong');
});

Deno.test('the hash binds the code to its phone and the pepper', async () => {
  const a = await hashOtpCode('201012345678', '123456', 'pepper');
  const b = await hashOtpCode('201012345678', '123456', 'pepper');
  const otherPhone = await hashOtpCode('201012345679', '123456', 'pepper');
  const otherPepper = await hashOtpCode('201012345678', '123456', 'other');
  assertEquals(a, b);
  assert(a !== otherPhone, 'the same code hashed the same for two numbers');
  assert(a !== otherPepper, 'the pepper does not change the hash');
  assertEquals(a.length, 64);
});

Deno.test('obvious passwords are named, ordinary ones pass', () => {
  assertEquals(weakPasswordReason('00000000'), 'repeated');
  assertEquals(weakPasswordReason('99999999'), 'repeated');
  assertEquals(weakPasswordReason('12345678'), 'sequence');
  assertEquals(weakPasswordReason('87654321'), 'sequence');
  assertEquals(weakPasswordReason('48392057'), null);
  assertEquals(weakPasswordReason('11111112'), null);
});
