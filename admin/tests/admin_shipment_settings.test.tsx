import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import SettingsPage from '@/app/settings/page';
import { PAYMENT_METHODS } from '@/lib/constants';
import { createSupabaseMock, type QueryRecord } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

/// The three shipment scalars, stored the way migration 0054 writes them: JSON
/// numbers on their own `app_settings` rows.
const SHIPMENT_ROWS = [
  { key: 'shipment_payment_grace_minutes', value: 30 },
  { key: 'shipment_auto_assign_deadline_minutes', value: 5 },
  { key: 'shipment_platform_fee_percent', value: 15 },
];

const makeMock = (rows: { key: string; value: unknown }[] = SHIPMENT_ROWS) =>
  createSupabaseMock({
    tables: {
      app_settings: (record: QueryRecord) => {
        if (record.action !== 'select') return { data: null, error: null };
        // The page also asks for `theme`, `booking_rules` and `payments` with
        // `eq key = …`: those are not part of this test and stay empty.
        if (record.filters.some((filter) => filter.kind === 'eq' && filter.column === 'key')) {
          return { data: null, error: null };
        }
        return { data: rows, error: null };
      },
      payment_methods: {
        data: PAYMENT_METHODS.map((method) => ({ code: method.code, active: true })),
        error: null,
      },
    },
  });

const shipmentUpsert = (calls: ReturnType<typeof useSupabaseMock>['calls']) =>
  calls.find(
    (call) =>
      call.table === 'app_settings' &&
      call.action === 'upsert' &&
      Array.isArray(call.payload) &&
      (call.payload as { key?: string }[]).some((row) => row.key === 'shipment_platform_fee_percent'),
  );

describe('إعدادات الشحن في لوحة الإدارة', () => {
  it('يقرأ القيم الثلاث من app_settings بدل الاعتماد على قيم مثبّتة', async () => {
    useSupabaseMock(
      makeMock([
        { key: 'shipment_payment_grace_minutes', value: 60 },
        { key: 'shipment_auto_assign_deadline_minutes', value: 12 },
        { key: 'shipment_platform_fee_percent', value: 18 },
      ]),
    );
    renderPage(<SettingsPage />);

    await waitFor(() =>
      expect(screen.getByLabelText('مهلة دفع الكابتن (دقيقة)')).toHaveValue(60),
    );
    expect(screen.getByLabelText('مهلة الإسناد التلقائي (دقيقة)')).toHaveValue(12);
    expect(screen.getByLabelText('نسبة المنصة (٪)')).toHaveValue(18);
  });

  it('يعرض القيم الافتراضية 30/5/15 عندما لا يوجد أي صف', async () => {
    useSupabaseMock(makeMock([]));
    renderPage(<SettingsPage />);

    await waitFor(() =>
      expect(screen.getByLabelText('مهلة دفع الكابتن (دقيقة)')).toHaveValue(30),
    );
    expect(screen.getByLabelText('مهلة الإسناد التلقائي (دقيقة)')).toHaveValue(5);
    expect(screen.getByLabelText('نسبة المنصة (٪)')).toHaveValue(15);
  });

  it('يقبل القيم النصية القديمة («60») بقدر ما يقبل الأرقام', async () => {
    useSupabaseMock(
      makeMock([{ key: 'shipment_payment_grace_minutes', value: '60' }]),
    );
    renderPage(<SettingsPage />);

    await waitFor(() =>
      expect(screen.getByLabelText('مهلة دفع الكابتن (دقيقة)')).toHaveValue(60),
    );
  });

  it('الحفظ يكتب الصفوف الثلاثة كأرقام', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<SettingsPage />);
    await waitFor(() =>
      expect(screen.getByLabelText('مهلة دفع الكابتن (دقيقة)')).toHaveValue(30),
    );

    const fee = screen.getByLabelText('نسبة المنصة (٪)');
    await user.clear(fee);
    await user.type(fee, '20');
    await user.click(screen.getByTestId('shipment-settings-save'));

    await waitFor(() => {
      const call = shipmentUpsert(mock.calls);
      expect(call).toBeTruthy();
      const rows = call?.payload as { key: string; value: unknown }[];
      expect(rows).toHaveLength(3);
      expect(rows).toContainEqual(
        expect.objectContaining({ key: 'shipment_platform_fee_percent', value: 20 }),
      );
      expect(rows).toContainEqual(
        expect.objectContaining({ key: 'shipment_payment_grace_minutes', value: 30 }),
      );
      expect(rows).toContainEqual(
        expect.objectContaining({ key: 'shipment_auto_assign_deadline_minutes', value: 5 }),
      );
    });
  });

  it('يرفض مهلة دفع صفرية ولا يكتب شيئًا', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<SettingsPage />);
    await waitFor(() =>
      expect(screen.getByLabelText('مهلة دفع الكابتن (دقيقة)')).toHaveValue(30),
    );

    const grace = screen.getByLabelText('مهلة دفع الكابتن (دقيقة)');
    await user.clear(grace);
    await user.type(grace, '0');
    await user.click(screen.getByTestId('shipment-settings-save'));

    expect(
      await screen.findByText('مهلة الدفع يجب أن تكون بين 1 و1440 دقيقة.'),
    ).toBeInTheDocument();
    expect(shipmentUpsert(mock.calls)).toBeUndefined();
  });

  it('يرفض نسبة منصة أكبر من 50٪', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<SettingsPage />);
    await waitFor(() =>
      expect(screen.getByLabelText('نسبة المنصة (٪)')).toHaveValue(15),
    );

    const fee = screen.getByLabelText('نسبة المنصة (٪)');
    await user.clear(fee);
    await user.type(fee, '80');
    await user.click(screen.getByTestId('shipment-settings-save'));

    expect(await screen.findByText('نسبة المنصة يجب أن تكون بين 0 و50٪.')).toBeInTheDocument();
    expect(shipmentUpsert(mock.calls)).toBeUndefined();
  });
});
