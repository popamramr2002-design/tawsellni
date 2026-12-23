import { isPasswordShape, normalisePhone, phoneEmail, PASSWORD_LENGTH } from './phone.ts';

const assertEquals = (actual: unknown, expected: unknown): void => {
  const a = JSON.stringify(actual);
  const b = JSON.stringify(expected);
  if (a !== b) throw new Error(`expected ${b}, got ${a}`);
};

Deno.test('every way of typing an Egyptian mobile lands on one form', () => {
  const expected = '201012345678';
  for (const input of ['01012345678', '+201012345678', '201012345678', '1012345678', '0101 234 5678']) {
    assertEquals(normalisePhone(input), expected);
  }
});

Deno.test('a number that is not an Egyptian mobile is refused', () => {
  assertEquals(normalisePhone(''), null);
  assertEquals(normalisePhone('123'), null);
  assertEquals(normalisePhone('0123456789'), null);
});

Deno.test('the account email is the number at the reserved domain', () => {
  assertEquals(phoneEmail('201012345678'), '201012345678@phone.tawsellni.app');
});

Deno.test('the password is eight digits, not six', () => {
  assertEquals(PASSWORD_LENGTH, 8);
  assertEquals(isPasswordShape('12345678'), true);
  assertEquals(isPasswordShape('123456'), false);
  assertEquals(isPasswordShape('123456789'), false);
  assertEquals(isPasswordShape('1234567a'), false);
});
