import { beforeEach, describe, expect, it, vi } from 'vitest';
import { screen, waitFor } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import KitchenMenuPage from '@/app/kitchens/menu/page';
import { createSupabaseMock, type Recorded } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('next/navigation', () => ({
  usePathname: () => '/kitchens/menu',
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn(), refresh: vi.fn() }),
  useSearchParams: () => new URLSearchParams(''),
}));
vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const kitchen = { id: 'k1', name: 'مطبخ الوعد', area: 'فيصل' };

const sections = [{ name: 'وجبات إفطار', active: true }];
const units = [
  { name: 'كيلو', active: true },
  { name: 'صينية', active: true },
];

/**
 * The page is the other half of the dish guard the app carries.
 *
 * `kitchen_dishes.section` and `.unit` are both `not null` and both foreign keys
 * to the admin's own lists, so a dish saved without either is a 400 the cook
 * never sees. The app refuses in place (0021); this proves the panel does the
 * same, because until now that guard was read and never run.
 */
const mockWith = (overrides: { sections?: unknown[]; units?: unknown[] } = {}) =>
  createSupabaseMock({
    tables: {
      kitchens: { data: [kitchen], error: null },
      kitchen_dishes: { data: [], error: null },
      dish_sections: { data: overrides.sections ?? sections, error: null },
      dish_units: { data: overrides.units ?? units, error: null },
    },
  });

const inserts = (mock: ReturnType<typeof createSupabaseMock>): Recorded[] =>
  mock.calls.filter((call: Recorded) => call.table === 'kitchen_dishes' && call.action === 'insert');

describe('إضافة أكلة من اللوحة', () => {
  beforeEach(() => {
    useSupabaseMock(mockWith());
  });

  it('بلا وحدة ما بتحفظش، وبتقول ليه', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(mockWith());
    renderPage(<KitchenMenuPage />);

    await screen.findAllByText(/مطبخ الوعد/);
    await user.type(screen.getByLabelText('اسم الأكلة'), 'كشري');
    await user.type(screen.getByLabelText('السعر (ج.م)'), '50');
    // The unit is deliberately not preselected: the first row is a prompt.
    await user.click(screen.getByRole('button', { name: 'إضافة الأكلة' }));

    expect(await screen.findByText(/اختار القسم والوحدة الأول/)).toBeInTheDocument();
    expect(inserts(mock)).toHaveLength(0);
  });

  it('لما قائمة الوحدات ما تجيش، ما بتحفظش بوحدة مخترعة', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(mockWith({ units: [] }));
    renderPage(<KitchenMenuPage />);

    await screen.findAllByText(/مطبخ الوعد/);
    await user.type(screen.getByLabelText('اسم الأكلة'), 'كشري');
    await user.type(screen.getByLabelText('السعر (ج.م)'), '50');
    await user.click(screen.getByRole('button', { name: 'إضافة الأكلة' }));

    expect(await screen.findByText(/قائمة الوحدات مجتش من السيرفر/)).toBeInTheDocument();
    expect(inserts(mock)).toHaveLength(0);
  });

  it('بالقسم والوحدة بتحفظ الصف بالاتنين', async () => {
    const user = userEvent.setup();
    const mock = useSupabaseMock(mockWith());
    renderPage(<KitchenMenuPage />);

    await screen.findAllByText(/مطبخ الوعد/);
    await user.type(screen.getByLabelText('اسم الأكلة'), 'كشري');
    await user.type(screen.getByLabelText('السعر (ج.م)'), '50');
    await user.selectOptions(screen.getByLabelText('الوحدة'), 'صينية');
    await user.click(screen.getByRole('button', { name: 'إضافة الأكلة' }));

    await waitFor(() => expect(inserts(mock)).toHaveLength(1));
    const payload = inserts(mock)[0].payload as Record<string, unknown>;
    expect(payload.section).toBe('وجبات إفطار');
    expect(payload.unit).toBe('صينية');
  });
});
