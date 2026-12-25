import { beforeEach, describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import SchoolsPage from '@/app/schools/page';
import SchoolEditPage from '@/app/schools/edit/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

const push = vi.fn();
let search = '';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn(), refresh: vi.fn() }),
  useSearchParams: () => new URLSearchParams(search),
  usePathname: () => '/schools',
}));

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const schools = [
  {
    id: 'sc1',
    name: 'مدرسة النيل',
    area: 'مدينة نصر',
    address: 'شارع ٩',
    phone: '02234567',
    logo_url: null,
    active: true,
    monthly_price: 900,
    quarterly_price: 2500,
    annual_price: 9000,
    stages: ['ابتدائي', 'إعدادي'],
    lat: 30.05,
    lng: 31.34,
    sibling_discount_second: 10,
    sibling_discount_third: 15,
    registration_fee: 150,
  },
  {
    id: 'sc2',
    name: 'مدرسة الأفق',
    area: 'المعادي',
    address: 'شارع ٢٠٠',
    phone: null,
    logo_url: null,
    active: false,
    monthly_price: 1100,
    quarterly_price: 3000,
    annual_price: 10000,
    stages: ['ثانوي'],
    lat: 29.96,
    lng: 31.25,
    sibling_discount_second: 5,
    sibling_discount_third: 10,
    registration_fee: 200,
  },
];

const routes = [{ id: 'r1', school_id: 'sc1', name: 'خط أ', direction: 'morning', seats: 12, active: true }];
const students = [{ id: 'st1', school_id: 'sc1', name: 'يوسف', grade: 'الثالث', active: true }];
const invoices = [
  { id: 'i1', school_id: 'sc1', period: '2026-11', total: 900, status: 'pending', due_date: '2026-11-30' },
];

const makeMock = () =>
  createSupabaseMock({
    tables: {
      schools: { data: schools, error: null },
      school_routes: { data: routes, error: null },
      students: { data: students, error: null },
      school_invoices: { data: invoices, error: null },
    },
  });

describe('صفحة المدارس', () => {
  beforeEach(() => {
    push.mockReset();
    search = '';
  });

  it('يعرض المدارس مع عدد الطلاب والخطوط', async () => {
    useSupabaseMock(makeMock());
    renderPage(<SchoolsPage />);

    expect((await screen.findAllByText('مدرسة النيل')).length).toBeGreaterThan(0);
    expect(screen.getByText('2 من 2 مدرسة')).toBeInTheDocument();
    const row = within(screen.getByRole('table')).getAllByText('مدرسة النيل')[0].closest('tr') as HTMLElement;
    expect(row).toHaveTextContent('1');
  });

  it('يفلتر بالبحث', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<SchoolsPage />);
    await screen.findAllByText('مدرسة النيل');

    await user.type(screen.getByPlaceholderText('بالاسم أو المنطقة أو الهاتف'), 'الأفق');

    await waitFor(() => expect(screen.queryAllByText('مدرسة النيل')).toHaveLength(0));
    expect(screen.getAllByText('مدرسة الأفق').length).toBeGreaterThan(0);
  });

  it('يفتح الطلاب من الجدول', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<SchoolsPage />);
    await screen.findAllByText('مدرسة النيل');
    const row = within(screen.getByRole('table')).getAllByText('مدرسة النيل')[0].closest('tr') as HTMLElement;

    await user.click(within(row).getByRole('button', { name: 'طلاب' }));

    const dialog = screen.getByRole('dialog', { name: 'مدرسة النيل' });
    expect(within(dialog).getByText('يوسف')).toBeInTheDocument();
    expect(within(dialog).getByText('الثالث')).toBeInTheDocument();
  });

  it('يعرض الفواتير المعلّقة في النافذة', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<SchoolsPage />);
    await screen.findAllByText('مدرسة النيل');
    const row = within(screen.getByRole('table')).getAllByText('مدرسة النيل')[0].closest('tr') as HTMLElement;

    await user.click(within(row).getByRole('button', { name: 'فواتير' }));
    const dialog = screen.getByRole('dialog', { name: 'مدرسة النيل' });
    expect(within(dialog).getByText('2026-11')).toBeInTheDocument();
  });

  it('يحفظ بيانات المدرسة والأسعار', async () => {
    const user = userEvent.setup();
    search = '?id=sc1';
    const mock = useSupabaseMock(makeMock());
    renderPage(<SchoolEditPage />);

    const monthly = await screen.findByLabelText('اشتراك شهري');
    await waitFor(() => expect(monthly).toHaveValue('900'));
    // Select the loaded value and type over it, in one action. Neither
    // `clear()` nor `tripleClick` moves the caret in jsdom for this field, so the
    // keystrokes appended and the payload read «900950» — the page is an
    // uncontrolled react-hook-form input whose value is set once by `reset`, and
    // nothing in it rewrites the field while the operator types.
    await user.type(monthly, '950', { initialSelectionStart: 0, initialSelectionEnd: 3 });
    expect(monthly).toHaveValue('950');
    await user.click(screen.getAllByRole('button', { name: 'حفظ' })[0]);

    await waitFor(() => {
      const update = mock.calls.find((call) => call.table === 'schools' && call.action === 'update');
      expect((update?.payload as Record<string, unknown>).name).toBe('مدرسة النيل');
      expect(Number((update?.payload as Record<string, unknown>).monthly_price)).toBe(950);
      expect((update?.payload as Record<string, unknown>).stages).toEqual(['ابتدائي', 'إعدادي']);
    });
    await waitFor(() => expect(push).toHaveBeenCalledWith('/schools'));
  });

  it('يرفض حذف مدرسة لها طلاب أو خطوط', async () => {
    const user = userEvent.setup();
    search = '?id=sc1';
    useSupabaseMock(makeMock());
    renderPage(<SchoolEditPage />);
    await screen.findByLabelText('اشتراك شهري');

    await user.click(screen.getByRole('button', { name: 'حذف المدرسة' }));
    await user.click(screen.getByRole('button', { name: 'تأكيد' }));

    expect(await screen.findByText(/لا يمكن الحذف: للمدرسة طلاب أو خطوط/)).toBeInTheDocument();
  });

  it('يعرض حالة فراغ عند عدم وجود مدارس', async () => {
    useSupabaseMock(
      createSupabaseMock({
        tables: { schools: { data: [], error: null }, school_routes: { data: [] }, students: { data: [] }, school_invoices: { data: [] } },
      }),
    );
    renderPage(<SchoolsPage />);
    expect(await screen.findByText('لا مدارس بعد')).toBeInTheDocument();
  });
});
