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

  it('يعرض كل خدمة باسمها من صفها، وبلا اسم إنجليزي على الشاشة', async () => {
    renderPage(<ServicesPage />);
    expect((await screen.findAllByText('مشوار')).length).toBeGreaterThan(0);
    expect(screen.getAllByText(SHIP_NAME).length).toBeGreaterThan(0);
    // §5: the only Latin a person reads is a digit or an order code.
    expect(screen.queryByText('Ride')).not.toBeInTheDocument();
    expect(screen.getAllByRole('link', { name: /فتح / }).length).toBe(2);
  });

  it('يفلتر بالبحث النصي', async () => {
    const user = userEvent.setup();
    renderPage(<ServicesPage />);
    await screen.findAllByText('مشوار');

    await user.type(screen.getByPlaceholderText('بالاسم العربي'), 'شحن');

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
    expect(await screen.findByText('«مشوار» اتخفت من التطبيق')).toBeInTheDocument();
  });

  it('البطاقة تفتح الخدمة، ومفيش حذف أو تعديل عليها', async () => {
    renderPage(<ServicesPage />);
    await screen.findAllByText('مشوار');

    // §9: deleting and editing the card live on the detail page. The card has
    // one job — it opens the service.
    expect(screen.queryByRole('button', { name: 'حذف' })).not.toBeInTheDocument();
    const open = screen.getAllByRole('link', { name: /فتح / })[0];
    expect(open).toHaveAttribute('href', expect.stringContaining('/services/detail?code='));
  });

  it('يعرض حالة فراغ مع دعوة لإضافة خدمة', async () => {
    useSupabaseMock(createSupabaseMock({ tables: { services: { data: [], error: null } } }));
    renderPage(<ServicesPage />);

    expect(await screen.findByText('مفيش خدمات لسه')).toBeInTheDocument();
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
