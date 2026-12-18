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

const serviceTypes = [
  { id: 't1', code: 'inside_city', name: 'داخل المدينة', variants: ['فان', 'ملاكي'], sort_order: 1 },
  { id: 't2', code: 'freight', name: 'الشحن والنقل', variants: ['فان'], sort_order: 2 },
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
    tables: { service_types: { data: serviceTypes, error: null }, app_settings: settings },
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
    expect(screen.getByText('7 من 7 مركبة — تُبنى من variants في service_types وإعدادات التطبيق')).toBeInTheDocument();
    expect(screen.getAllByText('فان واسع للعائلات').length).toBeGreaterThan(0);
  });

  it('يفلتر حسب الخدمة', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<VehiclesPage />);
    await screen.findAllByText('فان');

    await user.selectOptions(screen.getByLabelText('متاحة لخدمة'), 'freight');

    await waitFor(() => expect(screen.queryAllByText('ملاكي')).toHaveLength(0));
    expect(screen.getAllByText('فان').length).toBeGreaterThan(0);
  });

  it('يحذف المركبة من كل الخدمات ويحدّث الإعدادات', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<VehiclesPage />);
    await screen.findAllByText('فان');

    const rows = within(screen.getByRole('table')).getAllByRole('row');
    const row = rows.find((candidate) => {
      const texts = candidate.textContent ?? '';
      return texts.includes('فان') && texts.includes('الشحن والنقل');
    }) as HTMLElement;
    expect(row).toBeTruthy();
    await user.click(within(row).getByRole('button', { name: 'حذف' }));
    await user.click(screen.getByRole('button', { name: 'تأكيد' }));

    await waitFor(() => {
      const updates = mock.calls.filter((call) => call.table === 'service_types' && call.action === 'update');
      expect(updates.length).toBe(2);
      expect((updates[0].payload as { variants: string[] }).variants).not.toContain('فان');
    });
    const settingsWrites = mock.calls.filter((call) => call.table === 'app_settings' && call.action === 'upsert');
    expect(settingsWrites.length).toBe(2);
  });

  it('يخفي مركبة توصيل الركاب من التطبيق مع الحفاظ على بياناتها', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<VehiclesPage />);
    await screen.findAllByText('موتوسيكل');

    // The ride vehicle is toggled off, not removed from service_types.
    const rows = within(screen.getByRole('table')).getAllByRole('row');
    const row = rows.find((candidate) => (candidate.textContent ?? '').includes('موتوسيكل')) as HTMLElement;
    expect(row).toBeTruthy();
    await user.click(within(row).getByRole('button', { name: 'حذف' }));
    await user.click(screen.getByRole('button', { name: 'تأكيد' }));

    await waitFor(() => {
      const optionsUpserts = mock.calls.filter((call) => {
        if (call.table !== 'app_settings' || call.action !== 'upsert') return false;
        const payload = call.payload as { key?: string } | null;
        return payload?.key === 'vehicle_options';
      });
      expect(optionsUpserts.length).toBe(1);
      const value = (optionsUpserts[0].payload as { value: Record<string, { visible: boolean }> }).value;
      expect(value['ride:scooter']?.visible).toBe(false);
    });
    // No service_types row is edited: the vehicle still exists in the service.
    const updates = mock.calls.filter((call) => call.table === 'service_types' && call.action === 'update');
    expect(updates).toHaveLength(0);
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
    await waitFor(() => expect(screen.getByRole('checkbox', { name: /داخل المدينة/ })).toBeChecked());
    expect(screen.getByRole('checkbox', { name: /الشحن والنقل/ })).toBeChecked();
  });

  it('يرفض الحفظ بلا خدمة واحدة', async () => {
    const user = userEvent.setup();
    search = `?name=${encodeURIComponent('فان')}`;
    useSupabaseMock(makeMock());
    renderPage(<VehicleEditPage />);
    await screen.findByLabelText(/^عدد المقاعد/);

    await user.click(screen.getByRole('checkbox', { name: /داخل المدينة/ }));
    await user.click(screen.getByRole('checkbox', { name: /الشحن والنقل/ }));
    await user.click(screen.getAllByRole('button', { name: 'حفظ' })[0]);

    expect(await screen.findByText('اختر خدمة واحدة على الأقل لتظهر فيها المركبة.')).toBeInTheDocument();
  });

  it('يمنع أقصى حمولة أقل من الأدنى', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock());
    renderPage(<VehicleEditPage />);
    await screen.findByLabelText(/^اسم المركبة/);

    await user.type(screen.getByLabelText(/^اسم المركبة/), 'فان صغير');
    const max = screen.getByLabelText(/^أقصى حمولة/);
    await user.clear(max);
    await user.type(max, '0');
    await user.click(screen.getAllByRole('button', { name: 'حفظ' })[0]);

    expect(await screen.findByText('أقصى حمولة يجب ألا تقل عن أدناها')).toBeInTheDocument();
  });
});
