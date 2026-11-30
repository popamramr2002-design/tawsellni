import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { AdvancedSettings } from '@/components/settings-advanced';
import { PAYMENT_METHODS } from '@/lib/constants';
import { createSupabaseMock, type QueryRecord } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const makeMock = () =>
  createSupabaseMock({
    tables: {
      app_settings: (record: QueryRecord) => {
        const keyFilter = record.filters.find((filter) => filter.column === 'key');
        if (keyFilter?.kind === 'in') return { data: [], error: null };
        return { data: null, error: null };
      },
      payment_methods: {
        data: PAYMENT_METHODS.map((method) => ({ code: method.code, active: true })),
        error: null,
      },
    },
  });

const paymentsUpsert = (calls: ReturnType<typeof useSupabaseMock>['calls']) =>
  calls.find(
    (call) =>
      call.table === 'app_settings' &&
      call.action === 'upsert' &&
      !Array.isArray(call.payload) &&
      (call.payload as { key?: string })?.key === 'payments',
  );

describe('إدارة طرق الدفع', () => {
  it('يعرض خمسة عشر مفتاحًا، واحدًا لكل طريقة', async () => {
    useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);
    await screen.findByLabelText('نوع الخط');

    for (const method of PAYMENT_METHODS) {
      expect(screen.getByTestId(`payment-toggle-${method.code}`)).toBeInTheDocument();
    }
    await waitFor(() => expect(screen.getByText('15/15 مفعّلة')).toBeInTheDocument());
  });

  it('تعطيل الكل يطفئ الخمسة عشر ويحفظ مصفوفة فارغة', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);
    await screen.findByLabelText('نوع الخط');

    await user.click(screen.getByTestId('payment-disable-all'));
    await waitFor(() => expect(screen.getByText('0/15 مفعّلة')).toBeInTheDocument());

    await user.click(screen.getByRole('button', { name: /حفظ الكل/ }));

    await waitFor(() => {
      const upsert = paymentsUpsert(mock.calls);
      expect(upsert).toBeTruthy();
      expect((upsert?.payload as { value: { enabled: string[] } }).value.enabled).toEqual([]);
    });
  });

  it('تفعيل الكل بعد التعطيل يعيد الخمسة عشر', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);
    await screen.findByLabelText('نوع الخط');

    await user.click(screen.getByTestId('payment-disable-all'));
    await user.click(screen.getByTestId('payment-enable-all'));
    await waitFor(() => expect(screen.getByText('15/15 مفعّلة')).toBeInTheDocument());

    await user.click(screen.getByRole('button', { name: /حفظ الكل/ }));

    await waitFor(() => {
      const upsert = paymentsUpsert(mock.calls);
      expect((upsert?.payload as { value: { enabled: string[] } }).value.enabled).toEqual(
        PAYMENT_METHODS.map((method) => method.code),
      );
    });
  });

  it('إطفاء طريقة واحدة يزيلها من payments.value.enabled', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);
    await screen.findByLabelText('نوع الخط');

    await user.click(screen.getByRole('switch', { name: 'فوري' }));
    await waitFor(() => expect(screen.getByText('14/15 مفعّلة')).toBeInTheDocument());
    await user.click(screen.getByRole('button', { name: /حفظ الكل/ }));

    await waitFor(() => {
      const upsert = paymentsUpsert(mock.calls);
      const enabled = (upsert?.payload as { value: { enabled: string[] } }).value.enabled;
      expect(enabled).toHaveLength(14);
      expect(enabled).not.toContain('fawry');
      expect(enabled).toContain('cash');
      expect(enabled).toContain('wallet');
    });
  });
});
