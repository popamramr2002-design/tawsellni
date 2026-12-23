import { describe, expect, it, vi } from 'vitest';
import { screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';

import KitchenChangeRequestsPage from '@/app/kitchens/requests/page';
import { diffOf, waitedFor } from '@/lib/kitchen-change';
import { createSupabaseMock, type QueryRecord } from './mock-supabase';
import { flush, renderPage, useSupabaseMock } from './harness';

vi.mock('@/lib/supabase', () => ({
  getSupabase: () => globalThis.__supabaseMock?.client ?? null,
  isConfigured: () => true,
}));

const KITCHEN = 'kitchen-1';

const request = (overrides: Record<string, unknown> = {}) => ({
  id: 'req-1',
  kitchen_id: KITCHEN,
  submitted_by: 'cook-1',
  payload: { name: 'مطبخ الوعد ٢', min_order: 40 },
  status: 'pending',
  created_at: new Date(Date.now() - 3 * 60 * 1000).toISOString(),
  ...overrides,
});

const kitchenRow = (overrides: Record<string, unknown> = {}) => ({
  id: KITCHEN,
  name: 'مطبخ الوعد',
  description: 'أكل بيتي',
  area: 'فيصل',
  city: 'الجيزة',
  cover_url: null,
  cook_portrait_url: null,
  cook_name: 'نور',
  min_order: 25,
  prep_minutes: 30,
  photo_urls: [],
  ...overrides,
});

const makeMock = (options: {
  requests?: unknown[];
  kitchens?: unknown[];
  pickups?: unknown[];
  people?: unknown[];
  rpc?: Record<string, unknown>;
  requestsError?: { message: string } | null;
} = {}) =>
  createSupabaseMock({
    tables: {
      kitchen_change_requests: {
        data: options.requests ?? [request()],
        error: options.requestsError ?? null,
      },
      kitchens: { data: options.kitchens ?? [kitchenRow()], error: null },
      kitchen_pickup: { data: options.pickups ?? [{ kitchen_id: KITCHEN, street_address: '٧ شارع النيل', lat: 30.05, lng: 31.21 }], error: null },
      users: { data: options.people ?? [{ id: 'cook-1', name: 'نور', phone: '201000000021' }], error: null },
    },
    rpc: options.rpc ?? {},
  });

const rpcCalls = (mock: ReturnType<typeof makeMock>) =>
  (mock.client.rpc as unknown as { mock: { calls: unknown[][] } }).mock.calls;

describe('تعديلات المطابخ', () => {
  it('يقول إن مفيش طلبات مستنية بدل قائمة فاضية', async () => {
    useSupabaseMock(makeMock({ requests: [] }));
    renderPage(<KitchenChangeRequestsPage />);

    expect(await screen.findByText('مفيش تعديلات مستنية')).toBeInTheDocument();
  });

  it('يعرض المطبخ ومين بعت والوقت المستني، وبس الحقول اللي اتغيرت', async () => {
    useSupabaseMock(makeMock());
    renderPage(<KitchenChangeRequestsPage />);

    // findByText throws when the text is on the page twice, and it is: the card
    // title and the struck-through current value of the name.
    expect((await screen.findAllByText('مطبخ الوعد')).length).toBeGreaterThan(0);
    // The name is on the card and again as the struck-through current value.
    expect(screen.getAllByText('مطبخ الوعد').length).toBeGreaterThan(0);
    expect(screen.getByText('نور')).toBeInTheDocument();
    expect(screen.getByText('من ٣ دقايق')).toBeInTheDocument();

    // The two changed fields are shown, current beside proposed.
    expect(screen.getByText('اسم المطبخ')).toBeInTheDocument();
    expect(screen.getByText('أقل طلب')).toBeInTheDocument();
    expect(screen.getByText('مطبخ الوعد ٢')).toBeInTheDocument();
    expect(screen.getByText('40')).toBeInTheDocument();

    // Untouched fields are not on the page at all: a wall of identical values is
    // how the one real change gets missed.
    expect(screen.queryByText('وقت التجهيز')).not.toBeInTheDocument();
    expect(screen.queryByText('المنطقة')).not.toBeInTheDocument();
  });

  it('الاعتماد بينادي الدالة بالمعرّف ويشيل الطلب من القائمة', async () => {
    const mock = makeMock({ rpc: { approve_kitchen_change: { ok: true } } });
    useSupabaseMock(mock);
    renderPage(<KitchenChangeRequestsPage />);

    const approve = await screen.findByRole('button', { name: 'اعتماد وتطبيق' });
    await userEvent.click(approve);

    await waitFor(() => expect(screen.getByText('مفيش تعديلات مستنية')).toBeInTheDocument());
    const call = rpcCalls(mock).find((entry) => entry[0] === 'approve_kitchen_change');
    expect(call?.[1]).toMatchObject({ p_request_id: 'req-1' });
  });

  it('الرفض من غير سبب مرفوض، ومفيش نداء للخادم', async () => {
    const mock = makeMock({ rpc: { reject_kitchen_change: { ok: true } } });
    useSupabaseMock(mock);
    renderPage(<KitchenChangeRequestsPage />);

    await userEvent.click(await screen.findByRole('button', { name: 'رفض' }));
    const dialog = await screen.findByRole('dialog');
    await userEvent.click(within(dialog).getByRole('button', { name: 'ارفض وابعت الملاحظة' }));

    expect(await screen.findByText('لازم تكتب سبب الرفض — ده اللي المطبخ هيقرأه.')).toBeInTheDocument();
    expect(rpcCalls(mock).find((entry) => entry[0] === 'reject_kitchen_change')).toBeUndefined();
  });

  it('الرفض بسبب بيوصل للدالة مع الملاحظة', async () => {
    const mock = makeMock({ rpc: { reject_kitchen_change: { ok: true } } });
    useSupabaseMock(mock);
    renderPage(<KitchenChangeRequestsPage />);

    await userEvent.click(await screen.findByRole('button', { name: 'رفض' }));
    const dialog = await screen.findByRole('dialog');
    await userEvent.type(within(dialog).getByLabelText('سبب الرفض'), 'الأسعار محتاجة مراجعة');
    await userEvent.click(within(dialog).getByRole('button', { name: 'ارفض وابعت الملاحظة' }));

    await waitFor(() =>
      expect(rpcCalls(mock).find((entry) => entry[0] === 'reject_kitchen_change')).toBeTruthy(),
    );
    const call = rpcCalls(mock).find((entry) => entry[0] === 'reject_kitchen_change');
    expect(call?.[1]).toMatchObject({ p_request_id: 'req-1', p_note: 'الأسعار محتاجة مراجعة' });
  });

  it('رفض الخادم بيقول السبب بالعربي ومش بيسيب الطلب لو لسه مستني', async () => {
    const mock = makeMock({ rpc: { approve_kitchen_change: { error: 'missing_street_address' } } });
    useSupabaseMock(mock);
    renderPage(<KitchenChangeRequestsPage />);

    await userEvent.click(await screen.findByRole('button', { name: 'اعتماد وتطبيق' }));

    expect(
      await screen.findByText('أول تعديل لعنوان الاستلام لازم يكون فيه اسم الشارع.'),
    ).toBeInTheDocument();
    expect(screen.getAllByText('مطبخ الوعد').length).toBeGreaterThan(0);
  });

  it('الطلب اللي اتراجع خلاص بيختفي من القائمة', async () => {
    const mock = makeMock({ rpc: { approve_kitchen_change: { error: 'not_pending' } } });
    useSupabaseMock(mock);
    renderPage(<KitchenChangeRequestsPage />);

    await userEvent.click(await screen.findByRole('button', { name: 'اعتماد وتطبيق' }));

    await waitFor(() => expect(screen.getByText('مفيش تعديلات مستنية')).toBeInTheDocument());
    expect(await screen.findByText('الطلب ده اتراجع خلاص، مش مستني.')).toBeInTheDocument();
  });

  it('فشل القراءة بيقول السبب وفيه إعادة محاولة', async () => {
    useSupabaseMock(makeMock({ requestsError: { message: 'permission denied for table kitchen_change_requests' } }));
    renderPage(<KitchenChangeRequestsPage />);

    expect(await screen.findByText('تعذّر تحميل البيانات')).toBeInTheDocument();
    expect(screen.getByText(/permission denied/)).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'إعادة المحاولة' })).toBeInTheDocument();
  });
});

