import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import SettingsPage from '@/app/settings/page';
import { createSupabaseMock, type QueryRecord } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

/// The `theme` row as migration 0012/0023 leave it: a jsonb value that may also
/// carry keys written by other pages.
const themeRow = (value: Record<string, unknown> | null) =>
  createSupabaseMock({
    tables: {
      app_settings: (record: QueryRecord) => {
        if (record.action !== 'select') return { data: null, error: null };
        const themeKey = record.filters.some(
          (filter) => filter.kind === 'eq' && filter.column === 'key' && filter.value === 'theme',
        );
        if (themeKey) return { data: value ? { value } : null, error: null };
        return { data: null, error: null };
      },
    },
  });

const themeUpsert = (calls: ReturnType<typeof useSupabaseMock>['calls']) =>
  calls.find(
    (call) =>
      call.table === 'app_settings' &&
      call.action === 'upsert' &&
      (call.payload as { key?: string } | null)?.key === 'theme',
  );

describe('اختيار سمة التطبيق في لوحة الإدارة', () => {
  it('يعرض السمات الخمس ويعلّم السمة المحفوظة', async () => {
    useSupabaseMock(themeRow({ theme_id: 'olive' }));
    renderPage(<SettingsPage />);

    await waitFor(() => expect(screen.getByRole('radio', { name: /زيتون هادئ/ })).toBeChecked());
    expect(screen.getByRole('radio', { name: /أخضر طازج/ })).not.toBeChecked();
    expect(screen.getByRole('radio', { name: /موكا دافئة/ })).not.toBeChecked();
    expect(screen.getByRole('radio', { name: /ليل أرجواني/ })).not.toBeChecked();
    expect(screen.getByRole('radio', { name: /حجر بارد/ })).not.toBeChecked();
  });

  it('يحفظ theme_id ويحافظ على بقية مفاتيح الصف', async () => {
    const mock = useSupabaseMock(themeRow({ theme_id: 'olive', primary: '#123456' }));
    renderPage(<SettingsPage />);

    const stone = await screen.findByRole('radio', { name: /حجر بارد/ });
    await userEvent.click(stone);
    await userEvent.click(screen.getByRole('button', { name: 'حفظ السمة' }));

    await waitFor(() => expect(themeUpsert(mock.calls)).toBeTruthy());
    expect(themeUpsert(mock.calls)?.payload).toMatchObject({
      key: 'theme',
      value: { theme_id: 'stone', primary: '#123456' },
    });
  });

  it('صف قديم بلا theme_id يظهر على السمة الافتراضية', async () => {
    useSupabaseMock(themeRow({ primary: '#123456' }));
    renderPage(<SettingsPage />);

    // The app's default is أخضر طازج, so a row written before theme_id existed
    // lands on green — not on mocha, which is now one option among five.
    await waitFor(() => expect(screen.getByRole('radio', { name: /أخضر طازج/ })).toBeChecked());
  });

  it('لا يبقى أي محرر للألوان الثمانية', async () => {
    useSupabaseMock(themeRow({ theme_id: 'mocha' }));
    renderPage(<SettingsPage />);

    await screen.findByRole('radio', { name: /موكا دافئة/ });
    const card = within(screen.getByTestId('theme-picker-card'));
    expect(card.queryByLabelText('اللون الأساسي')).toBeNull();
    expect(card.queryByRole('button', { name: 'حفظ الألوان' })).toBeNull();
    // The tier colours in «إعدادات متقدمة» are real and keep their inputs; the
    // theme card must not offer a second, unread colour editor.
    expect(card.queryAllByRole('radio')).toHaveLength(5);
    expect(card.queryAllByRole('textbox')).toHaveLength(0);
    expect(card.queryAllByRole('button').map((b) => b.textContent)).toEqual(['حفظ السمة']);
  });
});
