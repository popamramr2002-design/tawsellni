import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import EmergencyPage from '@/app/emergency/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const now = new Date().toISOString();

const makeMock = () =>
  createSupabaseMock({
    tables: {
      emergency_alerts: {
        data: [
          {
            id: 'al-1',
            user_id: 'u1',
            request_id: null,
            trip_id: 't1',
            kind: 'sos',
            status: 'open',
            lat: 30.05,
            lng: 31.34,
            note: null,
            contacts_notified: true,
            acknowledged_by: null,
            acknowledged_at: null,
            resolved_at: null,
            created_at: now,
          },
          {
            id: 'al-2',
            user_id: 'u2',
            request_id: null,
            trip_id: null,
            kind: 'sos',
            status: 'acknowledged',
            lat: null,
            lng: null,
            note: 'تم الاتصال',
            contacts_notified: false,
            acknowledged_by: 'admin-1',
            acknowledged_at: now,
            resolved_at: null,
            created_at: now,
          },
        ],
        error: null,
      },
      users: {
        data: [
          { id: 'u1', name: 'أحمد', phone: '01000000001' },
          { id: 'u2', name: 'سارة', phone: '01000000002' },
          { id: 'c1', name: 'كابتن محمود', phone: '01111111111' },
        ],
        error: null,
      },
      trips: { data: [{ id: 't1', captain_id: 'c1' }], error: null },
    },
  });

describe('طوارئ SOS', () => {
  it('يعرض البلاغات المفتوحة مع بيانات المستخدم والكابتن', async () => {
    useSupabaseMock(makeMock());
    renderPage(<EmergencyPage />);

    expect(await screen.findByText('أحمد')).toBeInTheDocument();
    expect(screen.getByText('سارة')).toBeInTheDocument();
    expect(screen.getAllByText('مفتوح').length).toBeGreaterThan(0);
    expect(screen.getByText(/الكابتن: كابتن محمود/)).toBeInTheDocument();
  });

  it('يفلتر المحلولة ويعرض حالة فراغ', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<EmergencyPage />);
    await screen.findByText('أحمد');

    await user.click(screen.getByRole('tab', { name: /^محلولة/ }));

    expect(await screen.findByText('لا بلاغات')).toBeInTheDocument();
  });

  it('يستلم البلاغ ويسجّل المسؤول', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<EmergencyPage />);
    await screen.findByText('أحمد');

    await user.click(screen.getByRole('button', { name: 'استلام' }));

    await waitFor(() => {
      const update = mock.calls.find((call) => call.table === 'emergency_alerts' && call.action === 'update');
      expect(update?.payload).toMatchObject({ status: 'acknowledged', acknowledged_by: 'admin-1' });
    });
    expect(await screen.findByText('تم استلام البلاغ')).toBeInTheDocument();
  });

  it('يحلّ البلاغ ويضبط وقت الإغلاق', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<EmergencyPage />);
    await screen.findByText('أحمد');

    await user.click(screen.getAllByRole('button', { name: 'حلّ' })[0]);

    await waitFor(() => {
      const update = mock.calls.find((call) => call.table === 'emergency_alerts' && call.action === 'update');
      expect(update?.payload).toMatchObject({ status: 'resolved' });
      expect((update?.payload as { resolved_at: string }).resolved_at).toBeTruthy();
    });
  });

  it('يضيف ملاحظة إدارية مؤرّخة', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<EmergencyPage />);
    await screen.findByText('أحمد');

    await user.click(screen.getAllByRole('button', { name: 'ملاحظات' })[0]);
    const dialog = screen.getByRole('dialog', { name: 'تفاصيل البلاغ' });
    await user.type(within(dialog).getByLabelText(/^إضافة ملاحظة/), 'تم التواصل مع الكابتن');
    await user.click(within(dialog).getByRole('button', { name: 'حفظ الملاحظة' }));

    await waitFor(() => {
      const update = mock.calls.filter((call) => call.table === 'emergency_alerts' && call.action === 'update').at(-1);
      expect(String((update?.payload as { note: string }).note)).toContain('تم التواصل مع الكابتن');
      expect(String((update?.payload as { note: string }).note)).toMatch(/^\[/);
    });
  });

  it('يشترك في بث البلاغات ويوفّر تنبيهًا صوتيًا قابلًا للإيقاف', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<EmergencyPage />);
    await screen.findByText('أحمد');

    expect(mock.client.channel).toHaveBeenCalled();
    expect(mock.channel.on).toHaveBeenCalledTimes(1);
    const toggle = screen.getByRole('switch', { name: 'تنبيه صوتي' });
    expect(toggle).toHaveAttribute('aria-checked', 'true');
    await user.click(toggle);
    expect(toggle).toHaveAttribute('aria-checked', 'false');
  });
});
