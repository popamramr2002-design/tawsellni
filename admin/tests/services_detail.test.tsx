import { beforeEach, describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import ServicesPage from '@/app/services/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn(), refresh: vi.fn() }),
  useSearchParams: () => new URLSearchParams(''),
  usePathname: () => '/services',
}));
vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const cards = [
  {
    id: 's1',
    code: 'ride',
    name_ar: 'توصيل الركاب',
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
];

const types = [
  {
    id: 't1',
    code: 'inside_city',
    name: 'داخل المدينة',
    icon: 'location_city',
    base_fare: 10,
    per_km: 6,
    per_min: 1,
    min_fare: 20,
    hourly_rate: 90,
    scope: 'inside_city',
    variants: ['موتوسيكل', 'ملاكي'],
    sort_order: 1,
    active: true,
    service_id: 's1',
  },
  {
    id: 't2',
    code: 'intercity',
    name: 'خارج المدينة',
    icon: 'map',
    base_fare: 30,
    per_km: 9,
    per_min: 1.2,
    min_fare: 90,
    hourly_rate: 140,
    scope: 'intercity',
    variants: ['موتوسيكل', 'فان'],
    sort_order: 2,
    active: true,
    service_id: 's1',
  },
];

const settings = (record: { filters: { column: string; value: unknown }[] }) => {
  const key = record.filters.find((filter) => filter.column === 'key')?.value;
  if (key === 'vehicle_details') {
    return {
      data: {
        value: {
          'inside_city:موتوسيكل': {
            seats: 1,
            min_weight_kg: 1,
            max_weight_kg: 25,
            description: 'موتوسيكل سريع',
          },
        },
      },
      error: null,
    };
  }
  if (key === 'service_art') return { data: { value: {} }, error: null };
  if (key === 'vehicle_options') {
    return {
      data: {
        value: {
          'inside_city:موتوسيكل': { visible: true, hourly_rate: 60 },
          'intercity:موتوسيكل': { visible: true, hourly_rate: 0 },
        },
      },
      error: null,
    };
  }
  return { data: null, error: null };
};

const mock = () =>
  createSupabaseMock({
    tables: {
      services: { data: cards, error: null },
      service_types: { data: types, error: null },
      app_settings: settings,
    },
  });

const openDetails = async (user: ReturnType<typeof userEvent.setup>) => {
  await screen.findAllByText('توصيل الركاب');
  await user.click(screen.getByRole('button', { name: 'تفاصيل توصيل الركاب' }));
  return screen.findByRole('dialog', { name: 'تفاصيل: توصيل الركاب' });
};

describe('تفاصيل الخدمة — نطاقات داخل وخارج المدينة', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('يعرض داخل المدينة وخارج المدينة كمجالين منفصلين، والموتوسيكل في الاثنين', async () => {
    const user = userEvent.setup();
    useSupabaseMock(mock());
    renderPage(<ServicesPage />);
    const dialog = await openDetails(user);

    expect(within(dialog).getByRole('heading', { name: 'داخل المدينة' })).toBeInTheDocument();
    expect(within(dialog).getByRole('heading', { name: 'خارج المدينة' })).toBeInTheDocument();
    // The motorbike is listed once inside and once outside.
    expect(within(dialog).getAllByText('موتوسيكل')).toHaveLength(2);
    expect(within(dialog).getByRole('switch', { name: 'إظهار موتوسيكل في داخل المدينة' })).toBeInTheDocument();
    expect(within(dialog).getByRole('switch', { name: 'إظهار موتوسيكل في خارج المدينة' })).toBeInTheDocument();
    // The fare of each scope is editable on its own row.
    expect(within(dialog).getByLabelText('داخل المدينة — base_fare')).toHaveValue('10');
    expect(within(dialog).getByLabelText('خارج المدينة — base_fare')).toHaveValue('30');
    // No card-level switches that do nothing here.
    expect(within(dialog).queryByRole('switch', { name: 'ظاهرة في التطبيق' })).not.toBeInTheDocument();
  });

  it('إخفاء الموتوسيكل داخل المدينة لا يخفيه خارج المدينة', async () => {
    const user = userEvent.setup();
    const mockInstance = useSupabaseMock(mock());
    renderPage(<ServicesPage />);
    const dialog = await openDetails(user);

    await user.click(within(dialog).getByRole('switch', { name: 'إظهار موتوسيكل في داخل المدينة' }));
    const rate = within(dialog).getByLabelText('سعر الساعة لـ موتوسيكل في داخل المدينة');
    await user.clear(rate);
    await user.type(rate, '85');

    await user.click(within(dialog).getByRole('button', { name: 'حفظ التغييرات' }));

    await waitFor(() => {
      const upserts = mockInstance.calls.filter(
        (call) => call.table === 'app_settings' && call.action === 'upsert',
      );
      expect(upserts.length).toBe(2);
      const options = upserts.find((call) => (call.payload as { key?: string }).key === 'vehicle_options');
      expect(options).toBeTruthy();
      const value = (options?.payload as { value: Record<string, { visible: boolean; hourly_rate: number }> }).value;
      expect(value['inside_city:موتوسيكل']).toEqual({ visible: false, hourly_rate: 85 });
      expect(value['intercity:موتوسيكل']).toEqual({ visible: true, hourly_rate: 0 });
    });
    expect(screen.queryByRole('dialog', { name: 'تفاصيل: توصيل الركاب' })).not.toBeInTheDocument();
  });

  it('إضافة مركبة إلى خارج المدينة تكتب variants على صف خارج المدينة فقط', async () => {
    const user = userEvent.setup();
    const mockInstance = useSupabaseMock(mock());
    renderPage(<ServicesPage />);
    const dialog = await openDetails(user);

    await user.type(within(dialog).getByLabelText('مركبة جديدة في خارج المدينة'), 'أتوبيس');
    await user.click(within(dialog).getByRole('button', { name: 'إضافة إلى خارج المدينة' }));
    await user.click(within(dialog).getByRole('button', { name: 'حفظ التغييرات' }));

    await waitFor(() => {
      const updates = mockInstance.calls.filter(
        (call) => call.table === 'service_types' && call.action === 'update',
      );
      expect(updates).toHaveLength(1);
      expect(updates[0].filters).toContainEqual({ kind: 'eq', column: 'id', value: 't2' });
      expect((updates[0].payload as { variants: string[] }).variants).toEqual(['موتوسيكل', 'فان', 'أتوبيس']);
    });
  });

  it('حذف مركبة من داخل المدينة لا يمسّ قائمة خارج المدينة', async () => {
    const user = userEvent.setup();
    const mockInstance = useSupabaseMock(mock());
    renderPage(<ServicesPage />);
    const dialog = await openDetails(user);

    await user.click(within(dialog).getByRole('button', { name: 'حذف ملاكي من داخل المدينة' }));
    await user.click(within(dialog).getByRole('button', { name: 'حفظ التغييرات' }));

    await waitFor(() => {
      const updates = mockInstance.calls.filter(
        (call) => call.table === 'service_types' && call.action === 'update',
      );
      expect(updates).toHaveLength(1);
      expect(updates[0].filters).toContainEqual({ kind: 'eq', column: 'id', value: 't1' });
      expect((updates[0].payload as { variants: string[] }).variants).toEqual(['موتوسيكل']);
    });
  });

  it('يعرض ملخص النطاقات والمركبات لكل خدمة في القائمة', async () => {
    useSupabaseMock(mock());
    renderPage(<ServicesPage />);
    await screen.findAllByText('توصيل الركاب');
    expect(screen.getAllByText('داخل المدينة').length).toBeGreaterThan(0);
    expect(screen.getAllByText('خارج المدينة').length).toBeGreaterThan(0);
    expect(screen.getAllByText('2/2 مركبة')).toHaveLength(2);
  });
});
