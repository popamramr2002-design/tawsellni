'use client';

import { useCallback, useEffect, useState } from 'react';
import { getSupabase } from '@/lib/supabase';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { Badge, Empty, Notice, PageHead, money } from '@/components/ui';

type Category = { id: string; name: string; slug: string; icon: string; sort_order: number; active: boolean };
type Product = {
  id: string;
  category_id: string;
  name: string;
  price: number;
  unit: string;
  discount: number;
  stock: number;
  active: boolean;
  image_url: string | null;
  description: string | null;
};

const emptyForm = {
  name: '',
  category_id: '',
  price: '',
  unit: 'كيلو',
  stock: '0',
  discount: '0',
  image_url: '',
  description: '',
};

export default function MarketPage() {
  const [categories, setCategories] = useState<Category[]>([]);
  const [products, setProducts] = useState<Product[]>([]);
  const [loading, setLoading] = useState(true);
  const [message, setMessage] = useState<{ tone: 'ok' | 'error'; text: string } | null>(null);
  const [form, setForm] = useState(emptyForm);
  const [categoryForm, setCategoryForm] = useState({ name: '', slug: '', icon: 'shopping_basket' });

  const load = useCallback(async () => {
    const sb = getSupabase();
    if (!sb) return;
    setLoading(true);
    const [cats, prods] = await Promise.all([
      sb.from('market_categories').select('id, name, slug, icon, sort_order, active').order('sort_order'),
      sb.from('market_products')
        .select('id, category_id, name, price, unit, discount, stock, active, image_url, description')
        .order('name'),
    ]);
    if (cats.error || prods.error) {
      setMessage({ tone: 'error', text: 'تعذّر تحميل بيانات الماركت.' });
    } else {
      setCategories((cats.data ?? []) as Category[]);
      setProducts((prods.data ?? []) as Product[]);
      if (!form.category_id && cats.data?.length) {
        setForm((prev) => ({ ...prev, category_id: String(cats.data[0].id) }));
      }
    }
    setLoading(false);
  }, [form.category_id]);

  useEffect(() => {
    void load();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const addProduct = async () => {
    const sb = getSupabase();
    if (!sb) return;
    if (!form.name.trim() || !form.category_id || !form.price) {
      setMessage({ tone: 'error', text: 'أكمل اسم المنتج والقسم والسعر.' });
      return;
    }
    const { data: written, error } = await sb
      .from('market_products')
      .insert({
        category_id: form.category_id,
        name: form.name.trim(),
        price: Number(form.price),
        unit: form.unit.trim() || 'كيلو',
        stock: Number(form.stock || 0),
        discount: Number(form.discount || 0),
        image_url: form.image_url.trim() || null,
        description: form.description.trim() || null,
        active: true,
      })
      .select('id');
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر إضافة المنتج: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر إضافة المنتج: ${NOT_WRITTEN}` });
      return;
    }
    setForm({ ...emptyForm, category_id: form.category_id });
    setMessage({ tone: 'ok', text: 'تمت إضافة المنتج' });
    await load();
  };

  const addCategory = async () => {
    const sb = getSupabase();
    if (!sb) return;
    if (!categoryForm.name.trim() || !categoryForm.slug.trim()) {
      setMessage({ tone: 'error', text: 'أكمل اسم القسم والمُعرّف (slug).' });
      return;
    }
    const { data: written, error } = await sb
      .from('market_categories')
      .insert({
        name: categoryForm.name.trim(),
        slug: categoryForm.slug.trim(),
        icon: categoryForm.icon,
        sort_order: categories.length + 1,
        active: true,
      })
      .select('id');
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر إضافة القسم: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر إضافة القسم: ${NOT_WRITTEN}` });
      return;
    }
    setCategoryForm({ name: '', slug: '', icon: 'shopping_basket' });
    setMessage({ tone: 'ok', text: 'تمت إضافة القسم' });
    await load();
  };

  const patch = async (product: Product, changes: Partial<Product>) => {
    const sb = getSupabase();
    if (!sb) return;
    const { data: written, error } = await sb
      .from('market_products')
      .update(changes)
      .eq('id', product.id)
      .select('id');
    if (error) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${error.message}` });
      return;
    }
    if (!wrote(written)) {
      setMessage({ tone: 'error', text: `تعذّر الحفظ: ${NOT_WRITTEN}` });
      return;
    }
    setProducts((prev) => prev.map((p) => (p.id === product.id ? { ...p, ...changes } : p)));
    setMessage({ tone: 'ok', text: 'تم تحديث المنتج' });
  };

  const categoryName = (id: string) => categories.find((c) => c.id === id)?.name ?? '—';

  return (
    <>
      <PageHead
        title="ماركت طازة"
        subtitle="الأقسام والمنتجات والأسعار والمخزون — كل تغيير هنا يظهر في التطبيق فورًا."
      />
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      <div className="grid" style={{ gridTemplateColumns: 'repeat(auto-fit, minmax(320px, 1fr))' }}>
        <div className="card">
          <h3>إضافة منتج</h3>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <div className="field">
              <label>اسم المنتج</label>
              <input value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
            </div>
            <div className="field">
              <label>القسم</label>
              <select
                value={form.category_id}
                onChange={(e) => setForm({ ...form, category_id: e.target.value })}
              >
                {categories.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.name}
                  </option>
                ))}
              </select>
            </div>
            <div className="field">
              <label>السعر</label>
              <input
                type="number"
                value={form.price}
                onChange={(e) => setForm({ ...form, price: e.target.value })}
              />
            </div>
            <div className="field">
              <label>الوحدة</label>
              <input value={form.unit} onChange={(e) => setForm({ ...form, unit: e.target.value })} />
            </div>
            <div className="field">
              <label>المخزون</label>
              <input
                type="number"
                value={form.stock}
                onChange={(e) => setForm({ ...form, stock: e.target.value })}
              />
            </div>
            <div className="field">
              <label>خصم %</label>
              <input
                type="number"
                value={form.discount}
                onChange={(e) => setForm({ ...form, discount: e.target.value })}
              />
            </div>
            <div className="field" style={{ gridColumn: '1 / -1' }}>
              <label>رابط صورة المنتج</label>
              <input
                dir="ltr"
                placeholder="https://…"
                value={form.image_url}
                onChange={(e) => setForm({ ...form, image_url: e.target.value })}
              />
            </div>
            <div className="field" style={{ gridColumn: '1 / -1' }}>
              <label>الوصف</label>
              <input
                value={form.description}
                placeholder="مثال: طماطم بلدي طازجة تُقطف يوميًا"
                onChange={(e) => setForm({ ...form, description: e.target.value })}
              />
            </div>
          </div>
          <button onClick={() => void addProduct()}>إضافة المنتج</button>
        </div>

        <div className="card">
          <h3>إضافة قسم</h3>
          <div className="field">
            <label>اسم القسم</label>
            <input
              value={categoryForm.name}
              onChange={(e) => setCategoryForm({ ...categoryForm, name: e.target.value })}
            />
          </div>
          <div className="field">
            <label>المُعرّف (إنجليزي)</label>
            <input
              dir="ltr"
              value={categoryForm.slug}
              onChange={(e) => setCategoryForm({ ...categoryForm, slug: e.target.value })}
            />
          </div>
          <button onClick={() => void addCategory()}>إضافة القسم</button>
          <div style={{ marginTop: 12, display: 'flex', gap: 6, flexWrap: 'wrap' }}>
            {categories.map((c) => (
              <Badge key={c.id}>{c.name}</Badge>
            ))}
          </div>
        </div>
      </div>

      <div className="card" style={{ marginTop: 14 }}>
        <h3>المنتجات ({products.length})</h3>
        {loading ? (
          <Empty>جارٍ التحميل…</Empty>
        ) : products.length === 0 ? (
          <Empty>لا توجد منتجات بعد.</Empty>
        ) : (
          <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>المنتج</th>
                <th>القسم</th>
                <th>الوصف</th>
                <th>السعر</th>
                <th>الوحدة</th>
                <th>خصم %</th>
                <th>المخزون</th>
                <th>السعر النهائي</th>
                <th>الحالة</th>
              </tr>
            </thead>
            <tbody>
              {products.map((p) => {
                const finalPrice = Number(p.price) * (1 - Number(p.discount) / 100);
                return (
                  <tr key={p.id}>
                    <td>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                        {p.image_url ? (
                          // eslint-disable-next-line @next/next/no-img-element
                          <img
                            src={p.image_url}
                            alt={p.name}
                            style={{ width: 34, height: 34, objectFit: 'cover', borderRadius: 8 }}
                          />
                        ) : (
                          <span
                            style={{
                              width: 34,
                              height: 34,
                              borderRadius: 8,
                              background: 'var(--border)',
                              display: 'inline-block',
                            }}
                          />
                        )}
                        {p.name}
                      </div>
                    </td>
                    <td>{categoryName(p.category_id)}</td>
                    <td>
                      <input
                        defaultValue={p.description ?? ''}
                        style={{ width: 170 }}
                        onBlur={(e) => {
                          const description = e.target.value.trim();
                          if (description !== (p.description ?? '')) void patch(p, { description });
                        }}
                      />
                    </td>
                    <td>
                      <input
                        type="number"
                        defaultValue={p.price}
                        style={{ width: 90 }}
                        onBlur={(e) => {
                          const price = Number(e.target.value);
                          if (price !== Number(p.price)) void patch(p, { price });
                        }}
                      />
                    </td>
                    <td>{p.unit}</td>
                    <td>
                      <input
                        type="number"
                        defaultValue={p.discount}
                        style={{ width: 70 }}
                        onBlur={(e) => {
                          const discount = Number(e.target.value);
                          if (discount !== Number(p.discount)) void patch(p, { discount });
                        }}
                      />
                    </td>
                    <td>
                      <input
                        type="number"
                        defaultValue={p.stock}
                        style={{ width: 80 }}
                        onBlur={(e) => {
                          const stock = Number(e.target.value);
                          if (stock !== Number(p.stock)) void patch(p, { stock });
                        }}
                      />
                    </td>
                    <td>{money(finalPrice)}</td>
                    <td>
                      <button
                        className={`small ${p.active ? 'ghost' : 'success'}`}
                        onClick={() => void patch(p, { active: !p.active })}
                      >
                        {p.active ? 'إيقاف (إخفاء)' : 'تفعيل (إظهار)'}
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          </div>
        )}
      </div>
    </>
  );
}
