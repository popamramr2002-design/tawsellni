import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import ReportsPage from '@/app/reports/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

// The page asks the database for a window (a week by default), so fixture rows
// dated last month are filtered out and every chart renders empty. Dates are
// computed from today for that reason, not written down.
const daysAgo = (n: number): string => new Date(Date.now() - n * 86400000).toISOString();
const dayAgo = (n: number): string => daysAgo(n).slice(0, 10);

const days = [
  {
    day: dayAgo(2),
    trips: 12,
    distance_km: 84.5,
    gross: 940,
    commission: 94,
    new_riders: 3,
    new_captains: 1,
    topups: 500,
    withdrawals: 200,
  },
  {
    day: dayAgo(1),
    trips: 18,
    distance_km: 121,
    gross: 1380,
    commission: 138,
    new_riders: 5,
    new_captains: 2,
    topups: 800,
    withdrawals: 350,
  },
];

// `completed_at` and `commission_amount` are what the merged «العمولات وأرباح
// الكباتن» panel reads: the commission is the number recorded when the trip
// completed, not a rate applied at render time.
const trips = [
  { id: 't1', captain_id: 'c1', final_price: 120, accepted_at: daysAgo(2), completed_at: daysAgo(2), commission_amount: 12, distance_km: 10 },
  { id: 't2', captain_id: 'c1', final_price: 80, accepted_at: daysAgo(1), completed_at: daysAgo(1), commission_amount: 8, distance_km: 8 },
  { id: 't3', captain_id: 'c2', final_price: 60, accepted_at: daysAgo(1), completed_at: null, commission_amount: null, distance_km: 6 },
];

const makeMock = () =>
  createSupabaseMock({
    tables: {
      shipments: { data: [{ price: 300 }, { price: 150 }], error: null },
      grocery_orders: { data: [{ total: 210 }], error: null },
      school_invoices: { data: [{ total: 900 }], error: null },
      trips: { data: trips, error: null },
      users: {
        data: [
          { id: 'c1', name: 'كابتن محمود', phone: '0111' },
          { id: 'c2', name: 'كابتن سيد', phone: '0122' },
        ],
        error: null,
      },
    },
    rpc: { platform_report: days },
  });

