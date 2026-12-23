'use client';

import { useMemo, useState } from 'react';
import { useAsync } from '@/lib/use-async';
import { loadAdminNotifications, markNotificationRead, readNotificationIds, type AdminNotification } from '@/lib/admin-notifications';
import { Badge, EmptyState, ErrorState, Panel, SkeletonTable } from '@/components/kit';
import { Icon } from '@/components/icons';
import { date } from '@/components/ui';

export default function NotificationsPage() {
  const { data, loading, error, reload } = useAsync(loadAdminNotifications, []);
  const [filter, setFilter] = useState<'all' | 'unread'>('all');
  const [readIds, setReadIds] = useState<Set<string>>(() => readNotificationIds());
  const [selectedId, setSelectedId] = useState<string | null>(null);

  const notifications = data ?? [];
  const unreadCount = notifications.filter((item) => !readIds.has(item.id)).length;
  const visible = useMemo(
    () => (filter === 'unread' ? notifications.filter((item) => !readIds.has(item.id)) : notifications),
    [filter, notifications, readIds],
  );
  const selected = notifications.find((item) => item.id === selectedId) ?? null;

  const select = (item: AdminNotification) => {
    setSelectedId(item.id);
    markNotificationRead(item.id);
    setReadIds(readNotificationIds());
  };

  const markAll = () => {
    const ids = notifications.map((item) => item.id);
    ids.forEach(markNotificationRead);
    setReadIds(readNotificationIds());
  };

  return (
    <>
      <div className="section-head">
        <div>
          <h1 style={{ margin: 0, fontSize: 'var(--fs-xl)' }}>الإشعارات</h1>
          <p>شكاوى، وثائق، مدفوعات، طوارئ، وتنبيهات احتيال.</p>
        </div>
        <div className="row">
          <button type="button" className="ghost" onClick={reload}>
            <Icon name="chart" size={15} /> تحديث
          </button>
          <button type="button" className="primary" onClick={markAll} disabled={unreadCount === 0}>
            تعليم الكل كمقروء ({unreadCount})
          </button>
        </div>
      </div>

      <div className="row" style={{ marginBottom: 12 }}>
        <button type="button" className={filter === 'all' ? 'primary' : 'ghost'} onClick={() => setFilter('all')}>
          الكل ({notifications.length})
        </button>
        <button type="button" className={filter === 'unread' ? 'primary' : 'ghost'} onClick={() => setFilter('unread')}>
          غير مقروء ({unreadCount})
        </button>
      </div>

      {loading ? <SkeletonTable rows={6} cols={4} /> : null}
      {error ? <ErrorState message={error} onRetry={reload} /> : null}
      {!loading && !error && visible.length === 0 ? (
        <EmptyState title="لا توجد إشعارات" message="كل شيء محدّث." />
      ) : null}

      {!loading && !error && visible.length > 0 ? (
        <div className="grid" style={{ gap: 16, gridTemplateColumns: selected ? '1fr 360px' : '1fr' }}>
          <Panel title="الإشعارات">
            <table>
              <thead>
                <tr>
                  <th>النوع</th>
                  <th>العنوان</th>
                  <th>التفاصيل</th>
                  <th>الوقت</th>
                </tr>
              </thead>
              <tbody>
                {visible.map((item) => {
                  const unread = !readIds.has(item.id);
                  return (
                    <tr
                      key={item.id}
                      onClick={() => select(item)}
                      style={{ cursor: 'pointer', background: selectedId === item.id ? 'var(--surface-2)' : undefined }}
                    >
                      <td>
                        <Badge tone={item.severity === 'danger' ? 'danger' : item.severity === 'warn' ? 'warn' : 'info'}>
                          {labelForType(item.type)}
                        </Badge>
                      </td>
                      <td style={{ fontWeight: 600 }}>
                        {item.title} {unread ? <span className="badge-dot">جديد</span> : null}
                      </td>
                      <td style={{ color: 'var(--muted)' }}>{item.body}</td>
                      <td style={{ fontSize: 'var(--fs-xs)' }}>{date(item.createdAt)}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </Panel>

          {selected ? (
            <Panel title={selected.title}>
              <div style={{ display: 'grid', gap: 10 }}>
                <div><strong>النوع:</strong> {labelForType(selected.type)}</div>
                <div><strong>التفاصيل:</strong> {selected.body}</div>
                <div><strong>الوقت:</strong> {date(selected.createdAt)}</div>
                <div><strong>الحالة:</strong> {readIds.has(selected.id) ? 'مقروء' : 'جديد'}</div>
                <a href={selected.href} className="primary" style={{ textAlign: 'center' }}>
                  فتح صفحة المعالجة
                </a>
              </div>
            </Panel>
          ) : null}
        </div>
      ) : null}
    </>
  );
}

function labelForType(type: AdminNotification['type']): string {
  switch (type) {
    case 'complaint':
      return 'شكوى';
    case 'document':
      return 'وثيقة';
    case 'topup':
      return 'شحن';
    case 'withdrawal':
      return 'سحب';
    case 'emergency':
      return 'طوارئ';
    case 'fraud':
      return 'احتيال';
    default:
      return 'نظام';
  }
}
