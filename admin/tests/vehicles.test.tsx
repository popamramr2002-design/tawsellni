import { beforeEach, describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import VehiclesPage from '@/app/vehicles/page';
import VehicleEditPage from '@/app/vehicles/edit/page';
import { createSupabaseMock, type QueryRecord } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

const push = vi.fn();
let search = '';

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn(), refresh: vi.fn() }),
  useSearchParams: () => new URLSearchParams(search),
  usePathname: () => '/vehicles',
}));

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const serviceCards = [
  { id: 's1', code: 'ride', name_ar: 'توصيل الركاب', name_en: 'Ride', icon: 'local_taxi', image_url: null, description: null, category: 'mobility', provider_type: 'captain', requester_type: 'rider', pricing_model: 'distance', requires_tracking: true, requires_approval: false, color_theme: '#FF6B35', sort_order: 1, active: true },
  { id: 's2', code: 'delivery_agent', name_ar: 'مندوب توصيل', name_en: 'Delivery', icon: 'delivery_dining', image_url: null, description: null, category: 'delivery', provider_type: 'captain', requester_type: 'rider', pricing_model: 'distance', requires_tracking: true, requires_approval: false, color_theme: '#FF6B35', sort_order: 2, active: true },
  { id: 's3', code: 'ship', name_ar: 'شحن وطرود', name_en: 'Shipping', icon: 'local_shipping', image_url: null, description: null, category: 'shipping', provider_type: 'captain', requester_type: 'rider', pricing_model: 'distance', requires_tracking: true, requires_approval: false, color_theme: '#FF6B35', sort_order: 3, active: true },
  { id: 's4', code: 'grocery', name_ar: 'طازة', name_en: 'Market', icon: 'shopping_basket', image_url: null, description: null, category: 'market', provider_type: 'captain', requester_type: 'rider', pricing_model: 'distance', requires_tracking: true, requires_approval: false, color_theme: '#FF6B35', sort_order: 4, active: true },
  { id: 's5', code: 'school', name_ar: 'مشوار المدرسة', name_en: 'School', icon: 'school', image_url: null, description: null, category: 'school', provider_type: 'captain', requester_type: 'parent', pricing_model: 'monthly', requires_tracking: true, requires_approval: false, color_theme: '#6C2BD9', sort_order: 5, active: true },
];

const serviceTypes = [
  { id: 't1', code: 'inside_city', name: 'داخل المدينة', variants: ['فان', 'ملاكي', 'موتوسيكل'], sort_order: 1, service_id: 's1' },
  { id: 't2', code: 'freight', name: 'الشحن والنقل', variants: ['فان'], sort_order: 2, service_id: 's3' },
  { id: 't4', code: 'sedan', name: 'سيدان', variants: ['ملاكي'], sort_order: 5, service_id: null },
  { id: 't3', code: 'ride', name: 'توصيل الركاب', variants: ['موتوسيكل', 'ملاكي'], sort_order: 9 },
];

const settings = (record: QueryRecord) => {
  const key = record.filters.find((filter) => filter.column === 'key')?.value;
  if (key === 'vehicle_details') {
    return {
      data: {
        value: {
          'inside_city:فان': { seats: 5, min_weight_kg: 10, max_weight_kg: 500, description: 'فان واسع للعائلات' },
          'inside_city:ملاكي': { seats: 4, min_weight_kg: 1, max_weight_kg: 60, description: 'سيارة ملاكي' },
        },
      },
      error: null,
    };
  }
  if (key === 'service_art') {
    return { data: { value: {} }, error: null };
  }
  if (key === 'vehicle_options') {
    return {
      data: {
        value: {
          'ride:scooter': { visible: true, hourly_rate: 60 },
          'ride:private': { visible: false, hourly_rate: 0 },
          'ride:tricycle': { visible: false, hourly_rate: 0 },
          'ride:van': { visible: false, hourly_rate: 0 },
          'ride:bus': { visible: false, hourly_rate: 0 },
        },
      },
      error: null,
    };
  }
  return { data: null, error: null };
};

const makeMock = () =>
  createSupabaseMock({
    tables: {
      services: { data: serviceCards, error: null },
      service_types: { data: serviceTypes, error: null },
      app_settings: settings,
    },
  });

