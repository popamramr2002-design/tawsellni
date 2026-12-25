'use client';

import { useMemo, useState } from 'react';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  Modal,
  PageHeader,
  Panel,
  Skeleton,
  Toggle,
  btnCls,
  cx,
  ghostCls,
  inputCls,
} from '@/components/kit';
import { ConfirmButton } from '@/components/confirm';
import { useToast } from '@/components/toast';
import { requireClient } from '@/lib/settings';
import { NOT_WRITTEN, wrote } from '@/lib/write';
import { useAsync } from '@/lib/use-async';

type Governorate = {
  id: string;
  code: string;
  name_ar: string;
  name_en: string;
  lat: number | null;
  lng: number | null;
  sort_order: number;
  active: boolean;
};

type Neighborhood = {
  id: string;
  governorate_id: string;
  name_ar: string;
  name_en: string;
  lat: number | null;
  lng: number | null;
  sort_order: number;
  active: boolean;
};

type Link = { id: string; area_a: string; area_b: string; same_city: boolean; note: string | null };

const loadLocations = async () => {
  const sb = requireClient();
  const [govs, hoods, links] = await Promise.all([
    sb
      .from('governorates')
      .select('id, code, name_ar, name_en, lat, lng, sort_order, active')
      .order('sort_order', { ascending: true }),
    sb.from('neighborhoods').select('id, governorate_id, name_ar, name_en, lat, lng, sort_order, active').order('sort_order', { ascending: true }),
    sb.from('linked_areas').select('id, area_a, area_b, same_city, note, created_at').order('created_at', { ascending: false }),
  ]);
  if (govs.error) throw new Error(`تعذّر تحميل المحافظات: ${govs.error.message}`);
  if (hoods.error) throw new Error(`تعذّر تحميل المناطق: ${hoods.error.message}`);
  if (links.error) throw new Error(`تعذّر تحميل المناطق المترابطة: ${links.error.message}`);
  return {
    governorates: (govs.data ?? []) as Governorate[],
    neighborhoods: (hoods.data ?? []) as Neighborhood[],
    links: (links.data ?? []) as Link[],
  };
};

type GovDraft = {
  id?: string;
  code: string;
  name_ar: string;
  name_en: string;
  lat: string;
  lng: string;
  sort_order: string;
};

const emptyGov: GovDraft = {
  code: '',
  name_ar: '',
  name_en: '',
  lat: '',
  lng: '',
  sort_order: '0',
};

type HoodDraft = {
  id?: string;
  governorate_id: string;
  name_ar: string;
  name_en: string;
  lat: string;
  lng: string;
  sort_order: string;
};

const emptyHood = (governorateId: string): HoodDraft => ({
  governorate_id: governorateId,
  name_ar: '',
  name_en: '',
  lat: '',
  lng: '',
  sort_order: '0',
});

const coord = (value: string): number | null => {
  if (value.trim() === '') return null;
  const n = Number(value);
  return Number.isFinite(n) ? n : null;
};

