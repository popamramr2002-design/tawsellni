import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import PricingPage from '@/app/pricing/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const types = [
  {
    id: 't1',
    code: 'inside_city',
    name: 'داخل المدينة',
    scope: 'inside_city',
    base_fare: 12,
    per_km: 6.5,
    per_min: 0.5,
    min_fare: 25,
    hourly_rate: 90,
    active: true,
  },
  {
    id: 't2',
    code: 'intercity',
    name: 'خارج المدينة',
    scope: 'intercity',
    base_fare: 30,
    per_km: 9,
    per_min: 0.75,
    min_fare: 90,
    hourly_rate: 140,
    active: true,
  },
];

const levels = [
  { id: 'l1', name: 'مبتدئ', min_trips: 0, max_complaints: 1000, commission_discount: 0, sort: 1 },
  { id: 'l2', name: 'برونزي', min_trips: 15, max_complaints: 3, commission_discount: 3, sort: 2 },
];

describe('صفحة التسعير', () => {
  it('يعرض أسعار كل خدمة من قاعدة البيانات', async () => {
    useSupabaseMock(
      createSupabaseMock({
        tables: { service_types: { data: types, error: null }, levels: { data: levels, error: null } },
        rpc: { company_commission_rate: 10 },
      }),
    );
    renderPage(<PricingPage />);

    expect(await screen.findByLabelText('داخل المدينة — base_fare')).toHaveValue('12');
    expect(screen.getByLabelText('داخل المدينة — per_km')).toHaveValue('6.5');
    expect(screen.getByLabelText('خارج المدينة — min_fare')).toHaveValue('90');
    expect(screen.getAllByText('10٪').length).toBeGreaterThan(0);
  });

  it('يحدّث معاينة المسافة فورًا', async () => {
    const user = userEvent.setup();
    useSupabaseMock(
      createSupabaseMock({
        tables: { service_types: { data: types, error: null }, levels: { data: levels, error: null } },
        rpc: { company_commission_rate: 10 },
      }),
    );
    renderPage(<PricingPage />);
    await screen.findByText('تسعيرة 10 كم:');

    const distance = screen.getByLabelText('مسافة المعاينة (كم)');
    await user.clear(distance);
    await user.type(distance, '20');

    expect(await screen.findByText('تسعيرة 20 كم:')).toBeInTheDocument();
  });

  it('يحفظ أسعار الخدمات في جدول service_types', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(
      createSupabaseMock({
        tables: { service_types: { data: types, error: null }, levels: { data: levels, error: null } },
        rpc: { company_commission_rate: 10 },
      }),
    );
    renderPage(<PricingPage />);

    const base = await screen.findByLabelText('داخل المدينة — base_fare');
    await user.clear(base);
    await user.type(base, '15');
    await user.click(screen.getByRole('button', { name: 'حفظ الأسعار' }));

    await waitFor(() => {
      const updates = mock.calls.filter((call) => call.table === 'service_types' && call.action === 'update');
      expect(updates).toHaveLength(2);
      expect(updates[0].payload).toMatchObject({ base_fare: 15, per_km: 6.5 });
    });
    expect(await screen.findByText('تم حفظ أسعار 2 خدمة')).toBeInTheDocument();
  });

  it('يمنع حفظ قيمة سالبة', async () => {
    const user = userEvent.setup();
    useSupabaseMock(
      createSupabaseMock({
        tables: { service_types: { data: types, error: null }, levels: { data: levels, error: null } },
        rpc: { company_commission_rate: 10 },
      }),
    );
    renderPage(<PricingPage />);

    const base = await screen.findByLabelText('داخل المدينة — base_fare');
    await user.clear(base);
    await user.type(base, '-5');
    await user.click(screen.getByRole('button', { name: 'حفظ الأسعار' }));

    expect(await screen.findByText(/قيمة غير صحيحة في «داخل المدينة»/)).toBeInTheDocument();
  });

  it('يحفظ قواعد التسعير في app_settings', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(
      createSupabaseMock({
        tables: { service_types: { data: types, error: null }, levels: { data: levels, error: null } },
        rpc: { company_commission_rate: 10 },
      }),
    );
    renderPage(<PricingPage />);
    await screen.findByText('تسعيرة 10 كم:');

    await user.click(screen.getByRole('switch', { name: 'تشغيل الذروة' }));
    await user.click(screen.getByRole('button', { name: 'حفظ قواعد التسعير (ب + ج + د)' }));

    await waitFor(() => {
      const upsert = mock.calls.find((call) => call.table === 'app_settings' && call.action === 'upsert');
      expect(upsert).toBeTruthy();
      expect(upsert?.payload).toMatchObject({ key: 'pricing_rules' });
      const value = (upsert?.payload as { value: { surge_enabled: boolean } }).value;
      expect(value.surge_enabled).toBe(true);
    });
  });

  it('يحمي مضاعف الذروة خارج النطاق', async () => {
    const user = userEvent.setup();
    useSupabaseMock(
      createSupabaseMock({
        tables: { service_types: { data: types, error: null }, levels: { data: levels, error: null } },
        rpc: { company_commission_rate: 10 },
      }),
    );
    renderPage(<PricingPage />);
    await screen.findByText('تسعيرة 10 كم:');

    const surge = screen.getByLabelText('مضاعف الذروة (١–٣)');
    await user.clear(surge);
    await user.type(surge, '9');
    await user.click(screen.getByRole('button', { name: 'حفظ قواعد التسعير (ب + ج + د)' }));

    expect(await screen.findByText('مضاعف الذروة بين ١.٠ و٣.٠.')).toBeInTheDocument();
  });

  it('يعرض العمولة النهائية لكل مستوى بعد الخصم', async () => {
    useSupabaseMock(
      createSupabaseMock({
        tables: { service_types: { data: types, error: null }, levels: { data: levels, error: null } },
        rpc: { company_commission_rate: 10 },
      }),
    );
    renderPage(<PricingPage />);

    expect(await screen.findByLabelText('اسم المستوى مبتدئ')).toHaveValue('مبتدئ');
    expect(screen.getAllByText('7٪').length).toBeGreaterThan(0);
  });
});
