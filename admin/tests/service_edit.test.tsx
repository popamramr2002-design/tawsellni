import { beforeEach, describe, expect, it, vi } from 'vitest';
import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import ServiceEditPage from '@/app/services/edit/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

const push = vi.fn();

vi.mock('next/navigation', () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn(), refresh: vi.fn() }),
  useSearchParams: () => new URLSearchParams(''),
  usePathname: () => '/services/edit',
}));

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

describe('نموذج الخدمة', () => {
  beforeEach(() => {
    push.mockReset();
  });

  it('يعرض أخطاء التحقق عند حفظ نموذج فارغ', async () => {
    const user = userEvent.setup();
    useSupabaseMock(createSupabaseMock({ tables: { services: { data: [], error: null } } }));
    renderPage(<ServiceEditPage />);
    await screen.findByLabelText('الاسم العربي *');

    await user.click(screen.getAllByRole('button', { name: 'حفظ' })[0]);

    expect(await screen.findByText('الاسم العربي مطلوب (حرفان على الأقل)')).toBeInTheDocument();
    expect(screen.getByText('حروف إنجليزية صغيرة وأرقام و _ فقط (٢–٣٠ حرفًا)')).toBeInTheDocument();
  });

  it('يحفظ خدمة جديدة ويحوّل الحقول للشكل المتوقع', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(
      createSupabaseMock({
        tables: {
          services: (record) =>
            record.action === 'select' && record.filters.length > 0
              ? { data: [], error: null }
              : { data: [], error: null },
        },
      }),
    );
    renderPage(<ServiceEditPage />);
    await screen.findByLabelText('الاسم العربي *');

    await user.type(screen.getByLabelText('الاسم العربي *'), 'صيانة');
    await user.type(screen.getByLabelText('الاسم الإنجليزي *'), 'Maintenance');
    await user.type(screen.getByLabelText(/الكود \(مفتاح ثابت\)/), 'repair');
    await user.click(screen.getAllByRole('button', { name: 'حفظ' })[0]);

    await waitFor(() => {
      const insert = mock.calls.find((call) => call.table === 'services' && call.action === 'insert');
      expect(insert).toBeTruthy();
      expect(insert?.payload).toMatchObject({
        code: 'repair',
        name_ar: 'صيانة',
        name_en: 'Maintenance',
        active: true,
        sort_order: 10,
      });
    });
    await waitFor(() => expect(push).toHaveBeenCalledWith('/services'));
  });

  it('يمنع الاسم العربي المكرر', async () => {
    const user = userEvent.setup();
    useSupabaseMock(
      createSupabaseMock({
        tables: {
          services: (record) =>
            record.action === 'select' && record.filters.length > 0
              ? { data: [{ id: 'other' }], error: null }
              : { data: [], error: null },
        },
      }),
    );
    renderPage(<ServiceEditPage />);
    await screen.findByLabelText('الاسم العربي *');

    await user.type(screen.getByLabelText('الاسم العربي *'), 'مشوار');
    await user.type(screen.getByLabelText('الاسم الإنجليزي *'), 'Ride');
    await user.type(screen.getByLabelText(/الكود \(مفتاح ثابت\)/), 'ride2');
    await user.click(screen.getAllByRole('button', { name: 'حفظ' })[0]);

    expect(await screen.findByText('هذا الاسم العربي مستخدم بخدمة أخرى.')).toBeInTheDocument();
  });

  it('يفتح منتقي الأيقونات ويختار أيقونة', async () => {
    const user = userEvent.setup();
    useSupabaseMock(createSupabaseMock({ tables: { services: { data: [], error: null } } }));
    renderPage(<ServiceEditPage />);
    await screen.findByRole('button', { name: 'اختيار' });

    await user.click(screen.getByRole('button', { name: 'اختيار' }));
    expect(screen.getByRole('dialog', { name: 'اختيار أيقونة' })).toBeInTheDocument();

    await user.click(screen.getByRole('button', { name: '🚚 شحن (Material)' }));
    expect(screen.queryByRole('dialog', { name: 'اختيار أيقونة' })).not.toBeInTheDocument();
    expect(screen.getByLabelText(/^الأيقونة/)).toHaveValue('local_shipping');
  });

  it('يعرض معاينة حيّة تتغيّر مع الاسم والوصف', async () => {
    const user = userEvent.setup();
    useSupabaseMock(createSupabaseMock({ tables: { services: { data: [], error: null } } }));
    renderPage(<ServiceEditPage />);
    await screen.findByLabelText('الاسم العربي *');

    await user.type(screen.getByLabelText('الاسم العربي *'), 'غسيل سيارات');
    await user.type(screen.getByLabelText(/^الوصف/), 'خدمة غسيل متنقلة');

    const preview = screen.getByText('معاينة في التطبيق').closest('section');
    expect(preview).not.toBeNull();
    expect(screen.getAllByText('غسيل سيارات').length).toBe(1);
    expect(screen.getAllByText('خدمة غسيل متنقلة').length).toBe(1);
  });

  it('يعرض حقل رفع الصورة داخل النموذج', async () => {
    useSupabaseMock(createSupabaseMock({ tables: { services: { data: [], error: null } } }));
    renderPage(<ServiceEditPage />);
    expect(await screen.findByText('صورة الخدمة (image_url)')).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'اختيار صورة' })).toBeInTheDocument();
  });
});
