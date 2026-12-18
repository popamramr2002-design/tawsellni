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
    code: 'ride',
    name: 'توصيل الركاب',
    icon: 'local_taxi',
    base_fare: 10,
    per_km: 6,
    per_min: 1,
    min_fare: 20,
    hourly_rate: 90,
    scope: 'inside_city',
    variants: ['موتوسيكل', 'ملاكي'],
    sort_order: 1,
    active: true,
  },
];

const settings = (record: { filters: { column: string; value: unknown }[] }) => {
  const key = record.filters.find((filter) => filter.column === 'key')?.value;
  if (key === 'vehicle_details') {
    return {
      data: { value: { 'ride:موتوسيكل': { seats: 1, min_weight_kg: 1, max_weight_kg: 25, description: 'موتوسيكل سريع' } } },
      error: null,
    };
  }
  if (key === 'service_art') return { data: { value: {} }, error: null };
  if (key === 'vehicle_options') {
    return {
      data: {
        value: {
          'ride:scooter': { visible: true, hourly_rate: 60 },
          'ride:private': { visible: false, hourly_rate: 0 },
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

describe('تفاصيل الخدمة', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('تفتح تفاصيل الخدمة وتعرض مركباتها وتحفظ التغييرات', async () => {
    const user = userEvent.setup();
    const mockInstance = useSupabaseMock(mock());
    renderPage(<ServicesPage />);

    await screen.findAllByText('توصيل الركاب');
    await user.click(screen.getByRole('button', { name: 'تفاصيل توصيل الركاب' }));

    const dialog = await screen.findByRole('dialog', { name: 'تفاصيل: توصيل الركاب' });
    expect(within(dialog).getAllByText('موتوسيكل').length).toBeGreaterThan(0);
    expect(within(dialog).getAllByText('ملاكي').length).toBeGreaterThan(0);
    expect(within(dialog).getAllByText('متاحة').length).toBeGreaterThan(0);

    // Turn the motorbike off, change its hourly rate and save.
    const toggle = within(dialog).getByRole('switch', { name: /إظهار موتوسيكل/ });
    await user.click(toggle);
    const rate = within(dialog).getByLabelText('سعر الساعة لـ موتوسيكل');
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
      expect((options?.payload as { value: Record<string, { visible: boolean; hourly_rate: number }> }).value['ride:scooter']).toEqual({
        visible: false,
        hourly_rate: 85,
      });
    });
    expect(screen.queryByRole('dialog', { name: 'تفاصيل: توصيل الركاب' })).not.toBeInTheDocument();
  });

  it('لا يظهر مفتاحات معطّلة في صفحة التفاصيل', async () => {
    const user = userEvent.setup();
    useSupabaseMock(mock());
    renderPage(<ServicesPage />);

    await screen.findAllByText('توصيل الركاب');
    await user.click(screen.getByRole('button', { name: 'تفاصيل توصيل الركاب' }));

    const dialog = await screen.findByRole('dialog', { name: 'تفاصيل: توصيل الركاب' });
    // The card settings live in /services/edit, so the panel must not offer
    // switches that do nothing.
    expect(within(dialog).queryByRole('switch', { name: 'ظاهرة في التطبيق' })).not.toBeInTheDocument();
    expect(within(dialog).queryByRole('switch', { name: 'يتطلّب تتبّعًا' })).not.toBeInTheDocument();
    // But it does offer the per-vehicle show/hide switches.
    expect(within(dialog).getByRole('switch', { name: /إظهار موتوسيكل/ })).toBeInTheDocument();
  });

  it('يعرض عدد المركبات لكل خدمة في القائمة', async () => {
    useSupabaseMock(mock());
    renderPage(<ServicesPage />);
    await screen.findAllByText('توصيل الركاب');
    // The ride service offers the five ride vehicles (موتوسيكل, ملاكي, توك توك,
    // فان, أتوبيس), so its vehicle count is 5.
    expect(screen.getAllByText('5').length).toBeGreaterThan(0);
  });
});
