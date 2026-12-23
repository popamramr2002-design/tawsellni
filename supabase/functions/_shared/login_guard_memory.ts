// The `login_guard` rules from migration 20270149, in memory.
//
// Used by the tests so the lockout sequence can be driven without a database:
// same window reset, same "lock on the failure that reaches the budget", same
// "a locked subject is not pushed further out by more guesses", same "a lockout
// that has run out starts a fresh budget". If the SQL and this drift, the tests
// keep passing and the product stops limiting — so they are kept side by side in
// the same folder and the migration's comments point here.

import type { GuardKind, GuardRow, GuardStore } from './login_guard.ts';

interface Row {
  failures: number;
  windowStartedAt: number;
  lockedUntil: number | null;
}

export class MemoryGuardStore implements GuardStore {
  rows = new Map<string, Row>();
  /** Every `fail` call, in order: what a test asserts on to count real checks. */
  calls: string[] = [];

  private clock: () => number;

  constructor(clock: () => number = () => Date.now()) {
    this.clock = clock;
  }

  private key(kind: GuardKind, subject: string): string {
    return `${kind}|${subject}`;
  }

  block(kind: GuardKind, subject: string): Promise<{ lockedUntil: string | null; retryAfterSeconds: number }> {
    const row = this.rows.get(this.key(kind, subject));
    if (!row || row.lockedUntil === null || row.lockedUntil <= this.clock()) {
      return Promise.resolve({ lockedUntil: null, retryAfterSeconds: 0 });
    }
    return Promise.resolve({
      lockedUntil: new Date(row.lockedUntil).toISOString(),
      retryAfterSeconds: Math.max(1, Math.ceil((row.lockedUntil - this.clock()) / 1000)),
    });
  }

  fail(
    kind: GuardKind,
    subject: string,
    maxFailures: number,
    lockSeconds: number,
    windowSeconds: number,
  ): Promise<GuardRow> {
    this.calls.push(this.key(kind, subject));
    const now = this.clock();
    const row = this.rows.get(this.key(kind, subject)) ?? {
      failures: 0,
      windowStartedAt: now,
      lockedUntil: null,
    };

    if (row.lockedUntil !== null && row.lockedUntil <= now) {
      // The lockout ran out: a fresh budget, not a lock on the next try.
      row.lockedUntil = null;
      row.failures = 0;
      row.windowStartedAt = now;
    } else if (row.lockedUntil === null && row.windowStartedAt < now - windowSeconds * 1000) {
      row.failures = 0;
      row.windowStartedAt = now;
    }

    row.failures += 1;
    if (row.lockedUntil === null && row.failures >= maxFailures) {
      row.lockedUntil = now + lockSeconds * 1000;
    }

    this.rows.set(this.key(kind, subject), row);
    return Promise.resolve({
      failures: row.failures,
      lockedUntil: row.lockedUntil === null ? null : new Date(row.lockedUntil).toISOString(),
      retryAfterSeconds: row.lockedUntil === null
        ? 0
        : Math.max(1, Math.ceil((row.lockedUntil - now) / 1000)),
      attemptsLeft: Math.max(0, maxFailures - row.failures),
    });
  }

  clear(kind: GuardKind, subject: string): Promise<void> {
    this.rows.delete(this.key(kind, subject));
    return Promise.resolve();
  }
}
