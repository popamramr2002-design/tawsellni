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
  unit: string;
  parent_id: string | null;
  price: number;
  photo_url: string | null;
  available: boolean;
  sort_order: number;
};

const emptyForm = {
  name: '',
  section: '',
  unit: '',
  price: '',
  description: '',
  photo_url: '',
};

/** The sections, from the admin's own list. The column is a foreign key to
 *  `dish_sections(name)`, so the panel offers the names rather than a text box
 *  that can produce one the database refuses. */
const SECTION_FALLBACK: string[] = [
  'أكل بيتي جاهز',
  'حلويات شرقية',
  'خضار مطبوخة',
  'سمك',
  'شوربات',
  'لحوم وطيور',
  'محشي وورق عنب',
  'مخبوزات وفطير',
  'مشروبات',
  'كاتشنج',
];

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
    sections: string[];
    units: string[];
  }>(async () => {
    const sb = getSupabase();
    if (!sb) throw new Error('لم يتم ضبط اتصال قاعدة البيانات.');
    const kitchens = await sb.from('kitchens').select('id, name, area').order('sort_order');
    if (kitchens.error) throw kitchens.error;
    const list = (kitchens.data ?? []) as Kitchen[];
    const kitchenId = selected || list[0]?.id || '';
    if (!kitchenId) return { kitchens: list, dishes: [], sections: SECTION_FALLBACK, units: [] };
    const dishes = await sb
      .from('kitchen_dishes')
      .select(
        'id, kitchen_id, name, description, section, unit, parent_id, price, photo_url, available, sort_order',
      )
      .eq('kitchen_id', kitchenId)
      .order('sort_order')
      .order('name');
    if (dishes.error) throw dishes.error;
    const sections = await sb.from('dish_sections').select('name').eq('active', true).order('sort_order');
    const units = await sb.from('dish_units').select('name').eq('active', true).order('sort_order');
    return {
      kitchens: list,
      dishes: (dishes.data ?? []) as Dish[],
      sections: ((sections.data ?? []) as { name: string }[]).map((r) => r.name),
      units: ((units.data ?? []) as { name: string }[]).map((r) => r.name),
    };
  }, [selected]);

  const kitchens = feed.data?.kitchens ?? [];
  const dishes = feed.data?.dishes ?? [];
  const sections = feed.data?.sections?.length ? feed.data.sections : SECTION_FALLBACK;
  const units = feed.data?.units ?? [];
  const kitchenId = selected || kitchens[0]?.id || '';
  const kitchen = kitchens.find((k) => k.id === kitchenId);

  const addDish = async () => {
    const sb = getSupabase();
    if (!sb || !kitchenId) return;
    if (!form.name.trim() || !form.price) {
      setMessage({ tone: 'error', text: 'اكتب اسم الأكلة والسعر.' });
      return;
    }
    // Both columns are `not null` and both are foreign keys to the admin's lists.
    // The panel used to send neither, so every insert answered 400 and the panel
    // kept saying «الأكلات (0)» over a failure it had swallowed.
    //
    // The unit is not defaulted any more. `units[0]` was «كيلو» and `['كيلو']` was
    // the fallback when the list failed to load, so every dish saved from here
    // read «كيلو» whether anyone chose it or not — the same defect as the column
    // default the database dropped. A panel value that is missing refuses; it
    // does not invent one.
    const section = (form.section || sections[0] || '').trim();
    const unit = form.unit.trim();
    if (!units.length) {
      setMessage({
        tone: 'error',
        text: 'قائمة الوحدات مجتش من السيرفر — ما ينفعش نحفظ أكلة بوحدة مش موجودة. جرّب تحديث الصفحة.',
      });
      return;
    }
    if (!section || !unit) {
      setMessage({
        tone: 'error',
        text: 'اختار القسم والوحدة الأول — من غيرهم الأكلة مش بتتحفظ.',
      });
      return;
    }
    const { error } = await sb.from('kitchen_dishes').insert({
      kitchen_id: kitchenId,
      name: form.name.trim(),
      section,
      unit,
      price: Number(form.price),
      description: form.description.trim() || null,
      photo_url: form.photo_url.trim() || null,
      available: true,
      sort_order: dishes.length + 1,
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
              <Field label="القسم">
                <select
                  value={form.section || sections[0] || ''}
                  onChange={(e) => setForm({ ...form, section: e.target.value })}
                >
                  {sections.map((name: string) => (
                    <option key={name} value={name}>
                      {name}
                    </option>
                  ))}
                </select>
              </Field>
              <Field label="الوحدة">
                {/* No preselected unit: the first row is a prompt, not a value.
                    «كيلو» used to be picked for the admin by being first in the
                    list, which is how every dish ended up sold by the kilo. */}
                <select
                  value={form.unit}
                  onChange={(e) => setForm({ ...form, unit: e.target.value })}
                >
                  <option value="">{units.length ? 'اختر الوحدة' : 'قائمة الوحدات مش متاحة'}</option>
                  {units.map((name: string) => (
                    <option key={name} value={name}>
                      {name}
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
              <div className="table-wrap">
              <table className="table">
                <thead>
                  <tr>
                    <th>الصورة</th>
                    <th>الأكلة</th>
                    <th>القسم</th>
                    <th>الوحدة</th>
                    <th>نفس الصنف</th>
                    <th>الوصف</th>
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
                        {/* The section is a name in `dish_sections`, so it is
                            chosen from the list rather than typed: a name the
                            list does not carry is a foreign-key error the row
                            editor used to swallow. */}
                        <select
                          defaultValue={dish.section || sections[0] || ''}
                          style={{ width: 140 }}
                          onChange={(e) => {
                            const section = e.target.value.trim();
                            if (section && section !== dish.section) void patch(dish, { section });
                          }}
                        >
                          {sections.map((name: string) => (
                            <option key={name} value={name}>
                              {name}
                            </option>
                          ))}
                        </select>
                      </td>
                      <td>
                        {/* The unit the price is for, from the admin's own
                            dish_units list. A price without a unit is not a
                            price. */}
                        <select
                          defaultValue={dish.unit}
                          style={{ width: 110 }}
                          onChange={(e) => {
                            const unit = e.target.value.trim();
                            if (unit && unit !== dish.unit) void patch(dish, { unit });
                          }}
                        >
                          {/* A row with no unit says so instead of showing the
                              first option and pretending it holds it. The dish's
                              own unit is in the list even when the admin retired
                              it, because the row is still sold by it. */}
                          {!dish.unit && <option value="">بدون وحدة</option>}
                          {(dish.unit && !units.includes(dish.unit)
                            ? [dish.unit, ...units]
                            : units
                          ).map((name: string) => (
                            <option key={name} value={name}>
                              {name}
                            </option>
                          ))}
                        </select>
                      </td>
                      <td>
                        {/* «نفس الصنف»: file this row under a head dish so the
                            customer sees one dish with a choice of units
                            instead of three dishes with the same name. Empty
                            means it stands alone, exactly as before. */}
                        <select
                          defaultValue={dish.parent_id ?? ''}
                          style={{ width: 150 }}
                          onChange={(e) => {
                            const parent_id = e.target.value || null;
                            if (parent_id !== dish.parent_id) void patch(dish, { parent_id });
                          }}
                        >
                          <option value="">صنف لوحده</option>
                          {dishes
                            .filter((head) => !head.parent_id && head.id !== dish.id)
                            .map((head) => (
                              <option key={head.id} value={head.id}>
                                {head.name}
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
              </div>
            )}
          </Panel>
        </>
      ) : null}
    </>
  );
}
