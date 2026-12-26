/**
 * One Arabic word for every raw status, and the colour that word carries.
 *
 * The database stores `pending`, `assigned`, `in_progress` … and until now the
 * screens printed that raw string: an English word in the middle of an Arabic
 * row. Every screen reads its label and tone from here, so a new status is one
 * line in one file, not a hunt through fifty pages.
 *
 * A status the map does not know is shown in Arabic as «حالة غير معروفة» and
 * logged in development — never as the raw English token, and never silently as
 * a plausible-looking wrong word. If a new status appears, add it here.
 */

export type StatusTone = 'ok' | 'warn' | 'danger' | 'info' | 'neutral';

export type StatusView = { label: string; tone: StatusTone };

const STATUS: Record<string, StatusView> = {
  // waiting for someone
  draft: { label: 'مسودة', tone: 'neutral' },
  pending: { label: 'قيد الانتظار', tone: 'warn' },
  waiting: { label: 'مستنية', tone: 'warn' },
  searching: { label: 'بيدور على كابتن', tone: 'warn' },
  offered: { label: 'معروضة على كابتن', tone: 'warn' },
  scheduled: { label: 'محجوزة', tone: 'info' },
  confirmed: { label: 'مؤكدة', tone: 'info' },

  // under way
  accepted: { label: 'مقبولة', tone: 'info' },
  assigned: { label: 'مقبولة', tone: 'info' },
  preparing: { label: 'قيد التحضير', tone: 'info' },
  ready: { label: 'جاهزة', tone: 'info' },
  started: { label: 'جارية', tone: 'ok' },
  in_progress: { label: 'جارية', tone: 'ok' },
  on_the_way: { label: 'في الطريق', tone: 'ok' },
  arriving: { label: 'قرب الوصول', tone: 'ok' },
  arrived: { label: 'وصلت', tone: 'ok' },
  at_pickup: { label: 'عند نقطة الاستلام', tone: 'ok' },
  at_dropoff: { label: 'عند نقطة التسليم', tone: 'ok' },
  picked_up: { label: 'اتحملت', tone: 'ok' },
  active: { label: 'نشط', tone: 'ok' },

  // finished
  completed: { label: 'مكتملة', tone: 'ok' },
  delivered: { label: 'اتسلّمت', tone: 'ok' },
  delivered_to_guardian: { label: 'اتسلّمت لولي الأمر', tone: 'ok' },
  paid: { label: 'مدفوعة', tone: 'ok' },
  approved: { label: 'مقبول', tone: 'ok' },

  // stopped
  cancelled: { label: 'ملغاة', tone: 'danger' },
  // «إرجاع للتعديل»: paused with a reason, not closed. The customer resumes it.
  returned: { label: 'مرجع للتعديل', tone: 'warn' },
  canceled: { label: 'ملغاة', tone: 'danger' },
  expired: { label: 'انتهت', tone: 'danger' },
  rejected: { label: 'مرفوض', tone: 'danger' },
  failed: { label: 'فشلت', tone: 'danger' },
  refunded: { label: 'اتردّت', tone: 'neutral' },
  disputed: { label: 'متنازع عليها', tone: 'danger' },
  blocked: { label: 'موقوف', tone: 'danger' },
  suspended: { label: 'موقوف مؤقتًا', tone: 'danger' },
  broken: { label: 'مكسور', tone: 'danger' },
  denied: { label: 'مرفوض', tone: 'danger' },
  ok: { label: 'تمام', tone: 'ok' },
};

export const UNKNOWN_STATUS: StatusView = { label: 'حالة غير معروفة', tone: 'neutral' };

/** The Arabic label and tone for a raw status; unknown statuses stay Arabic. */
export function statusOf(raw: string | null | undefined): StatusView {
  const key = String(raw ?? '').trim().toLowerCase();
  const found = STATUS[key];
  if (found) return found;
  if (process.env.NODE_ENV !== 'production' && key) {
    console.warn(`[status] no Arabic label for «${key}» — add it to lib/status.ts`);
  }
  return UNKNOWN_STATUS;
}

/** Just the words, for a line of text rather than a chip. */
export function statusLabel(raw: string | null | undefined): string {
  return statusOf(raw).label;
}
