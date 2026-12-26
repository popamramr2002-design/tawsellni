import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import UsersPage from '@/app/users/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const riders = Array.from({ length: 55 }, (_, index) => ({
  id: `r${index + 1}`,
  name: index === 0 ? 'أحمد راكب' : `راكب ${index + 1}`,
  phone: `0100000${String(index).padStart(4, '0')}`,
  role: 'rider',
  status: index === 1 ? 'blocked' : 'active',
  rating: 4.5,
  created_at: index === 0 ? '2026-11-30T10:00:00Z' : `2026-11-${String((index % 28) + 1).padStart(2, '0')}T10:00:00Z`,
}));

const users = [
  ...riders,
  {
    id: 'c1',
    name: 'كابتن محمود',
    phone: '01111111111',
    role: 'captain',
    status: 'active',
    rating: 4.9,
    created_at: '2026-11-10T10:00:00Z',
  },
  {
    id: 'a1',
    name: 'مدير النظام',
    phone: '01222222222',
    role: 'admin',
    status: 'active',
    rating: 5,
    created_at: '2026-11-01T10:00:00Z',
  },
  {
    id: 'p1',
    name: 'وليد الأمر',
    phone: '01333333333',
    role: 'rider',
    status: 'active',
    rating: 4.2,
    created_at: '2026-11-05T10:00:00Z',
  },
];

const makeMock = () =>
  createSupabaseMock({
    tables: {
      users: { data: users, error: null },
      requests: {
        data: [
          { id: 'q1', rider_id: 'r1' },
          { id: 'q2', rider_id: 'r1' },
        ],
        error: null,
      },
      captain_profiles: {
        data: [{ user_id: 'c1', docs_verified: false, is_female_verified: true }],
        error: null,
      },
      vehicles: { data: [{ captain_id: 'c1', type: 'سيدان', brand: null, model: null, plate: 'أ ب ج ١٢٣' }], error: null },
      students: {
        data: [
          { id: 'st1', guardian_id: 'p1' },
          { id: 'st2', guardian_id: 'p1' },
        ],
        error: null,
      },
      school_subscriptions: { data: [{ id: 'sub1', guardian_id: 'p1', status: 'active' }], error: null },
      // A person can hold two roles; only one is the active one the app works
      // in. The row has to say which, in words.
      user_roles: {
        data: [
          { user_id: 'r1', role: 'delivery_agent', status: 'approved', active: true },
          { user_id: 'r1', role: 'rider', status: 'approved', active: false },
        ],
        error: null,
      },
    },
  });

