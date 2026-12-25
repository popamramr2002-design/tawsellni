'use client';

/**
 * A write has to be able to say what it changed.
 *
 * PostgREST answers a row the caller's policy excludes with 204, no error and no
 * rows at all — the same shape as a successful write. A control that only looks
 * at `error` therefore reports success for a change that never happened: the
 * admin cancel that refused a non-owner, and the role change that showed
 * «أصبح مندوب توصيل» over an untouched row, were both this.
 *
 * So every write that changes a row asks for the rows back with `.select('id')`
 * and passes them here.
 */
export const NOT_WRITTEN =
  'قاعدة البيانات لم تغيّر أي صف — السجل غير موجود، أو صلاحية لوحة الإدارة لا تسمح بتعديله.';

export function wrote(rows: unknown[] | null | undefined): boolean {
  return Array.isArray(rows) && rows.length > 0;
}
