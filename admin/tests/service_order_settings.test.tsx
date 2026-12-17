import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { ServiceOrderSettings } from '@/components/settings-service-order';
import { createSupabaseMock, type QueryRecord } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const services = [
  { id: 's1', name_ar: 'مشوار', active: true, sort_order: 1 },
  { id: 's2', name_ar: 'شحن وطرود', active: true, sort_order: 2 },
  { id: 's3', name_ar: 'بقالة', active: false, sort_order: 3 },
];

describe('ترتيب الخدمات في الشاشة الرئيسية', () => {
  it('يحرّك الخدمة للأسفل ثم يحفظ أرقام الترتيب الجديدة', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(
      createSupabaseMock({ tables: { services: { data: services, error: null } } }),
    );
    renderPage(<ServiceOrderSettings />);

    await screen.findByText('مشوار');
    await user.click(screen.getByTestId('service-order-down-s1'));
    await user.click(screen.getByTestId('service-order-save'));

    await waitFor(() =>
      expect(screen.getByText(/تم حفظ ترتيب الخدمات/)).toBeInTheDocument(),
    );

    const updates = mock.calls.filter(
      (call: QueryRecord) => call.table === 'services' && call.action === 'update',
    );
    expect(updates).toHaveLength(3);
    const byId = Object.fromEntries(
      updates.map((call) => [
        call.filters.find((filter) => filter.column === 'id')?.value,
        (call.payload as { sort_order: number }).sort_order,
      ]),
    );
    expect(byId).toEqual({ s2: 1, s1: 2, s3: 3 });
  });
});