describe('صفحة المركبات', () => {
  beforeEach(() => {
    push.mockReset();
    search = '';
  });

  it('يجمع المركبات من variants كل الخدمات', async () => {
    useSupabaseMock(makeMock());
    renderPage(<VehiclesPage />);

    expect((await screen.findAllByText('فان')).length).toBeGreaterThan(0);
    expect(screen.getAllByText('موتوسيكل').length).toBeGreaterThan(0);
    expect(screen.getAllByText('ملاكي').length).toBeGreaterThan(0);
    expect(screen.getByText('3 من 3 مركبة — كل مركبة مرة واحدة مع الخدمات التي تستخدمها')).toBeInTheDocument();
    // Legacy fare rows (سيدان) are not offered as services.
    expect(screen.queryByText('سيدان')).not.toBeInTheDocument();
    expect(screen.getAllByText('فان واسع للعائلات').length).toBeGreaterThan(0);
  });

  it('يفلتر حسب الخدمة', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<VehiclesPage />);
    await screen.findAllByText('فان');

    await user.selectOptions(screen.getByLabelText('متاحة لخدمة'), 'ship');

    await waitFor(() => expect(screen.queryAllByText('ملاكي')).toHaveLength(0));
    expect(screen.getAllByText('فان').length).toBeGreaterThan(0);
  });

  it('لا تعرض إضافة أو حذف مركبة من الكتالوج — القرار من صفحة الخدمة', async () => {
    useSupabaseMock(makeMock());
    renderPage(<VehiclesPage />);
    await screen.findAllByText('فان');

    expect(screen.queryByRole('link', { name: '+ إضافة مركبة' })).not.toBeInTheDocument();
    expect(screen.queryByRole('button', { name: 'حذف' })).not.toBeInTheDocument();
    expect(screen.getAllByText('تعديل المواصفات').length).toBeGreaterThan(0);
  });

  it('يعرض حالة فراغ عند عدم وجود مركبات', async () => {
    useSupabaseMock(
      createSupabaseMock({ tables: { service_types: { data: [], error: null }, app_settings: settings } }),
    );
    renderPage(<VehiclesPage />);
    expect(await screen.findByText('لا توجد مركبات')).toBeInTheDocument();
  });

  it('يحمل مواصفات المركبة وإتاحتها في نموذج التعديل', async () => {
    search = `?name=${encodeURIComponent('فان')}`;
    useSupabaseMock(makeMock());
    renderPage(<VehicleEditPage />);

    const seats = await screen.findByLabelText(/^عدد المقاعد/);
    await waitFor(() => expect(seats).toHaveValue('5'));
    await waitFor(() => expect(screen.getByLabelText(/^أقصى حمولة/)).toHaveValue('500'));
    expect(screen.getByRole('link', { name: /داخل المدينة/ })).toHaveAttribute(
      'href',
      '/services/detail?code=ride',
    );
    expect(screen.getByRole('link', { name: /شحن وطرود — خارج المدينة/ })).toHaveAttribute(
      'href',
      '/services/detail?code=ship',
    );
    // Legacy rows never appear as an availability option.
    expect(screen.queryByRole('link', { name: /سيدان|سكوتر/ })).not.toBeInTheDocument();
  });

  it('توجّه نموذج الإضافة إلى صفحة الخدمة', async () => {
    useSupabaseMock(makeMock());
    renderPage(<VehicleEditPage />);

    expect(await screen.findByText('المركبة تُضاف من الخدمة')).toBeInTheDocument();
    expect(screen.getByRole('link', { name: 'فتح الخدمات' })).toHaveAttribute('href', '/services');
    expect(screen.queryByLabelText(/^اسم المركبة/)).not.toBeInTheDocument();
  });

  it('يمنع أقصى حمولة أقل من الأدنى', async () => {
    const user = userEvent.setup();
    search = `?name=${encodeURIComponent('فان')}`;
    useSupabaseMock(makeMock());
    renderPage(<VehicleEditPage />);
    await screen.findByLabelText(/^اسم المركبة/);

    const max = screen.getByLabelText(/^أقصى حمولة/);
    await waitFor(() => expect(max).toHaveValue('500'));
    await user.clear(max);
    await user.type(max, '0');
    await user.click(screen.getAllByRole('button', { name: 'حفظ' })[0]);

    expect(await screen.findByText('أقصى حمولة يجب ألا تقل عن أدناها')).toBeInTheDocument();
  });
});