export default function LocationsPage() {
  const toast = useToast();
  const { data, loading, error, reload } = useAsync(loadLocations, []);
  const [search, setSearch] = useState('');
  const [govDraft, setGovDraft] = useState<GovDraft | null>(null);
  const [hoodDraft, setHoodDraft] = useState<HoodDraft | null>(null);
  const [linkDraft, setLinkDraft] = useState<{ area_a: string; area_b: string; same_city: boolean; note: string } | null>(
    null,
  );
  const [busy, setBusy] = useState(false);

  const governorates = useMemo(() => data?.governorates ?? [], [data]);
  const neighborhoods = useMemo(() => data?.neighborhoods ?? [], [data]);
  const links = useMemo(() => data?.links ?? [], [data]);

  const hoodById = useMemo(
    () => new Map(neighborhoods.map((hood) => [hood.id, hood])),
    [neighborhoods],
  );

  const linkedIds = useMemo(() => {
    const set = new Set<string>();
    for (const link of links) {
      set.add(link.area_a);
      set.add(link.area_b);
    }
    return set;
  }, [links]);

  const unlinkedCount = neighborhoods.filter((hood) => !linkedIds.has(hood.id)).length;

  const q = search.trim();
  const visible = useMemo(() => {
    return governorates
      .map((gov) => {
        const hoods = neighborhoods.filter((hood) => hood.governorate_id === gov.id);
        const matchedHoods = q
          ? hoods.filter((hood) => hood.name_ar.includes(q) || hood.name_en.toLowerCase().includes(q.toLowerCase()))
          : hoods;
        const govMatches = !q || gov.name_ar.includes(q) || gov.name_en.toLowerCase().includes(q.toLowerCase());
        return { gov, hoods: govMatches ? hoods : matchedHoods, hidden: q && !govMatches && matchedHoods.length === 0 };
      })
      .filter((entry) => !entry.hidden);
  }, [governorates, neighborhoods, q]);

  const saveGovernorate = async () => {
    if (!govDraft) return;
    if (!govDraft.name_ar.trim() || !govDraft.code.trim()) {
      toast.error('الكود والاسم العربي مطلوبان.');
      return;
    }
    const sb = requireClient();
    setBusy(true);
    try {
      const payload = {
        code: govDraft.code.trim(),
        name_ar: govDraft.name_ar.trim(),
        name_en: govDraft.name_en.trim() || govDraft.name_ar.trim(),
        lat: coord(govDraft.lat),
        lng: coord(govDraft.lng),
        sort_order: Number(govDraft.sort_order) || 0,
      };
      const result = govDraft.id
        ? await sb.from('governorates').update(payload).eq('id', govDraft.id).select('id')
        : await sb.from('governorates').insert(payload).select('id');
      if (result.error) throw new Error(result.error.message);
      if (!wrote(result.data)) throw new Error(NOT_WRITTEN);
      toast.success(govDraft.id ? 'تم حفظ المحافظة' : 'تمت إضافة المحافظة');
      setGovDraft(null);
      reload();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setBusy(false);
    }
  };

  const saveNeighborhood = async () => {
    if (!hoodDraft) return;
    if (!hoodDraft.name_ar.trim()) {
      toast.error('اسم المنطقة مطلوب.');
      return;
    }
    const sb = requireClient();
    setBusy(true);
    try {
      const payload = {
        governorate_id: hoodDraft.governorate_id,
        name_ar: hoodDraft.name_ar.trim(),
        name_en: hoodDraft.name_en.trim() || hoodDraft.name_ar.trim(),
        lat: coord(hoodDraft.lat),
        lng: coord(hoodDraft.lng),
        sort_order: Number(hoodDraft.sort_order) || 0,
      };
      const result = hoodDraft.id
        ? await sb.from('neighborhoods').update(payload).eq('id', hoodDraft.id).select('id')
        : await sb.from('neighborhoods').insert(payload).select('id');
      if (result.error) throw new Error(result.error.message);
      if (!wrote(result.data)) throw new Error(NOT_WRITTEN);
      toast.success(hoodDraft.id ? 'تم حفظ المنطقة' : 'تمت إضافة المنطقة');
      setHoodDraft(null);
      reload();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الحفظ');
    } finally {
      setBusy(false);
    }
  };

  const toggleGov = async (gov: Governorate) => {
    const sb = requireClient();
    const { data: written, error: updateError } = await sb
      .from('governorates')
      .update({ active: !gov.active })
      .eq('id', gov.id)
      .select('id');
    if (updateError) {
      toast.error(`تعذّر تغيير حالة المحافظة: ${updateError.message}`);
      return;
    }
    if (!wrote(written)) {
      toast.error(`تعذّر تغيير حالة المحافظة: ${NOT_WRITTEN}`);
      return;
    }
    toast.success(`«${gov.name_ar}» ${gov.active ? 'أُخفيت من التطبيق' : 'أصبحت ظاهرة'}`);
    reload();
  };

  const toggleHood = async (hood: Neighborhood) => {
    const sb = requireClient();
    const { data: written, error: updateError } = await sb
      .from('neighborhoods')
      .update({ active: !hood.active })
      .eq('id', hood.id)
      .select('id');
    if (updateError) {
      toast.error(`تعذّر تغيير حالة المنطقة: ${updateError.message}`);
      return;
    }
    if (!wrote(written)) {
      toast.error(`تعذّر تغيير حالة المنطقة: ${NOT_WRITTEN}`);
      return;
    }
    toast.success(`«${hood.name_ar}» ${hood.active ? 'أُخفيت من التطبيق' : 'أصبحت ظاهرة'}`);
    reload();
  };

  const deleteGov = async (gov: Governorate) => {
    const sb = requireClient();
    const { data: written, error: deleteError } = await sb
      .from('governorates')
      .delete()
      .eq('id', gov.id)
      .select('id');
    if (deleteError) {
      toast.error(
        deleteError.message.includes('foreign key')
          ? 'لا يمكن حذف محافظة بها مناطق — احذف مناطقها أو أخفها أولًا.'
          : `تعذّر الحذف: ${deleteError.message}`,
      );
      return;
    }
    if (!wrote(written)) {
      toast.error(`تعذّر الحذف: ${NOT_WRITTEN}`);
      return;
    }
    toast.success('تم حذف المحافظة');
    reload();
  };

  const deleteHood = async (hood: Neighborhood) => {
    const sb = requireClient();
    const { data: written, error: deleteError } = await sb
      .from('neighborhoods')
      .delete()
      .eq('id', hood.id)
      .select('id');
    if (deleteError) {
      toast.error(`تعذّر الحذف: ${deleteError.message}`);
      return;
    }
    if (!wrote(written)) {
      toast.error(`تعذّر الحذف: ${NOT_WRITTEN}`);
      return;
    }
    toast.success('تم حذف المنطقة');
    reload();
  };

  const addLink = async () => {
    if (!linkDraft) return;
    if (!linkDraft.area_a || !linkDraft.area_b) {
      toast.error('اختر منطقتين.');
      return;
    }
    if (linkDraft.area_a === linkDraft.area_b) {
      toast.error('لا يمكن ربط منطقة بنفسها.');
      return;
    }
    const sb = requireClient();
    setBusy(true);
    try {
      const { data: written, error: insertError } = await sb
        .from('linked_areas')
        .insert({
          area_a: linkDraft.area_a,
          area_b: linkDraft.area_b,
          same_city: linkDraft.same_city,
          note: linkDraft.note.trim() || null,
        })
        .select('id');
      if (insertError) throw new Error(insertError.message);
      if (!wrote(written)) throw new Error(NOT_WRITTEN);
      toast.success('تم ربط المنطقتين — تُحسب رحلاتهما كفئة داخلية.');
      setLinkDraft(null);
      reload();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'تعذّر الربط');
    } finally {
      setBusy(false);
    }
  };

  const unlink = async (link: Link) => {
    const sb = requireClient();
    const { data: written, error: deleteError } = await sb
      .from('linked_areas')
      .delete()
      .eq('id', link.id)
      .select('id');
    if (deleteError) {
      toast.error(`تعذّر إلغاء الربط: ${deleteError.message}`);
      return;
    }
    if (!wrote(written)) {
      toast.error(`تعذّر إلغاء الربط: ${NOT_WRITTEN}`);
      return;
    }
    toast.success('تم إلغاء الربط');
    reload();
  };

  const hoodOptions = neighborhoods.slice().sort((a, b) => a.name_ar.localeCompare(b.name_ar, 'ar'));

  return (
    <>
      <PageHeader
        title="المحافظات والمناطق"
        subtitle="شجرة المحافظة ← المنطقة التي يختار منها الراكب عنوانه. ربط منطقتين يجعل التنقل بينهما فئة «داخلية» بدل «خارجية»."
        actions={
          <>
            <button
              type="button"
              className={btnCls}
              onClick={() =>
                setGovDraft({ ...emptyGov, sort_order: String((governorates.at(-1)?.sort_order ?? 0) + 1) })
              }
            >
              + محافظة
            </button>
            <button
              type="button"
              className={ghostCls}
              onClick={() => setHoodDraft(emptyHood(governorates[0]?.id ?? ''))}
              disabled={governorates.length === 0}
            >
              + منطقة
            </button>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث
            </button>
          </>
        }
      />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      {!loading && neighborhoods.length > 0 ? (
        <div
          className={cx(
            'mb-4 rounded-md border px-4 py-3 text-sm',
            unlinkedCount > 0 ? 'border-warn/40 bg-warn/10 text-[#ffcf7a]' : 'border-ok/40 bg-ok/10 text-[var(--accent)]',
          )}
        >
          {unlinkedCount > 0
            ? `تنبيه ترحيل: ${unlinkedCount} منطقة غير مربوطة بأي منطقة مجاورة — رحلاتها ستحسب «خارجية».`
            : 'كل المناطق مربوطة بمنطقة مجاورة واحدة على الأقل.'}
        </div>
      ) : null}

      <div className="grid gap-4 lg:grid-cols-[1fr_360px]">
        <Panel
          title="الشجرة"
          description={`${governorates.length} محافظة · ${neighborhoods.length} منطقة`}
          actions={
            <input
              className={cx(inputCls, 'w-48')}
              placeholder="بحث بالاسم"
              value={search}
              onChange={(event) => setSearch(event.target.value)}
            />
          }
        >
          {loading ? (
            <div className="flex flex-col gap-2">
              <Skeleton className="h-16" />
              <Skeleton className="h-16" />
              <Skeleton className="h-16" />
            </div>
          ) : visible.length === 0 ? (
            <EmptyState
              icon="📍"
              title={governorates.length === 0 ? 'لا توجد محافظات بعد' : 'لا نتائج'}
              message="أضف محافظة أولًا ثم أضف مناطقها."
              action={
                <button type="button" className={btnCls} onClick={() => setGovDraft(emptyGov)}>
                  + إضافة محافظة
                </button>
              }
            />
          ) : (
            <div className="flex flex-col gap-2">
              {visible.map(({ gov, hoods }) => (
                <details key={gov.id} className="rounded-md border border-line bg-surface2/50" open={Boolean(q)}>
                  <summary className="flex cursor-pointer flex-wrap items-center gap-2 px-3 py-2.5">
                    <span className="font-semibold text-ink">{gov.name_ar}</span>
                    <span className="font-mono text-2xs text-muted">{gov.code}</span>
                    <Badge tone={gov.active ? 'ok' : 'warn'}>{gov.active ? 'ظاهرة' : 'مخفية'}</Badge>
                    <span className="text-2xs text-muted">{hoods.length} منطقة</span>
                    <span className="flex-1" />
                    <button
                      type="button"
                      className={ghostCls}
                      onClick={(event) => {
                        event.preventDefault();
                        setGovDraft({
                          id: gov.id,
                          code: gov.code,
                          name_ar: gov.name_ar,
                          name_en: gov.name_en,
                          lat: gov.lat != null ? String(gov.lat) : '',
                          lng: gov.lng != null ? String(gov.lng) : '',
                          sort_order: String(gov.sort_order),
                        });
                      }}
                    >
                      تعديل
                    </button>
                    <button
                      type="button"
                      className={ghostCls}
                      onClick={(event) => {
                        event.preventDefault();
                        void toggleGov(gov);
                      }}
                    >
                      {gov.active ? 'إخفاء' : 'إظهار'}
                    </button>
                    <button
                      type="button"
                      className={ghostCls}
                      onClick={(event) => {
                        event.preventDefault();
                        setHoodDraft(emptyHood(gov.id));
                      }}
                    >
                      + منطقة
                    </button>
                  </summary>
                  <div className="border-t border-line/60 px-3 py-2">
                    {hoods.length === 0 ? (
                      <p className="m-0 py-1 text-xs text-muted">لا مناطق في هذه المحافظة بعد.</p>
                    ) : (
                      <ul className="m-0 flex list-none flex-col divide-y divide-line/40 p-0">
                        {hoods.map((hood) => (
                          <li key={hood.id} className="flex flex-wrap items-center gap-2 py-1.5 text-sm">
                            <span className="text-ink">{hood.name_ar}</span>
                            <span className="text-2xs text-muted" dir="ltr">
                              {hood.lat != null && hood.lng != null ? `${hood.lat}, ${hood.lng}` : 'بلا إحداثيات'}
                            </span>
                            {linkedIds.has(hood.id) ? <Badge tone="info">مترابطة</Badge> : <Badge tone="warn">بلا ربط</Badge>}
                            {!hood.active ? <Badge tone="danger">مخفية</Badge> : null}
                            <span className="flex-1" />
                            <button
                              type="button"
                              className={ghostCls}
                              onClick={() =>
                                setHoodDraft({
                                  id: hood.id,
                                  governorate_id: hood.governorate_id,
                                  name_ar: hood.name_ar,
                                  name_en: hood.name_en,
                                  lat: hood.lat != null ? String(hood.lat) : '',
                                  lng: hood.lng != null ? String(hood.lng) : '',
                                  sort_order: String(hood.sort_order),
                                })
                              }
                            >
                              تعديل
                            </button>
                            <button type="button" className={ghostCls} onClick={() => void toggleHood(hood)}>
                              {hood.active ? 'إخفاء' : 'إظهار'}
                            </button>
                            <ConfirmButton
                              label="حذف"
                              title={`حذف «${hood.name_ar}»`}
                              message="سيُحذف الصف. الارتباطات التي تشير إليه تُحذف معه."
                              onConfirm={() => deleteHood(hood)}
                            />
                          </li>
                        ))}
                      </ul>
                    )}
                  </div>
                </details>
              ))}
            </div>
          )}
        </Panel>

        <Panel
          title="المناطق المترابطة"
          description="زوج المناطق المترابطة يُحتسب كرحلة داخلية."
          actions={
            <button
              type="button"
              className={btnCls}
              onClick={() => setLinkDraft({ area_a: '', area_b: '', same_city: true, note: '' })}
              disabled={neighborhoods.length < 2}
            >
              + ربط منطقتين
            </button>
          }
        >
          {loading ? (
            <Skeleton className="h-24" />
          ) : links.length === 0 ? (
            <EmptyState
              icon="🔗"
              title="لا ارتباطات بعد"
              message="اربط منطقتين متجاورتين حتى تُحسب رحلاتهما داخلية."
            />
          ) : (
            <ul className="m-0 flex list-none flex-col gap-1.5 p-0">
              {links.map((link) => (
                <li key={link.id} className="flex flex-wrap items-center gap-2 rounded-sm border border-line px-2.5 py-2 text-xs">
                  <span className="text-ink">{hoodById.get(link.area_a)?.name_ar ?? '—'}</span>
                  <span className="text-muted">↔</span>
                  <span className="text-ink">{hoodById.get(link.area_b)?.name_ar ?? '—'}</span>
                  {link.same_city ? <Badge tone="ok">نفس المدينة</Badge> : <Badge tone="warn">مدينتان</Badge>}
                  <span className="flex-1" />
                  <ConfirmButton
                    label="إلغاء الربط"
                    title="إلغاء ربط المنطقتين"
                    message={link.note ?? 'ستعود الرحلات بينهما إلى الفئة الخارجية.'}
                    onConfirm={() => unlink(link)}
                  />
                </li>
              ))}
            </ul>
          )}
        </Panel>
      </div>

      <Modal
        open={govDraft != null}
        title={govDraft?.id ? 'تعديل محافظة' : 'إضافة محافظة'}
        onClose={() => setGovDraft(null)}
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setGovDraft(null)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} onClick={() => void saveGovernorate()} disabled={busy}>
              {busy ? 'جارٍ الحفظ…' : 'حفظ'}
            </button>
          </>
        }
      >
        {govDraft ? (
          <div className="grid gap-3 sm:grid-cols-2">
            <Field label="الكود *" hint="مثال: cairo — لا يتغيّر بعد الإنشاء عادةً">
              <input
                className={inputCls}
                dir="ltr"
                value={govDraft.code}
                onChange={(event) => setGovDraft({ ...govDraft, code: event.target.value })}
              />
            </Field>
            <Field label="الاسم العربي *">
              <input
                className={inputCls}
                value={govDraft.name_ar}
                onChange={(event) => setGovDraft({ ...govDraft, name_ar: event.target.value })}
              />
            </Field>
            <Field label="الاسم الإنجليزي">
              <input
                className={inputCls}
                dir="ltr"
                value={govDraft.name_en}
                onChange={(event) => setGovDraft({ ...govDraft, name_en: event.target.value })}
              />
            </Field>
            <Field label="الترتيب">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="numeric"
                value={govDraft.sort_order}
                onChange={(event) => setGovDraft({ ...govDraft, sort_order: event.target.value })}
              />
            </Field>
            <Field label="خط العرض (lat)">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="decimal"
                value={govDraft.lat}
                onChange={(event) => setGovDraft({ ...govDraft, lat: event.target.value })}
              />
            </Field>
            <Field label="خط الطول (lng)">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="decimal"
                value={govDraft.lng}
                onChange={(event) => setGovDraft({ ...govDraft, lng: event.target.value })}
              />
            </Field>
            {govDraft.id ? (
              <div className="sm:col-span-2">
                <ConfirmButton
                  label="حذف المحافظة"
                  title="حذف المحافظة"
                  message="لا يمكن حذف محافظة تحتوي مناطق."
                  onConfirm={async () => {
                    const gov = governorates.find((row) => row.id === govDraft.id);
                    if (gov) await deleteGov(gov);
                    setGovDraft(null);
                  }}
                />
              </div>
            ) : null}
          </div>
        ) : null}
      </Modal>

      <Modal
        open={hoodDraft != null}
        title={hoodDraft?.id ? 'تعديل منطقة' : 'إضافة منطقة'}
        onClose={() => setHoodDraft(null)}
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setHoodDraft(null)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} onClick={() => void saveNeighborhood()} disabled={busy}>
              {busy ? 'جارٍ الحفظ…' : 'حفظ'}
            </button>
          </>
        }
      >
        {hoodDraft ? (
          <div className="grid gap-3 sm:grid-cols-2">
            <Field label="المحافظة *">
              <select
                className={inputCls}
                value={hoodDraft.governorate_id}
                onChange={(event) => setHoodDraft({ ...hoodDraft, governorate_id: event.target.value })}
              >
                {governorates.map((gov) => (
                  <option key={gov.id} value={gov.id}>
                    {gov.name_ar}
                  </option>
                ))}
              </select>
            </Field>
            <Field label="الاسم العربي *">
              <input
                className={inputCls}
                value={hoodDraft.name_ar}
                onChange={(event) => setHoodDraft({ ...hoodDraft, name_ar: event.target.value })}
              />
            </Field>
            <Field label="الاسم الإنجليزي">
              <input
                className={inputCls}
                dir="ltr"
                value={hoodDraft.name_en}
                onChange={(event) => setHoodDraft({ ...hoodDraft, name_en: event.target.value })}
              />
            </Field>
            <Field label="الترتيب">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="numeric"
                value={hoodDraft.sort_order}
                onChange={(event) => setHoodDraft({ ...hoodDraft, sort_order: event.target.value })}
              />
            </Field>
            <Field label="خط العرض (lat)">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="decimal"
                value={hoodDraft.lat}
                onChange={(event) => setHoodDraft({ ...hoodDraft, lat: event.target.value })}
              />
            </Field>
            <Field label="خط الطول (lng)">
              <input
                className={inputCls}
                dir="ltr"
                inputMode="decimal"
                value={hoodDraft.lng}
                onChange={(event) => setHoodDraft({ ...hoodDraft, lng: event.target.value })}
              />
            </Field>
          </div>
        ) : null}
      </Modal>

      <Modal
        open={linkDraft != null}
        title="ربط منطقتين"
        onClose={() => setLinkDraft(null)}
        footer={
          <>
            <button type="button" className={ghostCls} onClick={() => setLinkDraft(null)}>
              إلغاء
            </button>
            <button type="button" className={btnCls} onClick={() => void addLink()} disabled={busy}>
              {busy ? 'جارٍ الربط…' : 'ربط'}
            </button>
          </>
        }
      >
        {linkDraft ? (
          <div className="grid gap-3">
            <Field label="المنطقة الأولى">
              <select
                className={inputCls}
                value={linkDraft.area_a}
                onChange={(event) => setLinkDraft({ ...linkDraft, area_a: event.target.value })}
              >
                <option value="">اختر منطقة…</option>
                {hoodOptions.map((hood) => (
                  <option key={hood.id} value={hood.id}>
                    {hood.name_ar} — {governorates.find((gov) => gov.id === hood.governorate_id)?.name_ar ?? ''}
                  </option>
                ))}
              </select>
            </Field>
            <Field label="المنطقة الثانية">
              <select
                className={inputCls}
                value={linkDraft.area_b}
                onChange={(event) => setLinkDraft({ ...linkDraft, area_b: event.target.value })}
              >
                <option value="">اختر منطقة…</option>
                {hoodOptions.map((hood) => (
                  <option key={hood.id} value={hood.id}>
                    {hood.name_ar} — {governorates.find((gov) => gov.id === hood.governorate_id)?.name_ar ?? ''}
                  </option>
                ))}
              </select>
            </Field>
            <Toggle
              checked={linkDraft.same_city}
              onChange={(next) => setLinkDraft({ ...linkDraft, same_city: next })}
              label="نفس المدينة"
              hint="يُستخدم للعرض فقط؛ الحساب يعتمد على الربط نفسه."
            />
            <Field label="ملاحظة">
              <input
                className={inputCls}
                value={linkDraft.note}
                onChange={(event) => setLinkDraft({ ...linkDraft, note: event.target.value })}
              />
            </Field>
          </div>
        ) : null}
      </Modal>
    </>
  );
}
