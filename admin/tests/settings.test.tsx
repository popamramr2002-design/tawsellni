import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { AdvancedSettings } from '@/components/settings-advanced';
import { createSupabaseMock, type QueryRecord } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const methods = [
  'vodafone',
  'orange',
  'etisalat',
  'we',
  'instapay',
  'fawry',
  'visa',
  'mastercard',
  'meeza',
  'apple',
  'google',
  'cash',
  'wallet',
  'valu',
  'points',
].map((code) => ({ code, active: true }));

const theme = {
  key: 'theme',
  value: {},
  font_family: 'Cairo',
  font_scale: 1.1,
  tier_color_intra: '#FF6B35',
  tier_color_inter: '#1B3A5C',
  tier_color_travel: '#2D9CDB',
  admin_accent_color: '#FF6B35',
};

const makeMock = () =>
  createSupabaseMock({
    tables: {
      app_settings: (record: QueryRecord) => {
        const keyFilter = record.filters.find((filter) => filter.column === 'key');
        if (keyFilter?.kind === 'in') {
          return {
            data: [
              { key: 'realtime_enabled', value: true },
              { key: 'captain_pin_enabled', value: true },
            ],
            error: null,
          };
        }
        if (keyFilter?.value === 'theme') return { data: theme, error: null };
        return { data: null, error: null };
      },
      payment_methods: { data: methods, error: null },
    },
  });

describe('إعدادات متقدمة', () => {
  it('يحمّل الخط والألوان من صف theme', async () => {
    useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);

    const font = await screen.findByLabelText('نوع الخط');
    await waitFor(() => expect(font).toHaveValue('Cairo'));
    await waitFor(() => expect(screen.getByLabelText('مقياس الخط')).toHaveValue('1.1'));
    expect(screen.getByText('عمهم — كل مشوار له عنوان')).toBeInTheDocument();
  });

  it('يعرض كل الرايات الأربعة والعشرين', async () => {
    useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);
    await screen.findByLabelText('نوع الخط');

    const switches = screen.getAllByRole('switch');
    // 24 feature flags + 15 payment methods + 3 notification channels.
    expect(switches.length).toBe(42);
    expect(screen.getByRole('switch', { name: 'شاشة حجز الرحلة' })).toBeInTheDocument();
    await waitFor(() =>
      expect(screen.getByRole('switch', { name: 'رمز الرحلة (PIN)' })).toHaveAttribute('aria-checked', 'true'),
    );
  });

  it('يحفظ الرايات في app_settings كصفوف منطقية', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);
    await screen.findByLabelText('نوع الخط');

    await user.click(screen.getByRole('switch', { name: 'شاشة حجز الرحلة' }));
    await user.click(screen.getByRole('button', { name: /حفظ الكل/ }));

    await waitFor(() => {
      const upsert = mock.calls.find(
        (call) =>
          call.table === 'app_settings' &&
          call.action === 'upsert' &&
          Array.isArray(call.payload) &&
          (call.payload as { key: string }[]).some((row) => row.key === 'ride_booking_enabled'),
      );
      expect(upsert).toBeTruthy();
      const rows = upsert?.payload as { key: string; value: boolean }[];
      // شاشة حجز الرحلة is on by default now (defaultOn: true in
      // lib/constants.ts), so the click turns it off and the saved row must
      // carry the new value, not the default.
      expect(rows.find((row) => row.key === 'ride_booking_enabled')?.value).toBe(false);
      expect(rows.find((row) => row.key === 'realtime_enabled')?.value).toBe(true);
      expect(rows).toHaveLength(24);
    });
  });

  it('يكتب الخط وألوان الفئات على صف theme', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);
    await screen.findByLabelText('نوع الخط');

    await user.selectOptions(screen.getByLabelText('نوع الخط'), 'Almarai');
    await user.click(screen.getByRole('button', { name: /حفظ الكل/ }));

    await waitFor(() => {
      const update = mock.calls.find(
        (call) =>
          call.table === 'app_settings' &&
          call.action === 'update' &&
          (call.payload as Record<string, unknown>)?.font_family === 'Almarai',
      );
      expect(update?.payload).toMatchObject({
        font_family: 'Almarai',
        tier_color_intra: '#FF6B35',
        admin_accent_color: '#FF6B35',
      });
    });
  });

  it('يحدّث payment_methods وأعمدة المرآة', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);
    await screen.findByLabelText('نوع الخط');
    await waitFor(() => expect(screen.getByText('15/15 طريقة دفع مفعّلة')).toBeInTheDocument());

    await user.click(screen.getByRole('switch', { name: 'فوري' }));
    await user.click(screen.getByRole('button', { name: /حفظ الكل/ }));

    await waitFor(() => {
      const update = mock.calls.find(
        (call) => call.table === 'payment_methods' && call.action === 'update' && (call.payload as { active: boolean })?.active === false,
      );
      expect(update?.filters).toContainEqual({ kind: 'eq', column: 'code', value: 'fawry' });
    });
  });

  it('يحفظ قنوات الإشعارات في مفتاح مستقل', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<AdvancedSettings />);
    await screen.findByLabelText('نوع الخط');

    await user.click(screen.getByRole('switch', { name: 'بريد إلكتروني' }));
    await user.click(screen.getByRole('button', { name: /حفظ الكل/ }));

    await waitFor(() => {
      const upsert = mock.calls.find(
        (call) =>
          call.table === 'app_settings' &&
          call.action === 'upsert' &&
          !Array.isArray(call.payload) &&
          (call.payload as { key: string })?.key === 'notifications',
      );
      expect((upsert?.payload as { value: { email: boolean } }).value.email).toBe(true);
    });
  });
});
