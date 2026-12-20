'use client';

import Link from 'next/link';
import { useMemo, useState } from 'react';
import {
  Badge,
  EmptyState,
  ErrorState,
  Field,
  PageHeader,
  Panel,
  SkeletonTable,
  Tabs,
  btnCls,
  cx,
  ghostCls,
  inputCls,
} from '@/components/kit';
import { CatalogTabs } from '@/components/catalog-tabs';
import { useToast } from '@/components/toast';
import { ConfirmButton } from '@/components/confirm';
import { CATEGORY_OPTIONS, PRICING_OPTIONS, labelOf } from '@/lib/constants';
import {
  CARD_ALIASES,
  cleanVariants,
  loadServiceCards,
  loadServiceTypes,
  loadSettingsBundle,
  scopesForCard,
  splitCards,
  vehicleOptionVisible,
  type ServiceCard,
  type ServiceType,
  type VehicleOption,
} from '@/lib/catalogue';
import { requireClient } from '@/lib/settings';
import { useAsync } from '@/lib/use-async';

type ScopeSummary = {
  rowId: string;
  label: string;
  icon: string;
  rowName: string;
  rowActive: boolean;
  sharedWith: string | null;
  count: number;
  visible: number;
  minFare: number;
};

type Catalog = {
  cards: ServiceCard[];
  types: ServiceType[];
  options: Record<string, VehicleOption>;
};

const loadCatalog = async (): Promise<Catalog> => {
  const [cards, types, settings] = await Promise.all([
    loadServiceCards(),
    loadServiceTypes(),
    loadSettingsBundle(),
  ]);
  return { cards, types, options: settings.options };
};

const summarize = (
  card: ServiceCard,
  cards: ServiceCard[],
  types: ServiceType[],
  options: Record<string, VehicleOption>,
): ScopeSummary[] =>
  scopesForCard(card, cards, types).map(({ row, scope, sharedWith }) => {
    const names = cleanVariants(row.variants);
    return {
      rowId: row.id,
      label: scope.label,
      icon: scope.icon,
      rowName: row.name,
      rowActive: row.active,
      sharedWith: sharedWith?.name_ar ?? null,
      count: names.length,
      visible: names.filter((name) => vehicleOptionVisible(row, name, options)).length,
      minFare: Number(row.min_fare ?? 0),
    };
  });

