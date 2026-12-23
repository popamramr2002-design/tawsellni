import { describe, expect, it } from 'vitest';
import {
  coverageHint,
  lockoutLabel,
  readManualOtpEnabled,
  readOtpLoginEnabled,
  subjectLabel,
  whatsappMessage,
} from '@/lib/manual-otp';

/**
 * The two switches read the same kind of row and must not be confused: the manual
 * one defaults to off (Meta stays in charge until the owner opens it), the code
 * one defaults to on (it is how everybody signs in today). A missing row reading
 * as "off" for the code path would turn sign-in off on a database hiccup.
 */
describe('the code-path switch', () => {
  it('is on when the row is missing or unreadable', () => {
    expect(readOtpLoginEnabled(null)).toBe(true);
    expect(readOtpLoginEnabled(undefined)).toBe(true);
    expect(readOtpLoginEnabled({})).toBe(true);
  });

  it('follows the row when it is set', () => {
    expect(readOtpLoginEnabled(true)).toBe(true);
    expect(readOtpLoginEnabled(false)).toBe(false);
    expect(readOtpLoginEnabled({ enabled: true })).toBe(true);
    expect(readOtpLoginEnabled({ enabled: false })).toBe(false);
  });

  it('leaves the manual switch defaulting to off', () => {
    expect(readManualOtpEnabled(null)).toBe(false);
    expect(readManualOtpEnabled({})).toBe(false);
    expect(readManualOtpEnabled(true)).toBe(true);
  });
});

describe('what the switch hint says', () => {
  it('warns with the number of accounts that would be locked out', () => {
    const hint = coverageHint({ total: 120, withoutPassword: 37 }, false);
    expect(hint).toContain('37');
    expect(hint).toContain('مقفول');
  });

  it('says nobody is affected when every account has a password', () => {
    const hint = coverageHint({ total: 120, withoutPassword: 0 }, false);
    expect(hint).toContain('كل الحسابات عندها كلمة مرور');
  });

  it('counts the accounts still without a password while the code is on', () => {
    const hint = coverageHint({ total: 10, withoutPassword: 2 }, true);
    expect(hint).toContain('2');
    expect(hint).toContain('مفتوح');
  });

  it('still describes the switch when the report could not be read', () => {
    expect(coverageHint(null, true)).toContain('مفتوح');
    expect(coverageHint(null, false)).toContain('مقفول');
  });
});

describe('lockouts on the page', () => {
  it('turns a stored phone subject back into the number he dials', () => {
    expect(subjectLabel('phone:201012345678')).toBe('01012345678');
    expect(subjectLabel('ip:41.0.0.1')).toBe('41.0.0.1');
    expect(subjectLabel('unknown')).toBe('unknown');
  });

  it('says which path and how long is left', () => {
    expect(
      lockoutLabel({ kind: 'otp', subject: 'phone:201012345678', failures: 5, minutesLeft: 12 }),
    ).toBe('01012345678 · كود · باقي 12 دقيقة');
    expect(
      lockoutLabel({ kind: 'password', subject: 'ip:41.0.0.1', failures: 20, minutesLeft: 0 }),
    ).toBe('41.0.0.1 · كلمة مرور · باقي 1 دقيقة');
  });
});

describe('the message he sends by hand', () => {
  it('carries the six-digit code and the ten minutes the manual row lives', () => {
    const message = whatsappMessage('483920');
    expect(message).toContain('483920');
    expect(message).toContain('10');
  });
});