describe('حساب اللي اتغير', () => {
  it('بيتجاهل الحقل اللي زي ما هو', () => {
    const changes = diffOf(
      {
        id: 'r',
        kitchen_id: KITCHEN,
        submitted_by: 'cook-1',
        status: 'pending',
        created_at: new Date().toISOString(),
        payload: { name: 'مطبخ الوعد', min_order: 40 },
      },
      kitchenRow() as never,
      null,
    );
    expect(changes.map((change) => change.key)).toEqual(['min_order']);
  });

  it('بيقرا عنوان الاستلام من جدول الاستلام مش من المطبخ', () => {
    const changes = diffOf(
      {
        id: 'r',
        kitchen_id: KITCHEN,
        submitted_by: 'cook-1',
        status: 'pending',
        created_at: new Date().toISOString(),
        payload: { street_address: '٩ شارع التحرير' },
      },
      kitchenRow() as never,
      { kitchen_id: KITCHEN, street_address: '٧ شارع النيل', lat: null, lng: null } as never,
    );
    expect(changes).toHaveLength(1);
    expect(changes[0]).toMatchObject({ key: 'street_address', from: '٧ شارع النيل', to: '٩ شارع التحرير' });
  });
});

describe('صياغة وقت الانتظار', () => {
  const now = new Date('2026-12-23T20:00:00Z').getTime();
  const at = (minutes: number) => new Date(now - minutes * 60000).toISOString();

  it.each([
    [0, 'حالًا'],
    [1, 'من دقيقة'],
    [2, 'من دقيقتين'],
    [5, 'من 5 دقايق'],
    [60, 'من ساعة'],
    [120, 'من ساعتين'],
    [5 * 60, 'من 5 ساعات'],
    [24 * 60, 'من يوم'],
    [2 * 24 * 60, 'من يومين'],
    [5 * 24 * 60, 'من 5 أيام'],
  ])('%i دقيقة → %s', (minutes, expected) => {
    expect(waitedFor(at(minutes), now)).toBe(expected);
  });
});