export default function ServicesPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [category, setCategory] = useState('all');
  const [status, setStatus] = useState('all');
  const [busyId, setBusyId] = useState<string | null>(null);

  const { data: catalog, loading, error, reload } = useAsync(loadCatalog, []);

  /** Real services only. Duplicated cards are folded out and listed apart. */
  const { rows, duplicates } = useMemo(() => {
    const split = splitCards(catalog?.cards ?? []);
    return { rows: split.cards, duplicates: split.duplicates };
  }, [catalog]);
  const allCards = useMemo(() => catalog?.cards ?? [], [catalog]);
  const types = useMemo(() => catalog?.types ?? [], [catalog]);
  const options = useMemo(() => catalog?.options ?? {}, [catalog]);

  const summaries = useMemo(
    () =>
      Object.fromEntries(
        rows.map((card) => [card.id, summarize(card, allCards, types, options)]),
      ) as Record<string, ScopeSummary[]>,
    [rows, allCards, types, options],
  );

  const stats = useMemo(() => {
    const list = Object.values(summaries);
    return {
      total: rows.length,
      active: rows.filter((row) => row.active).length,
      scopes: list.reduce((sum, items) => sum + items.length, 0),
      vehicles: list.reduce((sum, items) => sum + items.reduce((n, item) => n + item.count, 0), 0),
    };
  }, [rows, summaries]);

  const visible = useMemo(() => {
    const q = search.trim().toLowerCase();
    return rows.filter((row) => {
      if (category !== 'all' && row.category !== category) return false;
      if (status === 'active' && !row.active) return false;
      if (status === 'hidden' && row.active) return false;
      if (!q) return true;
      return (
        row.name_ar.toLowerCase().includes(q) ||
        row.name_en.toLowerCase().includes(q) ||
        row.code.toLowerCase().includes(q)
      );
    });
  }, [rows, search, category, status]);

  const toggleActive = async (row: ServiceCard) => {
    const sb = requireClient();
    setBusyId(row.id);
    const next = !row.active;
    const { error: updateError } = await sb
      .from('services')
      .update({ active: next, updated_at: new Date().toISOString() })
      .eq('id', row.id);
    setBusyId(null);
    if (updateError) {
      toast.error(`تعذّر تحديث «${row.name_ar}»: ${updateError.message}`);
      return;
    }
    reload();
    toast.success(next ? `تم تفعيل «${row.name_ar}»` : `تم إخفاء «${row.name_ar}» من التطبيق`);
  };

  const remove = async (row: ServiceCard) => {
    const sb = requireClient();
    const { error: deleteError } = await sb.from('services').delete().eq('id', row.id);
    if (deleteError) {
      toast.error(`تعذّر حذف «${row.name_ar}»: ${deleteError.message}`);
      return;
    }
    reload();
    toast.success(`تم حذف «${row.name_ar}»`);
  };

  return (
    <>
      <PageHeader
        title="الخدمات"
        subtitle="كل خدمة في مكان واحد: فعّل الخدمة أو أخفِها، ثم افتحها لإدارة نطاقاتها ومركباتها وتسعير كل مركبة."
        actions={
          <>
            <Link href="/services/edit" className={btnCls}>
              + إضافة خدمة
            </Link>
            <button type="button" className={ghostCls} onClick={reload}>
              تحديث
            </button>
          </>
        }
      />

      <CatalogTabs />

      {error ? <div className="mb-4"><ErrorState message={error} onRetry={reload} /></div> : null}

      <div className="mb-4 grid grid-cols-2 gap-3 lg:grid-cols-4">
        <StatTile label="إجمالي الخدمات" value={stats.total} hint="خدمات مستقلة في القائمة" tone="brand" />
        <StatTile label="خدمات ظاهرة" value={stats.active} hint="يراها الراكب الآن" tone="ok" />
        <StatTile label="نطاقات التسعير" value={stats.scopes} hint="داخل وخارج المدينة لكل خدمة" tone="info" />
        <StatTile label="مركبات مُدارة" value={stats.vehicles} hint="على مستوى كل نطاق" tone="warn" />
      </div>

      {duplicates.length > 0 ? (
        <div className="mb-4">
          <Panel
            title="بطاقات مكررة"
            description="بطاقات خدمات لها نفس كود خدمة أخرى. احذفها حتى لا تظهر الخدمة مرتين."
          >
            <div className="flex flex-col gap-2">
              {duplicates.map((dup) => (
                <div
                  key={dup.id}
                  className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-warn/40 bg-warn/10 px-3 py-2"
                >
                  <div>
                    <div className="text-sm font-semibold text-ink">{dup.name_ar}</div>
                    <div className="text-[11px] text-muted">
                      {dup.name_en} · <span className="font-mono">{dup.code}</span> — مكررة لخدمة «
                      {allCards.find((row) => row.code === CARD_ALIASES[dup.code])?.name_ar ?? 'خدمة أخرى'}»
                    </div>
                  </div>
                  <ConfirmButton
                    label="حذف البطاقة المكررة"
                    title={`حذف «${dup.name_ar}»`}
                    message="البطاقة المكررة غير مستخدمة في أي تسعير أو مركبة. سيُحذف صفها من جدول services."
                    onConfirm={() => remove(dup)}
                  />
                </div>
              ))}
            </div>
          </Panel>
        </div>
      ) : null}

      <Panel
        title="قائمة الخدمات"
        description={`${visible.length} من ${rows.length} خدمة — الخدمات والمركبات في قائمة واحدة`}
        actions={
          <div className="flex flex-wrap items-end gap-2">
            <Field label="بحث" className="w-52">
              <input
                className={inputCls}
                placeholder="بالاسم العربي أو الإنجليزي"
                value={search}
                onChange={(event) => setSearch(event.target.value)}
              />
            </Field>
            <Field label="التصنيف" className="w-36">
              <select className={inputCls} value={category} onChange={(event) => setCategory(event.target.value)}>
                <option value="all">كل التصنيفات</option>
                {CATEGORY_OPTIONS.map((option) => (
                  <option key={option.value} value={option.value}>
                    {option.label}
                  </option>
                ))}
              </select>
            </Field>
          </div>
        }
      >
        <Tabs
          active={status}
          onChange={setStatus}
          items={[
            { id: 'all', label: 'الكل', count: rows.length },
            { id: 'active', label: 'ظاهرة', count: rows.filter((row) => row.active).length },
            { id: 'hidden', label: 'مخفية', count: rows.filter((row) => !row.active).length },
          ]}
        />

        {loading ? (
          <SkeletonTable rows={4} cols={4} />
        ) : visible.length === 0 ? (
          <EmptyState
            title={rows.length === 0 ? 'لا توجد خدمات بعد' : 'لا نتائج مطابقة'}
            message={rows.length === 0 ? 'ابدأ بإضافة أول خدمة لتظهر في التطبيق.' : 'جرّب تعديل البحث أو التصنيف.'}
            action={
              rows.length === 0 ? (
                <Link href="/services/edit" className={btnCls}>
                  + إضافة خدمة
                </Link>
              ) : (
                <button
                  type="button"
                  className={ghostCls}
                  onClick={() => {
                    setSearch('');
                    setCategory('all');
                    setStatus('all');
                  }}
                >
                  مسح المرشّحات
                </button>
              )
            }
          />
        ) : (
          <div className="svc-grid">
            {visible.map((row) => {
              const scopes = summaries[row.id] ?? [];
              return (
                <article key={row.id} className={cx('svc-card', !row.active && 'is-hidden')}>
                  <div className="flex items-start gap-3">
                    <span
                      className="svc-card-icon"
                      style={{ backgroundColor: `${row.color_theme}1f`, color: row.color_theme }}
                      aria-hidden
                    >
                      {row.icon.length <= 2 ? row.icon : '🧩'}
                    </span>
                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-center gap-1.5">
                        <h3 className="m-0 text-[15px] font-bold text-ink">{row.name_ar}</h3>
                        <span className="font-mono text-[10px] text-muted">{row.code}</span>
                      </div>
                      <div className="text-[11px] text-muted">{row.name_en}</div>
                    </div>
                    <button
                      type="button"
                      role="switch"
                      aria-checked={row.active}
                      aria-label={`${row.active ? 'إخفاء' : 'إظهار'} ${row.name_ar}`}
                      disabled={busyId === row.id}
                      onClick={() => void toggleActive(row)}
                      className={cx(
                        'svc-switch',
                        row.active ? 'is-on' : 'is-off',
                      )}
                    >
                      <span className="svc-switch-knob" />
                    </button>
                  </div>

                  <p className="svc-card-desc">
                    {row.description || 'خدمة في كتالوج توصّلني.'}
                  </p>

                  <div className="flex flex-wrap gap-1.5">
                    <Badge tone="info">{labelOf(CATEGORY_OPTIONS, row.category)}</Badge>
                    <Badge tone="neutral">{labelOf(PRICING_OPTIONS, row.pricing_model)}</Badge>
                    <Badge tone={row.active ? 'ok' : 'warn'}>{row.active ? 'ظاهرة في التطبيق' : 'مخفية'}</Badge>
                  </div>

                  <div className="svc-card-scopes">
                    {scopes.length === 0 ? (
                      <div className="svc-card-empty">لا توجد نطاقات تسعير لهذه الخدمة</div>
                    ) : (
                      scopes.map((scope) => (
                        <div key={scope.rowId} className="svc-card-scope">
                          <span className="svc-card-scope-icon" aria-hidden>
                            {scope.icon}
                          </span>
                          <div className="min-w-0 flex-1">
                            <div className="flex flex-wrap items-center gap-1.5">
                              <span className="text-[12.5px] font-semibold text-ink">{scope.label}</span>
                              {scope.sharedWith ? (
                                <span className="svc-shared-tag">مشترك مع {scope.sharedWith}</span>
                              ) : null}
                            </div>
                            <div className="text-[10.5px] text-muted">
                              {scope.rowName} · {scope.rowActive ? 'النطاق مفعّل' : 'النطاق مخفي'} · من {scope.minFare} ج.م
                            </div>
                          </div>
                          <span className="svc-count" title={`${scope.visible} من ${scope.count} مركبة ظاهرة`}>
                            {scope.visible}/{scope.count} مركبة
                          </span>
                        </div>
                      ))
                    )}
                  </div>

                  <div className="svc-card-actions">
                    <Link
                      href={`/services/detail?code=${encodeURIComponent(row.code)}`}
                      className={btnCls}
                      aria-label={`إدارة ${row.name_ar}`}
                    >
                      فتح الخدمة
                    </Link>
                    <Link href={`/services/edit?id=${row.id}`} className={ghostCls}>
                      تعديل البطاقة
                    </Link>
                    <ConfirmButton
                      label="حذف"
                      title={`حذف «${row.name_ar}»`}
                      message="سيُحذف صف الخدمة نهائيًا. إن كانت مستخدمة سابقًا فالأفضل إخفاؤها بدل الحذف."
                      onConfirm={() => remove(row)}
                    />
                  </div>
                </article>
              );
            })}
          </div>
        )}
      </Panel>
    </>
  );
}

function StatTile({
  label,
  value,
  hint,
  tone,
}: {
  label: string;
  value: number;
  hint: string;
  tone: 'brand' | 'ok' | 'info' | 'warn';
}) {
  return (
    <div className={cx('svc-stat', `tone-${tone}`)}>
      <div className="text-[11.5px] font-semibold text-muted">{label}</div>
      <div className="svc-stat-value">{value}</div>
      <div className="text-[10.5px] text-muted">{hint}</div>
    </div>
  );
}
