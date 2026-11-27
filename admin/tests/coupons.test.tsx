import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import CouponsPage from '@/app/coupons/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const coupons = [
  {
    id: 'p1',
    code: 'TAWSEL10',
    percent_off: 10,
    amount_off: 0,
    min_order: 100,
    active: true,
    expires_at: null,
    created_at: '2026-11-01T10:00:00Z',
  },
  {
    id: 'p2',
    code: 'FIXED50',
    percent_off: 0,
    amount_off: 50,
    min_order: 0,
    active: false,
    expires_at: null,
    created_at: '2026-11-02T10:00:00Z',
  },
  {
    id: 'p3',
    code: 'OLD10',
    percent_off: 10,
    amount_off: 0,
    min_order: 0,
    active: true,
    expires_at: '2020-01-01T00:00:00Z',
    created_at: '2020-01-01T10:00:00Z',
  },
  {
    id: 'p4',
    code: 'NEW15',
    percent_off: 15,
    amount_off: 0,
    min_order: 50,
    active: true,
    expires_at: null,
    created_at: '2026-11-20T10:00:00Z',
  },
];

const makeMock = () =>
  createSupabaseMock({
    tables: {
      promo_codes: { data: coupons, error: null },
      grocery_orders: { data: [{ coupon_code: 'TAWSEL10', discount: 10 }], error: null },
    },
  });

describe('صفحة الكوبونات', () => {
  it('يوزّع الكوبونات على تبويبات جاهزة/مستخدمة/منتهية', async () => {
    useSupabaseMock(makeMock());
    renderPage(<CouponsPage />);

    expect((await screen.findAllByText('NEW15')).length).toBeGreaterThan(0);
    expect(screen.getByRole('tab', { name: 'جاهزة (1)' })).toBeInTheDocument();
    expect(screen.getByRole('tab', { name: 'مستخدمة (1)' })).toBeInTheDocument();
    expect(screen.getByRole('tab', { name: 'منتهية (1)' })).toBeInTheDocument();
  });

  it('يعرض عدد الاستخدامات والخصم الممنوح', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<CouponsPage />);
    await screen.findAllByText('NEW15');

    await user.click(screen.getByRole('tab', { name: /مستخدمة/ }));

    const row = within(screen.getByRole('table')).getByText('TAWSEL10').closest('tr') as HTMLElement;
    expect(row).toHaveTextContent('1');
    expect(row).toHaveTextContent('10٪');
  });

  it('يرفض نسبة خصم أكبر من ١٠٠٪', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<CouponsPage />);
    await screen.findAllByText('NEW15');

    await user.click(screen.getByRole('button', { name: '+ كوبون جديد' }));
    const dialog = screen.getByRole('dialog', { name: 'كوبون جديد' });
    const value = within(dialog).getByLabelText('نسبة الخصم (٪) *');
    await user.clear(value);
    await user.type(value, '150');
    await user.click(within(dialog).getByRole('button', { name: 'حفظ' }));

    expect(await screen.findByText('نسبة الخصم لا تتجاوز ١٠٠٪')).toBeInTheDocument();
  });

  it('ينشئ كوبونًا ويحوّل الأكواد لأحرف كبيرة', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<CouponsPage />);
    await screen.findAllByText('NEW15');

    await user.click(screen.getByRole('button', { name: '+ كوبون جديد' }));
    const dialog = screen.getByRole('dialog', { name: 'كوبون جديد' });
    const code = within(dialog).getByLabelText(/^الكود/);
    await user.clear(code);
    await user.type(code, 'winter20');
    const value = within(dialog).getByLabelText('نسبة الخصم (٪) *');
    await user.clear(value);
    await user.type(value, '20');
    await user.click(within(dialog).getByRole('button', { name: 'حفظ' }));

    await waitFor(() => {
      const insert = mock.calls.find((call) => call.table === 'promo_codes' && call.action === 'insert');
      expect(insert?.payload).toMatchObject({ code: 'WINTER20', percent_off: 20, amount_off: 0 });
    });
    expect(await screen.findByText('أُنشئ الكوبون WINTER20')).toBeInTheDocument();
  });

  it('يوقف الكوبون بعد التأكيد', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<CouponsPage />);
    await screen.findAllByText('NEW15');
    const row = within(screen.getByRole('table')).getByText('NEW15').closest('tr') as HTMLElement;

    await user.click(within(row).getByRole('button', { name: 'إيقاف' }));
    await user.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'إيقاف' }));

    await waitFor(() => {
      const update = mock.calls.find((call) => call.table === 'promo_codes' && call.action === 'update');
      expect(update?.payload).toMatchObject({ active: false });
    });
  });

  it('يقترح كودًا جديدًا بضغطة زر', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<CouponsPage />);
    await screen.findAllByText('NEW15');

    await user.click(screen.getByRole('button', { name: '+ كوبون جديد' }));
    const dialog = screen.getByRole('dialog', { name: 'كوبون جديد' });
    const code = within(dialog).getByLabelText(/^الكود/) as HTMLInputElement;
    const before = code.value;
    await user.click(within(dialog).getByRole('button', { name: 'توليد' }));

    expect(code.value).toMatch(/^TWSL[A-Z0-9]{5}$/);
    expect(code.value).not.toBe(before);
  });
});
