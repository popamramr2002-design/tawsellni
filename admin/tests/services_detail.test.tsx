import { beforeEach, describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import ServiceDetailPage from '@/app/services/detail/page';
import ServicesPage from '@/app/services/page';
import { createSupabaseMock, type QueryRecord } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn(), refresh: vi.fn() }),
  useSearchParams: () => new URLSearchParams('code=ride'),
  usePathname: () => '/services/detail',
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

/** The name the screen must show, taken from the card rather than typed again. */
const RIDE_NAME = cards.find((row) => row.code === 'ride')?.name_ar ?? '';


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

const settings = (record: QueryRecord) => {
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
      // The scope card draws its classes from `service_vehicle_types` joined to
      // `vehicle_types`, so a test that leaves them out draws no classes at all
      // — which is not the screen failing, it is the fixture being older than
      // the page. These are the live names and keys.
      vehicle_types: {
        data: [
          { key: 'private', name_ar: 'ملاكي', sort_order: 10 },
          { key: 'van', name_ar: 'فان', sort_order: 20 },
          { key: 'bus', name_ar: 'أتوبيس', sort_order: 30 },
          { key: 'scooter', name_ar: 'موتوسيكل', sort_order: 40 },
        ],
        error: null,
      },
      service_vehicle_types: {
        data: [
          { service_type_id: 't1', vehicle_type_key: 'scooter', base_fare: null, per_km: null, per_min: null, min_fare: null, hourly_rate: null },
          { service_type_id: 't1', vehicle_type_key: 'private', base_fare: null, per_km: null, per_min: null, min_fare: null, hourly_rate: null },
          { service_type_id: 't2', vehicle_type_key: 'scooter', base_fare: null, per_km: null, per_min: null, min_fare: null, hourly_rate: null },
          { service_type_id: 't2', vehicle_type_key: 'van', base_fare: null, per_km: null, per_min: null, min_fare: null, hourly_rate: null },
        ],
        error: null,
      },
      app_settings: settings,
    },
  });

const openOutside = async (user: ReturnType<typeof userEvent.setup>) => {
  await screen.findByRole('heading', { name: 'داخل المدينة' });
  await user.click(screen.getByRole('tab', { name: /خارج المدينة/ }));
  return screen.findByRole('heading', { name: 'خارج المدينة' });
};

describe('مساحة الخدمة — المركبات والتسعير', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('تعرض النطاق وأسعاره ومركباته في تبويب واحد', async () => {
    const user = userEvent.setup();
    useSupabaseMock(mock());
    renderPage(<ServiceDetailPage />);

    expect(await screen.findByRole('heading', { name: 'داخل المدينة' })).toBeInTheDocument();
    expect(screen.getByLabelText('داخل المدينة — base_fare')).toHaveValue('10');
    expect(screen.getByRole('switch', { name: 'إظهار موتوسيكل في داخل المدينة' })).toBeInTheDocument();
    expect(screen.getByRole('switch', { name: /ظاهرة في التطبيق/ })).toBeInTheDocument();
    expect(screen.getByText('المركبات داخل «داخل المدينة» وتسعيرها')).toBeInTheDocument();

    const outside = await openOutside(user);
    expect(outside).toBeInTheDocument();
    expect(screen.getByLabelText('خارج المدينة — base_fare')).toHaveValue('30');
    expect(screen.getAllByText('فان').length).toBeGreaterThan(0);
  });

  it('إخفاء الموتوسيكل داخل المدينة لا يخفيه خارج المدينة', async () => {
    const user = userEvent.setup();
    const mockInstance = useSupabaseMock(mock());
    renderPage(<ServiceDetailPage />);

    await screen.findByRole('heading', { name: 'داخل المدينة' });
    await user.click(screen.getByRole('switch', { name: 'إظهار موتوسيكل في داخل المدينة' }));
    const rate = screen.getByLabelText('سعر الساعة لـ موتوسيكل في داخل المدينة');
    await user.clear(rate);
    await user.type(rate, '85');
    await user.click(screen.getByRole('button', { name: 'حفظ التغييرات' }));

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
  });

  it('إضافة مركبة إلى خارج المدينة تكتب صف في service_vehicle_types لخارج المدينة فقط', async () => {
    const user = userEvent.setup();
    const mockInstance = useSupabaseMock(mock());
    renderPage(<ServiceDetailPage />);

    await openOutside(user);
    await user.type(screen.getByLabelText('مركبة جديدة في خارج المدينة'), 'أتوبيس');
    await user.click(screen.getByRole('button', { name: 'إضافة إلى خارج المدينة' }));

    await waitFor(() => {
      const inserts = mockInstance.calls.filter(
        (call) => call.table === 'service_vehicle_types' && call.action === 'insert',
      );
      expect(inserts).toHaveLength(1);
      expect(inserts[0].payload).toMatchObject({
        service_type_id: 't2',
        vehicle_type_key: 'bus',
        active: true,
      });
    });
    // The class list is the rows now, so the save button no longer writes
    // `variants` at all.
    const variantWrites = mockInstance.calls.filter(
      (call) => call.table === 'service_types' && call.action === 'update' &&
        'variants' in ((call.payload as Record<string, unknown>) ?? {}),
    );
    expect(variantWrites).toHaveLength(0);
  });

  it('حذف مركبة من داخل المدينة يحذف صفها ولا يمسّ خارج المدينة', async () => {
    const user = userEvent.setup();
    const mockInstance = useSupabaseMock(mock());
    renderPage(<ServiceDetailPage />);

    await screen.findByRole('heading', { name: 'داخل المدينة' });
    await user.click(screen.getByRole('button', { name: 'حذف ملاكي من داخل المدينة' }));

    await waitFor(() => {
      const deletes = mockInstance.calls.filter(
        (call) => call.table === 'service_vehicle_types' && call.action === 'delete',
      );
      expect(deletes).toHaveLength(1);
      expect(deletes[0].filters).toContainEqual({ kind: 'eq', column: 'service_type_id', value: 't1' });
      expect(deletes[0].filters).toContainEqual({ kind: 'eq', column: 'vehicle_type_key', value: 'private' });
    });
  });

  it('يعرض ملخص النطاقات والمركبات لكل خدمة في قائمة الخدمات', async () => {
    useSupabaseMock(mock());
    renderPage(<ServicesPage />);
    await screen.findAllByText(RIDE_NAME);
    expect(screen.getAllByText('داخل المدينة').length).toBeGreaterThan(0);
    expect(screen.getAllByText('خارج المدينة').length).toBeGreaterThan(0);
    expect(screen.getAllByText(/2 من 2 مركبة/).length).toBeGreaterThan(0);
    expect(screen.getByRole('link', { name: `فتح ${RIDE_NAME}` })).toHaveAttribute(
      'href',
      '/services/detail?code=ride',
    );
  });
});
