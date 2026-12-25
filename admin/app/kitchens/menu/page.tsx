'use client';

import Link from 'next/link';
import { useSearchParams } from 'next/navigation';
import { useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { money } from '@/lib/format';
import { useAsync } from '@/lib/use-async';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  PageHeader,
  Panel,
  SkeletonTable,
  Toggle,
  btnCls,
  ghostCls,
  quietCls,
} from '@/components/kit';

type Kitchen = { id: string; name: string; area: string };
type Dish = {
  id: string;
  kitchen_id: string;
  name: string;
  description: string | null;
  section: string;
  price: number;
  photo_url: string | null;
  available: boolean;
  sort_order: number;
  /** How it is sold: a row from `dish_units`, the list the admin owns. */
  unit: string;
};

const emptyForm = { name: '', section: '', price: '', description: '', photo_url: '', unit: '' };

/**
 * One kitchen's menu: the dishes, their prices, their section and whether the
 * cook has them today.
 *
 * Everything here is what the customer's kitchen page shows, and nothing is
 * stored in the app: a price changed here is the price the next order is
 * charged, because `place_kitchen_order` re-prices every line from this table.
 */
export default function KitchenMenuPage() {
  const params = useSearchParams();
  const selected = params.get('kitchen') ?? '';
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const [form, setForm] = useState(emptyForm);

  const feed = useAsync<{
    kitchens: Kitchen[];
    dishes: Dish[];
    units: string[];
    sections: string[];
  }>(async () => {
    const sb = getSupabase();
    if (!sb) throw new Error('لم يتم ضبط اتصال قاعدة البيانات.');
    const kitchens = await sb.from('kitchens').select('id, name, area').order('sort_order');
    if (kitchens.error) throw kitchens.error;
    const list = (kitchens.data ?? []) as Kitchen[];
    // The units list the cook picks from, read once here so this form and the
    // cook's form offer the same words (20270138).
    const unitRows = await sb.from('dish_units').select('name').eq('active', true).order('sort_order');
    if (unitRows.error) throw unitRows.error;
    const units = ((unitRows.data ?? []) as { name: string }[]).map((u) => u.name);
    // The categories, same table the cook's form and the customer's chips read.
    const sectionRows = await sb
      .from('dish_sections')
      .select('name')
      .eq('active', true)
      .order('sort_order');
    if (sectionRows.error) throw sectionRows.error;
    const sections = ((sectionRows.data ?? []) as { name: string }[]).map((r) => r.name);
    const kitchenId = selected || list[0]?.id || '';
    if (!kitchenId) return { kitchens: list, dishes: [], units, sections };
    const dishes = await sb
      .from('kitchen_dishes')
      .select('id, kitchen_id, name, description, section, price, photo_url, available, sort_order, unit')
      .eq('kitchen_id', kitchenId)
      .order('sort_order')
      .order('name');
    if (dishes.error) throw dishes.error;
    return { kitchens: list, dishes: (dishes.data ?? []) as Dish[], units, sections };
  }, [selected]);

  const kitchens = feed.data?.kitchens ?? [];
  const dishes = feed.data?.dishes ?? [];
  const units = feed.data?.units ?? [];
  const sections = feed.data?.sections ?? [];
  const kitchenId = selected || kitchens[0]?.id || '';
  const kitchen = kitchens.find((k) => k.id === kitchenId);

  const addDish = async () => {
    const sb = getSupabase();
    if (!sb || !kitchenId) return;
    if (!form.name.trim() || !form.price) {
      setMessage({ tone: 'error', text: 'اكتب اسم الأكلة والسعر.' });
      return;
    }
    // No default on the column any more (20270211), so a dish without a unit
    // would be refused by the row: it is asked for here instead of after the
    // insert fails.
    if (!form.unit) {
      setMessage({ tone: 'error', text: 'اختار الوحدة اللي بتتباع بيها الأكلة.' });
      return;
    }
    if (!form.section) {
      setMessage({ tone: 'error', text: 'اختار تصنيف الأكلة.' });
      return;
    }
    const { error } = await sb.from('kitchen_dishes').insert({
      kitchen_id: kitchenId,
      name: form.name.trim(),
      section: form.section.trim(),
      price: Number(form.price),
      description: form.description.trim() || null,
      photo_url: form.photo_url.trim() || null,
      available: true,
      sort_order: dishes.length + 1,
      unit: form.unit,
    });
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الإضافة: ${error.message}` });
      return;
    }
    setForm(emptyForm);
    setMessage({ tone: 'ok', text: 'تمت إضافة الأكلة.' });
    feed.reload();
  };

  const patch = async (dish: Dish, changes: Partial<Dish>) => {
    const sb = getSupabase();
    if (!sb) return;
    const { error } = await sb.from('kitchen_dishes').update(changes).eq('id', dish.id);
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${error.message}` });
      return;
    }
    setMessage({ tone: 'ok', text: 'تم الحفظ.' });
    feed.reload();
  };

  return (
    <>
      <PageHeader
        title="أكل المطابخ"
        subtitle="أكلات كل مطبخ وأسعارها. أي تغيير هنا بيظهر للعميل على طول، وبيتحسب بيه الطلب."
        actions={
          <Link href="/kitchens" className={ghostCls}>
            ← المطابخ
          </Link>
        }
      />

      {message ? (
        <div className={`alert ${message.tone === 'ok' ? 'ok' : 'error'}`}>{message.text}</div>
      ) : null}

      {feed.loading ? <SkeletonTable rows={4} cols={4} /> : null}
      {feed.error ? <ErrorState message="مش قادرين نحمّل قائمة المطبخ دلوقتي." onRetry={feed.reload} /> : null}

      {!feed.loading && !feed.error && kitchens.length === 0 ? (
        <EmptyState
          title="مفيش مطابخ لسه"
          message="اقبل طلب من صفحة المطابخ الأول، وبعدها ضيف أكلاته هنا."
          icon="🍲"
        />
      ) : null}

      {!feed.loading && !feed.error && kitchens.length > 0 ? (
        <>
          <Panel title="اختار المطبخ">
            <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
              {kitchens.map((k) => (
                <Link
                  key={k.id}
                  href={`/kitchens/menu?kitchen=${k.id}`}
                  className={k.id === kitchenId ? btnCls : quietCls}
                >
                  {k.name} · {k.area}
                </Link>
              ))}
            </div>
          </Panel>

          <Panel title="إضافة أكلة" description={kitchen ? `المطبخ: ${kitchen.name}` : ''}>
            <div className="grid" style={{ gridTemplateColumns: 'repeat(auto-fit, minmax(200px, 1fr))' }}>
              <Field label="اسم الأكلة">
                <input value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
              </Field>
              <Field label="التصنيف" hint="من القايمة اللي بيديرها الأدمن">
                <select
                  value={form.section}
                  onChange={(e) => setForm({ ...form, section: e.target.value })}
                >
                  <option value="">اختر</option>
                  {sections.map((c) => (
                    <option key={c} value={c}>
                      {c}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="الوحدة" hint="من القايمة اللي بيديرها الأدمن">
                <select value={form.unit} onChange={(e) => setForm({ ...form, unit: e.target.value })}>
                  <option value="">اختر</option>
                  {units.map((u) => (
                    <option key={u} value={u}>
                      {u}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="السعر (ج.م)">
                <input
                  type="number"
                  value={form.price}
                  onChange={(e) => setForm({ ...form, price: e.target.value })}
                />
              </Field>
              <Field label="رابط صورة (اختياري)">
                <input
                  dir="ltr"
                  placeholder="https://…"
                  value={form.photo_url}
                  onChange={(e) => setForm({ ...form, photo_url: e.target.value })}
                />
              </Field>
              <Field label="وصف (اختياري)" className="col-span-2">
                <input
                  value={form.description}
                  placeholder="مثال: طبق يكفي شخصين"
                  onChange={(e) => setForm({ ...form, description: e.target.value })}
                />
              </Field>
            </div>
            <button type="button" className={btnCls} onClick={() => void addDish()}>
              إضافة الأكلة
            </button>
          </Panel>

          <Panel title={`الأكلات (${dishes.length})`}>
            {dishes.length === 0 ? (
              <EmptyState
                title="المطبخ ده مفيش فيه أكل لسه"
                message="ضيف أكلة من الفورم اللي فوق، وهي اللي العميل هيشوفها."
                icon="🥘"
              />
            ) : (
              <table className="table">
                <thead>
                  <tr>
                    <th>الصورة</th>
                    <th>الأكلة</th>
                    <th>القسم</th>
                    <th>الوصف</th>
                    <th>الوحدة</th>
                    <th>السعر</th>
                    <th>متاحة</th>
                    <th>الترتيب</th>
                    <th>الحالة</th>
                  </tr>
                </thead>
                <tbody>
                  {dishes.map((dish) => (
                    <tr key={dish.id}>
                      <td>
                        {dish.photo_url ? (
                          // eslint-disable-next-line @next/next/no-img-element
                          <img
                            src={dish.photo_url}
                            alt={dish.name}
                            style={{ width: 38, height: 38, objectFit: 'cover', borderRadius: 8 }}
                          />
                        ) : (
                          <span style={{ color: 'var(--muted)' }}>—</span>
                        )}
                      </td>
                      <td>
                        <input
                          defaultValue={dish.name}
                          style={{ width: 180 }}
                          onBlur={(e) => {
                            const name = e.target.value.trim();
                            if (name && name !== dish.name) void patch(dish, { name });
                          }}
                        />
                      </td>
                      <td>
                        {/* A category the panel can show but not change is how
                            «اكل بيتى» and «أكل بيتي» became two chips. */}
                        <select
                          defaultValue={dish.section}
                          onChange={(e) => void patch(dish, { section: e.target.value })}
                        >
                          {sections.includes(dish.section) ? null : (
                            <option value={dish.section}>{dish.section}</option>
                          )}
                          {sections.map((c) => (
                            <option key={c} value={c}>
                              {c}
                            </option>
                          ))}
                        </select>
                      </td>
                      <td>
                        <input
                          defaultValue={dish.description ?? ''}
                          style={{ width: 200 }}
                          onBlur={(e) => {
                            const description = e.target.value.trim();
                            if (description !== (dish.description ?? '')) {
                              void patch(dish, { description });
                            }
                          }}
                        />
                      </td>
                      <td>
                        {/* A value the panel can show but not fix is the defect
                            itself: six dishes read «كيلو» because the column's
                            default wrote it and nobody could change it
                            (20270211). This is that fix. */}
                        <select
                          defaultValue={dish.unit}
                          onChange={(e) => void patch(dish, { unit: e.target.value })}
                        >
                          {dish.unit ? null : <option value="">اختر</option>}
                          {units.map((u) => (
                            <option key={u} value={u}>
                              {u}
                            </option>
                          ))}
                        </select>
                      </td>
                      <td>
                        <input
                          type="number"
                          defaultValue={dish.price}
                          style={{ width: 90 }}
                          onBlur={(e) => {
                            const price = Number(e.target.value);
                            if (price !== Number(dish.price)) void patch(dish, { price });
                          }}
                        />
                      </td>
                      <td>
                        <Toggle
                          checked={dish.available}
                          label="متاحة"
                          onChange={(next) => void patch(dish, { available: next })}
                        />
                      </td>
                      <td>
                        <input
                          type="number"
                          defaultValue={dish.sort_order}
                          style={{ width: 70 }}
                          onBlur={(e) => {
                            const sort_order = Number(e.target.value);
                            if (sort_order !== Number(dish.sort_order)) void patch(dish, { sort_order });
                          }}
                        />
                      </td>
                      <td>
                        {dish.available ? (
                          <Badge tone="ok">{money(dish.price)}</Badge>
                        ) : (
                          <Badge tone="neutral">مش متاحة</Badge>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </Panel>
        </>
      ) : null}
    </>
  );
}