describe('صفحة المستخدمين', () => {
  it('يعرض تبويب الركاب افتراضيًا مع عدد الطلبات', async () => {
    useSupabaseMock(makeMock());
    renderPage(<UsersPage />);

    expect((await screen.findAllByText('أحمد راكب')).length).toBeGreaterThan(0);
    expect(screen.getByText('56 حساب في هذا التبويب')).toBeInTheDocument();
    const row = within(screen.getByRole('table')).getByText('أحمد راكب').closest('tr') as HTMLElement;
    expect(row).toHaveTextContent('2');
  });

  it('ينتقل إلى الكباتن ويعرض المركبة وحالة الوثائق', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<UsersPage />);
    await screen.findAllByText('أحمد راكب');

    await user.click(screen.getByRole('tab', { name: 'الكباتن' }));

    await screen.findAllByText('كابتن محمود');
    const row = within(screen.getByRole('table')).getByText('كابتن محمود').closest('tr') as HTMLElement;
    expect(row).toHaveTextContent('سيدان');
    expect(within(row).getByText('ناقصة')).toBeInTheDocument();
    expect(within(row).getByRole('button', { name: 'تحقق' })).toBeInTheDocument();
  });

  it('يبني تبويب أولياء الأمور من أبناء مسجّلين', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<UsersPage />);
    await screen.findAllByText('أحمد راكب');

    await user.click(screen.getByRole('tab', { name: 'أولياء الأمور' }));

    await screen.findAllByText('وليد الأمر');
    const row = within(screen.getByRole('table')).getByText('وليد الأمر').closest('tr') as HTMLElement;
    expect(row).toHaveTextContent('2');
    expect(row).toHaveTextContent('1');
  });

  it('يبحث بالاسم عبر استعلام or', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<UsersPage />);
    await screen.findAllByText('أحمد راكب');

    await user.type(screen.getByLabelText('بحث'), 'أحمد');

    await waitFor(
      () => {
        const call = mock.calls.find(
          (entry) => entry.table === 'users' && entry.filters.some((filter) => filter.kind === 'or'),
        );
        expect(call).toBeTruthy();
      },
      { timeout: 8000 },
    );
    await waitFor(() => expect(screen.queryAllByText('راكب 3')).toHaveLength(0));
  });

  it('ينتقل بين الصفحات (20 لكل صفحة)', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<UsersPage />);
    await screen.findAllByText('أحمد راكب');
    expect(screen.getByText('صفحة 1 من 3 — 56 حساب')).toBeInTheDocument();

    await user.click(screen.getByRole('button', { name: 'التالي' }));

    expect(await screen.findByText('صفحة 2 من 3 — 56 حساب')).toBeInTheDocument();
  });

  it('يحظر الحساب بعد التأكيد', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<UsersPage />);
    await screen.findAllByText('أحمد راكب');
    const row = within(screen.getByRole('table')).getByText('أحمد راكب').closest('tr') as HTMLElement;

    await user.click(within(row).getByRole('button', { name: 'حظر' }));
    await user.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'حظر' }));

    await waitFor(() => {
      const update = mock.calls.find((call) => call.table === 'users' && call.action === 'update');
      expect(update?.payload).toMatchObject({ status: 'blocked' });
    });
  });

  it('يصدّر CSV للصفوف المعروضة', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<UsersPage />);
    await screen.findAllByText('أحمد راكب');

    await user.click(screen.getByRole('button', { name: 'تصدير CSV' }));

    expect(URL.createObjectURL).toHaveBeenCalled();
  });

  it('الدور النشط يسبق باقي الأدوار ويقول «نشط»', async () => {
    useSupabaseMock(makeMock());
    renderPage(<UsersPage />);
    await screen.findAllByText('أحمد راكب');

    const row = within(screen.getByRole('table')).getByText('أحمد راكب').closest('tr') as HTMLElement;
    const rolesCell = within(row).getAllByRole('cell')[2];
    const badges = Array.from((rolesCell.firstElementChild as HTMLElement).children) as HTMLElement[];
    // Two roles, and the row says which one is active, first — colour alone left
    // the admin reading the same two words before and after a change.
    expect(badges).toHaveLength(2);
    expect(badges[0].textContent).toMatch(/· نشط$/);
    expect(badges[1].textContent).not.toMatch(/نشط/);
  });

  it('تغيير الدور يكتب الدور النشط ويقول ما كتبه', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<UsersPage />);
    await screen.findAllByText('أحمد راكب');

    const row = within(screen.getByRole('table')).getByText('أحمد راكب').closest('tr') as HTMLElement;
    await user.click(within(row).getByRole('button', { name: 'الدور' }));

    const dialog = await screen.findByRole('dialog');
    await user.selectOptions(within(dialog).getByRole('combobox'), 'captain');
    await user.click(within(dialog).getByRole('button', { name: 'تأكيد التغيير' }));

    await waitFor(() => {
      const update = mock.calls.find((call) => call.table === 'users' && call.action === 'update');
      expect(update?.payload).toMatchObject({ role: 'captain' });
    });
    // The card says which value it wrote, and it is the active role it changed.
    expect(await screen.findByText(/الدور النشط لـ«أحمد راكب» أصبح/)).toBeInTheDocument();
  });
});
