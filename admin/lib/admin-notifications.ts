import { getSupabase } from '@/lib/supabase';

export type AdminNotificationType =
  | 'complaint'
  | 'document'
  | 'topup'
  | 'withdrawal'
  | 'emergency'
  | 'fraud'
  | 'system';

export type AdminNotificationSeverity = 'info' | 'warn' | 'danger';

export type AdminNotification = {
  id: string;
  type: AdminNotificationType;
  title: string;
  body: string;
  href: string;
  severity: AdminNotificationSeverity;
  createdAt: string;
};

const READ_KEY = 'admin-notifications-read';

export function readNotificationIds(): Set<string> {
  if (typeof window === 'undefined') return new Set();
  try {
    const raw = window.localStorage.getItem(READ_KEY);
    const parsed = raw ? JSON.parse(raw) : [];
    return new Set(Array.isArray(parsed) ? parsed.map(String) : []);
  } catch {
    return new Set();
  }
}

export function markNotificationRead(id: string): void {
  if (typeof window === 'undefined') return;
  try {
    const ids = readNotificationIds();
    ids.add(id);
    window.localStorage.setItem(READ_KEY, JSON.stringify([...ids]));
  } catch {
    // ignore storage errors
  }
}

export function markAllNotificationsRead(ids: string[]): void {
  if (typeof window === 'undefined') return;
  try {
    const current = readNotificationIds();
    for (const id of ids) current.add(id);
    window.localStorage.setItem(READ_KEY, JSON.stringify([...current]));
  } catch {
    // ignore storage errors
  }
}

export async function loadAdminNotifications(): Promise<AdminNotification[]> {
  const sb = getSupabase();
  if (!sb) throw new Error('لم يتم ضبط اتصال Supabase في .env.local.');

  const items: AdminNotification[] = [];

  const safe = async <T>(fn: () => Promise<T>): Promise<T | null> => {
    try {
      return await fn();
    } catch {
      return null;
    }
  };

  const [complaints, documents, topups, withdrawals, emergencies, frauds] = await Promise.all([
    safe(async () => {
      const { data, error } = await sb
        .from('complaints')
        .select('id, subject, body, status, created_at')
        .eq('status', 'open')
        .order('created_at', { ascending: false })
        .limit(50);
      if (error) return [];
      return data ?? [];
    }),
    safe(async () => {
      const { data, error } = await sb
        .from('documents')
        .select('id, type, side, status, created_at, captain_id')
        .eq('status', 'pending')
        .order('created_at', { ascending: false })
        .limit(50);
      if (error) return [];
      return data ?? [];
    }),
    safe(async () => {
      const { data, error } = await sb
        .from('topup_requests')
        .select('id, amount, provider, status, created_at, user_id')
        .eq('status', 'pending')
        .order('created_at', { ascending: false })
        .limit(50);
      if (error) return [];
      return data ?? [];
    }),
    safe(async () => {
      const { data, error } = await sb
        .from('withdrawal_requests')
        .select('id, amount, provider, status, created_at, user_id')
        .eq('status', 'pending')
        .order('created_at', { ascending: false })
        .limit(50);
      if (error) return [];
      return data ?? [];
    }),
    safe(async () => {
      const { data, error } = await sb
        .from('emergency_alerts')
        .select('id, kind, status, note, created_at, user_id')
        .eq('status', 'open')
        .order('created_at', { ascending: false })
        .limit(50);
      if (error) return [];
      return data ?? [];
    }),
    safe(async () => {
      const { data, error } = await sb
        .from('fraud_alerts')
        .select('id, rule, severity, status, created_at, user_id')
        .neq('status', 'reviewed')
        .order('created_at', { ascending: false })
        .limit(50);
      if (error) return [];
      return data ?? [];
    }),
  ]);

  for (const row of complaints ?? []) {
    items.push({
      id: `complaint:${row.id}`,
      type: 'complaint',
      title: 'شكوى مفتوحة',
      body: row.subject || row.body || 'تحتاج مراجعة.',
      href: '/complaints',
      severity: 'warn',
      createdAt: row.created_at,
    });
  }
  for (const row of documents ?? []) {
    items.push({
      id: `document:${row.id}`,
      type: 'document',
      title: 'وثيقة كابتن بانتظار المراجعة',
      body: `${row.type ?? 'وثيقة'} — ${row.side ?? ''}`.trim(),
      href: '/documents',
      severity: 'info',
      createdAt: row.created_at,
    });
  }
  for (const row of topups ?? []) {
    items.push({
      id: `topup:${row.id}`,
      type: 'topup',
      title: 'طلب شحن محفظة',
      body: `${row.amount ?? ''} عبر ${row.provider ?? ''}`.trim(),
      href: '/payments',
      severity: 'info',
      createdAt: row.created_at,
    });
  }
  for (const row of withdrawals ?? []) {
    items.push({
      id: `withdrawal:${row.id}`,
      type: 'withdrawal',
      title: 'طلب سحب',
      body: `${row.amount ?? ''} عبر ${row.provider ?? ''}`.trim(),
      href: '/payments',
      severity: 'warn',
      createdAt: row.created_at,
    });
  }
  for (const row of emergencies ?? []) {
    items.push({
      id: `emergency:${row.id}`,
      type: 'emergency',
      title: 'تنبيه طوارئ SOS',
      body: row.note || row.kind || 'يتطلب تدخلًا فوريًا.',
      href: '/emergency',
      severity: 'danger',
      createdAt: row.created_at,
    });
  }
  for (const row of frauds ?? []) {
    items.push({
      id: `fraud:${row.id}`,
      type: 'fraud',
      title: 'تنبيه احتيال',
      body: row.rule || 'يتطلب مراجعة.',
      href: '/reports',
      severity: row.severity === 'high' ? 'danger' : 'warn',
      createdAt: row.created_at,
    });
  }

  items.sort((a, b) => new Date(b.createdAt).getTime() - new Date(a.createdAt).getTime());
  return items;
}
