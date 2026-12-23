import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import KitchensPage from '@/app/kitchens/page';
import { createSupabaseMock } from './mock-supabase';
import { renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const application = {
  id: 'a1',
  full_name: 'أم سلمى',
  phone: '01012345678',
  area: 'فيصل',
  city: 'الجيزة',
  cooks: 'محشي وملوخية — 12 شارع الملك فيصل',
  photo_urls: ['https://cdn.example/kitchen-photos/applications/abc.jpg'],
  status: 'pending',
  admin_note: null,
  created_at: '2026-12-22T20:00:00Z',
  // The approval refuses without her street and her pin — that guard is the
  // whole point of the review page, so the fixture has to carry both.
  street_address: '12 شارع الملك فيصل',
  lat: 30.0067,
  lng: 31.1845,
};

const kitchen = {
  id: 'k1',
  name: 'مطبخ أم سلمى',
  cook_name: 'أم سلمى',
  area: 'فيصل',
  status: 'active',
  is_open: true,
  min_order: 60,
  delivery_fee: 15,
  service_fee: 3,
  commission_pct: 10,
  prep_minutes: 45,
  sort_order: 1,
  photo_urls: [],
};

function mock(applications: unknown[], kitchens: unknown[] = [kitchen]) {
  return createSupabaseMock({
    tables: {
      kitchen_applications: () => ({ data: applications, error: null }),
      kitchens: () => ({ data: kitchens, error: null }),
    },
  });
}

describe('kitchens — approving a cook', () => {
  it('shows the words that will be public, and her photos, before approving', async () => {
    useSupabaseMock(mock([application]));
    renderPage(<KitchensPage />);

    const row = await screen.findByText('أم سلمى');
    expect(row).toBeTruthy();

    await userEvent.click(screen.getByRole('button', { name: 'قبول' }));

    const dialog = await screen.findByRole('dialog');
    // Her own words, in a field the operator can correct before they go public.
    const description = within(dialog).getByDisplayValue(application.cooks);
    expect(description).toBeTruthy();
    // The photo, at a size a house number would actually be visible in.
    const photo = within(dialog).getByAltText('') as HTMLImageElement;
    expect(photo.getAttribute('src')).toBe(application.photo_urls[0]);
    expect(photo.style.width).toBe('132px');
    // The instruction that makes the review real.
    expect(within(dialog).getByText(/لافتة شارع/)).toBeTruthy();
    expect(within(dialog).getByText(/العنوان اللي كتبته فوق بيتحفظ لك انت والسواق بس/)).toBeTruthy();
  });

  it('sends the corrected description to the approval function', async () => {
    const sb = mock([application]);
    useSupabaseMock(sb);
    renderPage(<KitchensPage />);

    await screen.findByText('أم سلمى');
    await userEvent.click(screen.getByRole('button', { name: 'قبول' }));
    const dialog = await screen.findByRole('dialog');

    const description = within(dialog).getByDisplayValue(application.cooks);
    await userEvent.clear(description);
    await userEvent.type(description, 'محشي وملوخية');

    await userEvent.click(within(dialog).getByRole('button', { name: 'قبول وفتح المطبخ' }));

    await waitFor(() => {
      expect(sb.client.rpc).toHaveBeenCalledWith(
        'approve_kitchen_application',
        expect.objectContaining({ p_description: 'محشي وملوخية' }),
      );
    });
  });
});