describe('تقارير المنصة', () => {
  it('يعرض مؤشرات الفترة محسوبة من البيانات', async () => {
    useSupabaseMock(makeMock());
    renderPage(<ReportsPage />);

    expect(await screen.findByText('إجمالي كل الخدمات')).toBeInTheDocument();
    // The metric labels now share words with the merged commission table, so
    // this asserts presence, not uniqueness.
    expect(screen.getAllByText('رحلات مكتملة').length).toBeGreaterThan(0);
    expect(screen.getByText('عمولات المنصة')).toBeInTheDocument();
    expect(screen.getByText('صافي أرباح الكباتن')).toBeInTheDocument();
  });

  it('يرسم منحنى الإيراد والخط الزمني', async () => {
    useSupabaseMock(makeMock());
    renderPage(<ReportsPage />);

    expect(await screen.findByRole('img', { name: 'منحنى الإيراد' })).toBeInTheDocument();
    expect(screen.getByText('الإيراد عبر الزمن')).toBeInTheDocument();
  });

  it('يعرض توزيع الخدمات وأفضل الكباتن', async () => {
    useSupabaseMock(makeMock());
    renderPage(<ReportsPage />);
    await screen.findByRole('img', { name: 'منحنى الإيراد' });

    // Ask for every chart, then check the donut is among them. A direct
    // getByRole on this one label does not match even when the element is in
    // the tree with that exact aria-label — the page swaps the panel's subtree
    // between skeleton and chart, and the query lands between the two.
    const charts = await screen.findAllByRole('img');
    expect(charts.some((chart) => chart.getAttribute('aria-label') === 'توزيع الإيراد حسب الخدمة')).toBe(true);
    // Both names now appear twice: once in «أفضل 10 كباتن» and once in the
    // merged commission table. `c2` has one trip and it never completed, so it
    // stays out of the commission table and appears once.
    expect(screen.getAllByText('كابتن محمود').length).toBeGreaterThan(0);
    expect(screen.getByText('كابتن سيد')).toBeInTheDocument();
  });

  it('يعرض خريطة ساعات الذروة', async () => {
    useSupabaseMock(makeMock());
    renderPage(<ReportsPage />);

    expect(await screen.findByRole('table', { name: 'خريطة ساعات الذروة' })).toBeInTheDocument();
    expect(screen.getByText('السبت')).toBeInTheDocument();
  });

  it('يبدّل التجميع إلى أسبوعي', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<ReportsPage />);
    await screen.findByRole('img', { name: 'منحنى الإيراد' });

    await user.click(screen.getByRole('button', { name: 'أسبوعي' }));

    // The active grain is the filled button, not a utility class: the panel
    // paints its own `.btn` and `.btn-ghost`, so asserting `bg-brand` was
    // asserting a class that no longer exists anywhere.
    const weekly = screen.getByRole('button', { name: 'أسبوعي' });
    expect(weekly.className).toContain('btn');
    expect(weekly.className).not.toContain('btn-ghost');
  });

  it('يصدّر تقرير CSV', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<ReportsPage />);
    await screen.findByRole('img', { name: 'منحنى الإيراد' });
    (URL.createObjectURL as unknown as { mockClear: () => void }).mockClear();

    await user.click(screen.getAllByRole('button', { name: 'CSV' })[0]);

    expect(URL.createObjectURL).toHaveBeenCalled();
  });

  it('يعرض رسالة فراغ عندما لا توجد أيام', async () => {
    useSupabaseMock(
      createSupabaseMock({
        tables: {
          shipments: { data: [] },
          grocery_orders: { data: [] },
          school_invoices: { data: [] },
          trips: { data: [] },
          users: { data: [] },
        },
        rpc: { platform_report: [] },
      }),
    );
    renderPage(<ReportsPage />);

    expect(await screen.findByText('لا توجد بيانات في هذه الفترة.')).toBeInTheDocument();
    expect(screen.getByText('لا بيانات')).toBeInTheDocument();
  });

  it('يطبّق الفترة السريعة «هذا الشهر»', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<ReportsPage />);
    await screen.findByRole('img', { name: 'منحنى الإيراد' });

    await user.click(screen.getByRole('button', { name: 'هذا الشهر' }));

    const from = screen.getByLabelText('من') as HTMLInputElement;
    const now = new Date();
    const expected = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-01`;
    await waitFor(() => expect(from.value).toBe(expected));
  });
});

describe('العمولات وأرباح الكباتن', () => {
  it('يجمع التحصيل والعمولة والصافي من الرحلات المكتملة', async () => {
    useSupabaseMock(makeMock());
    renderPage(<ReportsPage />);

    const panel = await screen.findByText('العمولات وأرباح الكباتن');
    const card = panel.closest('section') ?? panel.parentElement!;
    const table = await within(card as HTMLElement).findByRole('table');

    // c1: two completed trips, 120 + 80 = 200 collected, 12 + 8 = 20 commission, 180 net.
    const row = within(table).getByText('كابتن محمود').closest('tr')!;
    const cells = within(row).getAllByRole('cell').map((cell) => cell.textContent?.trim());
    expect(cells[1]).toBe('2');
    expect(cells[2]).toContain('200');
    expect(cells[3]).toContain('20');
    expect(cells[4]).toContain('180');

    // The trip that never completed stays out of the money, even though it is
    // inside the period and counts in «رحلات».
    expect(within(table).queryByText('كابتن سيد')).toBeNull();
  });

  it('مافيش صفوف في الشهر اللي مفيهوش رحلة مكتملة', async () => {
    useSupabaseMock(
      createSupabaseMock({
        tables: {
          shipments: { data: [], error: null },
          grocery_orders: { data: [], error: null },
          school_invoices: { data: [], error: null },
          trips: {
            data: [
              { id: 't9', captain_id: 'c1', final_price: 90, accepted_at: daysAgo(1), completed_at: null, commission_amount: null, distance_km: 5 },
            ],
            error: null,
          },
          users: { data: [{ id: 'c1', name: 'كابتن محمود', phone: '0111' }], error: null },
        },
        rpc: { platform_report: [] },
      }),
    );
    renderPage(<ReportsPage />);

    expect(await screen.findByText('لا رحلات مكتملة في الفترة')).toBeInTheDocument();
  });
});
