import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import LocationsPage from '@/app/locations/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const governorates = [
  { id: 'g1', code: 'cairo', name_ar: 'القاهرة', name_en: 'Cairo', lat: 30.04, lng: 31.23, sort_order: 1, active: true },
  { id: 'g2', code: 'giza', name_ar: 'الجيزة', name_en: 'Giza', lat: 30.01, lng: 31.2, sort_order: 2, active: false },
];

const neighborhoods = [
  { id: 'n1', governorate_id: 'g1', name_ar: 'مدينة نصر', name_en: 'Nasr City', lat: 30.05, lng: 31.34, sort_order: 1, active: true },
  { id: 'n2', governorate_id: 'g1', name_ar: 'المعادي', name_en: 'Maadi', lat: 29.96, lng: 31.25, sort_order: 2, active: true },
];

const links = [{ id: 'l1', area_a: 'n1', area_b: 'n2', same_city: true, note: null }];

const makeMock = (withLinks = true) =>
  createSupabaseMock({
    tables: {
      governorates: { data: governorates, error: null },
      neighborhoods: { data: neighborhoods, error: null },
      linked_areas: { data: withLinks ? links : [], error: null },
    },
  });

describe('صفحة المناطق', () => {
  it('يعرض الشجرة مع عدد المناطق', async () => {
    useSupabaseMock(makeMock());
    renderPage(<LocationsPage />);

    expect(await screen.findByText('القاهرة')).toBeInTheDocument();
    expect(screen.getByText('الجيزة')).toBeInTheDocument();
    expect(screen.getByText('2 محافظة · 2 منطقة')).toBeInTheDocument();
    expect(screen.getAllByText('مدينة نصر').length).toBeGreaterThan(0);
  });

  it('ينبّه على المناطق غير المربوطة', async () => {
    useSupabaseMock(makeMock(false));
    renderPage(<LocationsPage />);
    expect(await screen.findByText(/تنبيه ترحيل: 2 منطقة غير مربوطة/)).toBeInTheDocument();
  });

  it('يعرض الروابط القائمة ويسمح بإلغائها', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<LocationsPage />);
    // The panel title renders before the rows do, so waiting for the title and
    // then clicking raced the link list. Wait for the control itself.
    const unlink = await screen.findByRole('button', { name: 'إلغاء الربط' });
    await user.click(unlink);
    await user.click(await screen.findByRole('button', { name: 'تأكيد' }));

    await waitFor(() => {
      const deletion = mock.calls.find((call) => call.table === 'linked_areas' && call.action === 'delete');
      expect(deletion).toBeTruthy();
    });
  });

  it('يضيف محافظة جديدة', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<LocationsPage />);
    await screen.findByText('القاهرة');

    await user.click(screen.getByRole('button', { name: '+ محافظة' }));
    const dialog = screen.getByRole('dialog', { name: 'إضافة محافظة' });
    await user.type(within(dialog).getByLabelText(/^الكود/), 'alex');
    await user.type(within(dialog).getByLabelText('الاسم العربي *'), 'الإسكندرية');
    await user.click(within(dialog).getByRole('button', { name: 'حفظ' }));

    await waitFor(() => {
      const insert = mock.calls.find((call) => call.table === 'governorates' && call.action === 'insert');
      expect(insert?.payload).toMatchObject({ code: 'alex', name_ar: 'الإسكندرية' });
    });
  });

  it('يبدّل ظهور المحافظة', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock());
    renderPage(<LocationsPage />);
    const title = await screen.findByText('القاهرة');
    const summary = title.closest('summary') as HTMLElement;

    await user.click(within(summary).getByRole('button', { name: 'إخفاء' }));

    await waitFor(() => {
      const update = mock.calls.find((call) => call.table === 'governorates' && call.action === 'update');
      expect(update?.payload).toMatchObject({ active: false });
    });
  });

  it('يربط منطقتين', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(makeMock(false));
    renderPage(<LocationsPage />);
    await screen.findByText('القاهرة');

    await user.click(screen.getByRole('button', { name: '+ ربط منطقتين' }));
    const dialog = screen.getByRole('dialog', { name: 'ربط منطقتين' });
    await user.selectOptions(within(dialog).getByLabelText('المنطقة الأولى'), 'n1');
    await user.selectOptions(within(dialog).getByLabelText('المنطقة الثانية'), 'n2');
    await user.click(within(dialog).getByRole('button', { name: 'ربط' }));

    await waitFor(() => {
      const insert = mock.calls.find((call) => call.table === 'linked_areas' && call.action === 'insert');
      expect(insert?.payload).toMatchObject({ area_a: 'n1', area_b: 'n2' });
    });
  });

  it('يمنع ربط منطقة بنفسها', async () => {
    const user = userEvent.setup();
    useSupabaseMock(makeMock(false));
    renderPage(<LocationsPage />);
    await screen.findByText('القاهرة');

    await user.click(screen.getByRole('button', { name: '+ ربط منطقتين' }));
    const dialog = screen.getByRole('dialog', { name: 'ربط منطقتين' });
    await user.selectOptions(within(dialog).getByLabelText('المنطقة الأولى'), 'n1');
    await user.selectOptions(within(dialog).getByLabelText('المنطقة الثانية'), 'n1');
    await user.click(within(dialog).getByRole('button', { name: 'ربط' }));

    expect(await screen.findByText('لا يمكن ربط منطقة بنفسها.')).toBeInTheDocument();
  });
});
