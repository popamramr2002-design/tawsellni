import { describe, expect, it, vi, beforeEach } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import ServicesPage from '@/app/services/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('next/navigation', () => ({
  usePathname: () => '/services',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn(), refresh: vi.fn() }),
  useSearchParams: () => new URLSearchParams(''),
}));
vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const services = [
  {
    id: 's1',
    code: 'ride',
    name_ar: 'مشوار',
    name_en: 'Ride',
    icon: 'local_taxi',
    image_url: null,
    description: null,
    category: 'mobility',
    provider_type: 'captain',
    requester_type: 'rider',
    pricing_model: 'distance',
    requires_tracking: true,
    requires_approval: false,
    color_theme: '#FF6B35',
    sort_order: 1,
    active: true,
  },
  {
    id: 's2',
    code: 'ship',
    name_ar: 'شحن وطرود',
    name_en: 'Shipping',
    icon: 'local_shipping',
    image_url: null,
    description: null,
    category: 'logistics',
    provider_type: 'captain',
    requester_type: 'rider',
    pricing_model: 'distance',
    requires_tracking: true,
    requires_approval: false,
    color_theme: '#1B3A5C',
    sort_order: 2,
    active: false,
  },
];

/** The name the screen must show, taken from the row rather than typed again. */
const SHIP_NAME = services.find((row) => row.code === 'ship')?.name_ar ?? '';


describe('صفحة الخدمات', () => {
  beforeEach(() => {
    useSupabaseMock(createSupabaseMock({ tables: { services: { data: services, error: null } } }));
  });

  it('يعرض الخدمات مع أسمائها العربية والإنجليزية', async () => {
    renderPage(<ServicesPage />);
    expect((await screen.findAllByText('مشوار')).length).toBeGreaterThan(0);
    expect(screen.getAllByText(SHIP_NAME).length).toBeGreaterThan(0);
    expect(screen.getAllByText('Ride').length).toBeGreaterThan(0);
    expect(screen.getByText('2 من 2 خدمة — الخدمات والمركبات في قائمة واحدة')).toBeInTheDocument();
  });

  it('يفلتر بالبحث النصي', async () => {
    const user = userEvent.setup();
    renderPage(<ServicesPage />);
    await screen.findAllByText('مشوار');

    await user.type(screen.getByPlaceholderText('بالاسم العربي أو الإنجليزي'), 'شحن');

    await waitFor(() => expect(screen.queryAllByText('مشوار')).toHaveLength(0));
    expect(screen.getAllByText(SHIP_NAME).length).toBeGreaterThan(0);
  });

  it('يفلتر بالتصنيف', async () => {
    const user = userEvent.setup();
    renderPage(<ServicesPage />);
    await screen.findAllByText('مشوار');

    await user.selectOptions(screen.getByLabelText('التصنيف'), 'logistics');

    await waitFor(() => expect(screen.queryAllByText('مشوار')).toHaveLength(0));
    expect(screen.getAllByText(SHIP_NAME).length).toBeGreaterThan(0);
  });

  it('يبدّل حالة الظهور ويحدّث الصف', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(
      createSupabaseMock({ tables: { services: { data: services, error: null } } }),
    );
    renderPage(<ServicesPage />);
    await screen.findAllByText('مشوار');

    // The switch is named for the service it controls, not for the action: the
    // state is aria-checked, and a name that flips with the state would be read
    // twice by a screen reader.
    await user.click(screen.getByRole('switch', { name: 'مشوار' }));

    await waitFor(() => {
      const update = mock.calls.find((call) => call.table === 'services' && call.action === 'update');
      expect(update).toBeTruthy();
      expect(update?.payload).toMatchObject({ active: false });
    });
    expect(await screen.findByText('تم إخفاء «مشوار» من التطبيق')).toBeInTheDocument();
  });

  it('يطلب تأكيد الحذف قبل تنفيذه', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(
      createSupabaseMock({ tables: { services: { data: services, error: null } } }),
    );
    renderPage(<ServicesPage />);
    await screen.findAllByText('مشوار');
    const card = screen.getByRole('heading', { name: 'مشوار' }).closest('article');
    expect(card).not.toBeNull();

    await user.click(within(card as HTMLElement).getByRole('button', { name: 'حذف' }));
    expect(screen.getByRole('dialog', { name: 'حذف «مشوار»' })).toBeInTheDocument();

    await user.click(screen.getByRole('button', { name: 'تأكيد' }));

    await waitFor(() => {
      const deletion = mock.calls.find((call) => call.table === 'services' && call.action === 'delete');
      expect(deletion).toBeTruthy();
      expect(deletion?.filters).toContainEqual({ kind: 'eq', column: 'id', value: 's1' });
    });
    expect(await screen.findByText('تم حذف «مشوار»')).toBeInTheDocument();
  });

  it('يعرض حالة فراغ مع دعوة لإضافة خدمة', async () => {
    useSupabaseMock(createSupabaseMock({ tables: { services: { data: [], error: null } } }));
    renderPage(<ServicesPage />);

    expect(await screen.findByText('لا توجد خدمات بعد')).toBeInTheDocument();
    expect(screen.getAllByRole('link', { name: '+ إضافة خدمة' }).length).toBeGreaterThan(0);
  });

  it('يعرض خطأ مع زر إعادة المحاولة', async () => {
    useSupabaseMock(
      createSupabaseMock({
        tables: { services: { data: [], error: { message: 'permission denied' } } },
      }),
    );
    renderPage(<ServicesPage />);

    expect(await screen.findByText(/تعذّر تحميل الخدمات/)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'إعادة المحاولة' })).toBeInTheDocument();
  });
});
