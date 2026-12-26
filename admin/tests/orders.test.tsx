import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import OrdersPage from '@/app/orders/page';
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
      requests: {
        data: [
          {
            id: 'req-1',
            rider_id: 'u1',
            status: 'in_progress',
            suggested_price: 80,
            rider_price: 85,
            pickup_address: 'مدينة نصر',
            drop_address: 'المعادي',
            tier: 'intra',
            created_at: now,
            service_type_id: 't1',
            pickup_lat: 30.05,
            pickup_lng: 31.34,
          },
          {
            id: 'req-2',
            rider_id: 'u1',
            status: 'completed',
            suggested_price: 50,
            rider_price: 50,
            pickup_address: 'فيصل',
            drop_address: 'الدقي',
            tier: 'intra',
            created_at: now,
            service_type_id: 't1',
          },
        ],
        error: null,
      },
      trips: {
        data: [
          { request_id: 'req-1', captain_id: 'c1', final_price: null, accepted_at: now, completed_at: null, cancel_reason: null },
          { request_id: 'req-2', captain_id: 'c1', final_price: 52, accepted_at: now, completed_at: now, cancel_reason: null },
        ],
        error: null,
      },
      shipments: {
        data: [
          {
            id: 'ship-1',
            rider_id: 'u1',
            carrier_id: null,
            status: 'pending',
            price: 120,
            created_at: now,
            pickup_address: 'المعادي',
            drop_address: 'وسط البلد',
            package_size: 'متوسط',
            cancel_reason: null,
          },
        ],
        error: null,
      },
      grocery_orders: {
        data: [{ id: 'gro-1', user_id: 'u1', status: 'delivered', total: 210, created_at: now, notes: null, payment_method: 'cash' }],
        error: null,
      },
      school_invoices: {
        data: [
          {
            id: 'inv-1',
            guardian_id: 'u2',
            school_id: 'sc1',
            total: 900,
            status: 'pending',
            created_at: now,
            period: '2026-11',
            due_date: '2026-11-30',
            paid_at: null,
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
    },
  });

describe('مراقبة الطلبات', () => {
  it('يعرض الطلبات الجارية مع أسماء المستخدمين والمزوّدين', async () => {
    useSupabaseMock(makeMock());
    renderPage(<OrdersPage />);

    expect((await screen.findAllByText('أحمد')).length).toBeGreaterThan(0);
    expect(screen.getAllByText('كابتن محمود').length).toBeGreaterThan(0);
    expect(screen.getByRole('tab', { name: /جارية/ })).toBeInTheDocument();
  });

  it('يحسب تبويبات الحالة', async () => {
    useSupabaseMock(makeMock());
    renderPage(<OrdersPage />);
    await screen.findAllByText('أحمد');

    // in_progress + pending invoices/shipments are live; completed trip and delivered grocery are done.
    expect(screen.getByRole('tab', { name: 'جارية (3)' })).toBeInTheDocument();
    expect(screen.getByRole('tab', { name: 'مكتملة (2)' })).toBeInTheDocument();
  });

  it('يفلتر حسب نوع الخدمة', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<OrdersPage />);
    await screen.findAllByText('أحمد');

    await user.selectOptions(screen.getByLabelText('نوع الخدمة'), 'shipment');

    const table = screen.getByRole('table');
    expect(within(table).getAllByText('شحنة').length).toBe(1);
    expect(within(table).queryAllByText('مشوار')).toHaveLength(0);
  });

  it('يشترك في قنوات البث للأربع جداول', async () => {
    const mock = useSupabaseMock(makeMock());
    renderPage(<OrdersPage />);
    await screen.findAllByText('أحمد');

    expect(mock.client.channel).toHaveBeenCalled();
    expect(mock.channel.on).toHaveBeenCalledTimes(4);
    expect(mock.channel.subscribe).toHaveBeenCalled();
  });

  it('يفتح التفاصيل مع الخط الزمني ورابط الخريطة', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<OrdersPage />);
    await screen.findAllByText('أحمد');

    const row = within(screen.getByRole('table')).getAllByText('مشوار')[0].closest('tr') as HTMLElement;
    await user.click(within(row).getByRole('button', { name: 'تفاصيل' }));

    const dialog = screen.getByRole('dialog');
    expect(within(dialog).getByText('الخط الزمني')).toBeInTheDocument();
    expect(within(dialog).getByText(/فتح الموقع على الخريطة/)).toHaveAttribute('href', expect.stringContaining('maps.google.com'));
  });

  it('يلغي رحلة عبر إجراء المراقبة، بسببه', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<OrdersPage />);
    await screen.findAllByText('أحمد');

    const row = within(screen.getByRole('table')).getAllByText('مشوار')[0].closest('tr') as HTMLElement;
    await user.click(within(row).getByRole('button', { name: 'تفاصيل' }));
    await user.click(screen.getByRole('button', { name: 'إجراء على الطلب' }));

    const modal = screen.getAllByRole('dialog').at(-1) as HTMLElement;
    await user.type(within(modal).getAllByRole('textbox')[0], 'طلب مكرر من نفس العميل');
    await user.click(within(modal).getByRole('button', { name: 'تنفيذ' }));

    // One function decides the move and the money; `admin_cancel_request` is
    // called inside it, not from here.
    await waitFor(() =>
      expect(mock.client.rpc).toHaveBeenCalledWith(
        'admin_moderate_order',
        expect.objectContaining({ p_kind: 'ride', p_order_id: 'req-1', p_action: 'cancel', p_reason: 'طلب مكرر من نفس العميل' }),
      ),
    );
    expect(await screen.findByText('الطلب اتلغى')).toBeInTheDocument();
  });

  it('يسجّل استردادًا بحالة معلّقة', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<OrdersPage />);
    await screen.findAllByText('أحمد');

    const row = within(screen.getByRole('table')).getAllByText('شحنة')[0].closest('tr') as HTMLElement;
    await user.click(within(row).getByRole('button', { name: 'تفاصيل' }));
    await user.click(screen.getByRole('button', { name: 'تسجيل استرداد' }));
    await user.click(screen.getByRole('button', { name: 'تسجيل' }));

    await waitFor(() => {
      const insert = mock.calls.find((call) => call.table === 'transactions' && call.action === 'insert');
      expect(insert?.payload).toMatchObject({ type: 'refund', status: 'pending', amount: 120 });
    });
  });

  it('يعرض حالة فراغ عند عدم وجود طلبات', async () => {
    useSupabaseMock(
      createSupabaseMock({
        tables: {
          requests: { data: [], error: null },
          trips: { data: [] },
          shipments: { data: [] },
          grocery_orders: { data: [] },
          school_invoices: { data: [] },
          users: { data: [] },
        },
      }),
    );
    renderPage(<OrdersPage />);
    expect(await screen.findByText('لا طلبات في هذا التبويب')).toBeInTheDocument();
  });
});
