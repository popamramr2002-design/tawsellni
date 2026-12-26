'use client';

import Link from 'next/link';
import { useMemo, useState } from 'react';
import {
  EmptyState,
  ErrorState,
  Field,
  Modal,
  PageHeader,
  Panel,
  ScopeBlock,
  ServiceUnit,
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
import { ArtPicker, emptyArt, type Art } from '@/components/art-picker';
import { CATEGORY_OPTIONS, PRICING_OPTIONS, labelOf } from '@/lib/constants';
import {
  CARD_ALIASES,
  artKeyForClass,
  classKeyForName,
  cleanVariants,
  estimatedScopeFare,
  loadClassFares,
  loadServiceCards,
  loadServiceTypes,
  loadSettingsBundle,
  scopesForCard,
  splitCards,
  vehicleOptionVisible,
  type ClassFare,
  type ServiceCard,
  type ServiceType,
  type VehicleOption,
} from '@/lib/catalogue';
import { requireClient, writeSetting } from '@/lib/settings';
import { serviceIcon } from '@/lib/service-icons';
import { useAsync } from '@/lib/use-async';

/**
 * الخدمات — one service is one unit.
 *
 * The screen answers «إيه اللي شغال» without opening anything: every service
 * shows its state in words, its numbers, and the scopes it prices. Opening a
 * unit shows its classes; the pencil sets a class's own price without leaving
 * the page, and the card itself opens the service.
 *
 * The layering is the interaction: `.unit-veil` covers the unit at z-index 1,
 * and the switch, the scope heads and the pencils sit above it at z-index 2.
 * Nothing here calls stopPropagation — the controls are not inside the link.
 */

type ScopeSummary = {
  rowId: string;
  code: string;
  label: string;
  icon: string;
  rowName: string;
  rowActive: boolean;
  sharedWith: string | null;
  classes: string[];
  visible: number;
  minFare: number;
  sample: number;
};

type Catalog = {
  cards: ServiceCard[];
  types: ServiceType[];
  options: Record<string, VehicleOption>;
  classFares: ClassFare[];
  /** `app_settings.service_art`, keyed exactly as the app looks it up. */
  art: Record<string, Art>;
};

const loadCatalog = async (): Promise<Catalog> => {
  const [cards, types, settings, classFares] = await Promise.all([
    loadServiceCards(),
    loadServiceTypes(),
    loadSettingsBundle(),
    loadClassFares(),
  ]);
  return { cards, types, options: settings.options, classFares, art: settings.art as Record<string, Art> };
};

const summarize = (
  card: ServiceCard,
  cards: ServiceCard[],
  types: ServiceType[],
  options: Record<string, VehicleOption>,
): ScopeSummary[] =>
  scopesForCard(card, cards, types).map(({ row, scope, sharedWith }) => {
    const classes = cleanVariants(row.variants);
    return {
      rowId: row.id,
      code: row.code,
      label: scope.label,
      icon: scope.icon,
      rowName: row.name,
      rowActive: row.active,
      sharedWith: sharedWith?.name_ar ?? null,
      classes,
      visible: classes.filter((name) => vehicleOptionVisible(row, name, options)).length,
      minFare: Number(row.min_fare ?? 0),
      sample: estimatedScopeFare(row),
    };
  });

export default function ServicesPage() {
  const toast = useToast();
  const [search, setSearch] = useState('');
  const [category, setCategory] = useState('all');
  const [status, setStatus] = useState('all');
  const [busyId, setBusyId] = useState<string | null>(null);
  const [editor, setEditor] = useState<{ rowId: string; scopeLabel: string; name: string } | null>(null);
  const [draft, setDraft] = useState('');
  const [saving, setSaving] = useState(false);
  const [artTarget, setArtTarget] = useState<{ key: string; title: string; subtitle?: string } | null>(null);

  const { data: catalog, loading, error, reload } = useAsync(loadCatalog, []);

  const { rows, duplicates } = useMemo(() => {
    const split = splitCards(catalog?.cards ?? []);
    return { rows: split.cards, duplicates: split.duplicates };
  }, [catalog]);
  const allCards = useMemo(() => catalog?.cards ?? [], [catalog]);
  const types = useMemo(() => catalog?.types ?? [], [catalog]);
  const options = useMemo(() => catalog?.options ?? {}, [catalog]);
  const classFares = useMemo(() => catalog?.classFares ?? [], [catalog]);
  const arts = useMemo(() => catalog?.art ?? {}, [catalog]);

  const summaries = useMemo(
    () => Object.fromEntries(rows.map((card) => [card.id, summarize(card, allCards, types, options)])),
    [rows, allCards, types, options],
  ) as Record<string, ScopeSummary[]>;

  /** The class's own price, or null when the scope's applies. */
  const priceOf = (rowId: string, name: string): number | null => {
    const key = classKeyForName(name);
    if (!key) return null;
    const row = classFares.find((item) => item.service_type_id === rowId && item.vehicle_type_key === key);
    return row?.base_fare == null ? null : Number(row.base_fare);
  };

  const visible = useMemo(() => {
    const q = search.trim().toLowerCase();
    return rows.filter((row) => {
      if (category !== 'all' && row.category !== category) return false;
      if (status === 'active' && !row.active) return false;
      if (status === 'hidden' && row.active) return false;
      if (!q) return true;
      return row.name_ar.toLowerCase().includes(q) || row.code.toLowerCase().includes(q);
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
      toast.error(`«${row.name_ar}» ما اتغيّرتش: ${updateError.message}. الحالة القديمة لسه زي ما هي.`);
      return;
    }
    reload();
    toast.success(next ? `«${row.name_ar}» بقت ظاهرة في التطبيق` : `«${row.name_ar}» اتخفت من التطبيق`);
  };

  const remove = async (row: ServiceCard) => {
    const sb = requireClient();
    const { error: deleteError } = await sb.from('services').delete().eq('id', row.id);
    if (deleteError) {
      toast.error(`«${row.name_ar}» ما اتحذفتش: ${deleteError.message}`);
      return;
    }
    reload();
    toast.success(`«${row.name_ar}» اتحذفت`);
  };

  /**
   * Writes one entry of `service_art` and leaves every other key alone: this
   * row holds the pictures of every card and class in the app, so a blind
   * overwrite would wipe the ones this screen never drew.
   */
  const saveArt = async (next: Art) => {
    if (!artTarget) return;
    const value: Record<string, Art> = {};
    for (const [key, art] of Object.entries(arts)) {
      if (key !== artTarget.key && (art.image || art.icon)) value[key] = art;
    }
    if (next.image || next.icon) value[artTarget.key] = next;
    try {
      await writeSetting('service_art', value);
      toast.success(next.image || next.icon ? 'اتحفظت الصورة' : 'اتشالت الصورة، ورجع الرسم الافتراضي');
      reload();
    } catch (err) {
      toast.error(err instanceof Error ? err.message : 'الصورة ما اتحفظتش. القديمة لسه زي ما هي.');
      throw err;
    }
  };

  const openEditor = (scope: ScopeSummary, name: string) => {
    const own = priceOf(scope.rowId, name);
    setEditor({ rowId: scope.rowId, scopeLabel: scope.label, name });
    setDraft(own === null ? '' : String(own));
  };

  const savePrice = async (inherit: boolean) => {
    if (!editor) return;
    const sb = requireClient();
    const key = classKeyForName(editor.name);
    if (!key) {
      toast.error(`«${editor.name}» مش مربوطة بفئة مركبة، فمفيش مكان لسعرها.`);
      return;
    }
    const raw = draft.trim();
    if (!inherit && (raw === '' || !Number.isFinite(Number(raw)) || Number(raw) < 0)) {
      toast.error('السعر لازم يكون رقم موجب. السعر القديم لسه زي ما هو.');
      return;
    }
    setSaving(true);
    const { error: saveError } = await sb.from('service_vehicle_types').upsert(
      {
        service_type_id: editor.rowId,
        vehicle_type_key: key,
        base_fare: inherit ? null : Number(raw),
        updated_at: new Date().toISOString(),
      },
      { onConflict: 'service_type_id,vehicle_type_key' },
    );
    setSaving(false);
    if (saveError) {
      toast.error(
        `سعر «${editor.name}» ما اتحفظش: ${saveError.message} — السعر القديم لسه زي ما هو.`,
      );
      return;
    }
    toast.success(
      inherit
        ? `«${editor.name}» بقت بتورث سعر النطاق.`
        : `«${editor.name}» بقى عليها ${raw} ج.م في «${editor.scopeLabel}».`,
    );
    setEditor(null);
    reload();
  };

  const activeCount = rows.filter((row) => row.active).length;

  return (
    <>
      <PageHeader
        title="الخدمات"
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

      {duplicates.length > 0 ? (
        <div className="mb-4">
          <Panel title="بطاقات مكررة" description="بطاقات لها نفس كود خدمة أخرى. احذفها حتى لا تظهر الخدمة مرتين.">
            <div className="flex flex-col gap-2">
              {duplicates.map((dup) => (
                <div
                  key={dup.id}
                  className="flex flex-wrap items-center justify-between gap-2 rounded-md border border-warn/40 bg-warn/10 px-3 py-2"
                >
                  <div>
                    <div className="text-sm font-semibold text-ink">{dup.name_ar}</div>
                    <div className="text-2xs text-muted">
                      مكررة لخدمة «{allCards.find((row) => row.code === CARD_ALIASES[dup.code])?.name_ar ?? 'خدمة أخرى'}»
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

      <div className="mb-4 flex flex-wrap items-end gap-2">
        <Field label="بحث" className="w-52">
          <input
            className={inputCls}
            placeholder="بالاسم العربي"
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

      <Tabs
        active={status}
        onChange={setStatus}
        items={[
          { id: 'all', label: 'الكل', count: rows.length },
          { id: 'active', label: 'ظاهرة', count: activeCount },
          { id: 'hidden', label: 'مخفية', count: rows.length - activeCount },
        ]}
      />

      {loading ? (
        <SkeletonTable rows={4} cols={3} />
      ) : visible.length === 0 ? (
        <EmptyState
          title={rows.length === 0 ? 'مفيش خدمات لسه' : 'مفيش نتائج مطابقة'}
          message={rows.length === 0 ? 'أول خدمة تضيفها هتظهر هنا.' : 'جرّب تعديل البحث أو التصنيف.'}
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
        <div className="service-list">
          {visible.map((card, index) => {
            const scopes = summaries[card.id] ?? [];
            const classes = scopes.reduce((sum, scope) => sum + scope.classes.length, 0);
            const lowest = scopes.length > 0 ? Math.min(...scopes.map((scope) => scope.minFare)) : 0;
            // Amber is for a scope that is on with nothing under it: that is a
            // card a rider can open with no vehicle to choose. A service with no
            // scope at all is reported in words, not as a fault.
            const broken = scopes.some((scope) => scope.rowActive && scope.classes.length === 0);
            return (
              <ServiceUnit
                key={card.id}
                name={card.name_ar}
                icon={card.icon}
                iconName={serviceIcon(card.icon)}
                active={card.active}
                busy={busyId === card.id}
                sub={`${labelOf(CATEGORY_OPTIONS, card.category)} · ${labelOf(PRICING_OPTIONS, card.pricing_model)}`}
                onToggle={() => void toggleActive(card)}
                art={arts[card.code] ?? emptyArt()}
                onArt={() =>
                  setArtTarget({
                    key: card.code,
                    title: `صورة «${card.name_ar}»`,
                    subtitle: 'الصورة اللي بتظهر على بطاقة الخدمة في تطبيق الراكب.',
                  })
                }
                href={`/services/detail?code=${encodeURIComponent(card.code)}`}
                facts={
                  scopes.length === 0 ? (
                    // No scope row in `service_types` is a fact, not a fault: a
                    // service can be priced in its own tables (schools, the
                    // market, the kitchens). The panel says what it knows and
                    // claims nothing about where the price lives.
                    <span className="fact">مفيش نطاق تسعير في جداول التسعير</span>
                  ) : (
                    <>
                      <span className={cx('fact', broken && 'is-warn')}>
                        <b>{scopes.length}</b> {scopes.some((scope) => scope.sharedWith) ? 'نطاق مشترك' : 'نطاق'}
                      </span>
                      <span className="fact-sep" aria-hidden />
                      <span className={cx('fact', classes === 0 && 'is-warn')}>
                        <b>{classes}</b> مركبة
                      </span>
                      <span className="fact-sep" aria-hidden />
                      <span className={cx('fact', lowest === 0 && 'is-warn')}>
                        من <b>{lowest}</b> ج.م
                      </span>
                    </>
                  )
                }
              >
                {scopes.map((scope, scopeIndex) => (
                  <ScopeBlock
                    key={scope.rowId}
                    scope={scope}
                    defaultOpen={index === 0 && scopeIndex === 0}
                    visibleOf={(name) => {
                      const row = types.find((item) => item.id === scope.rowId);
                      return row ? vehicleOptionVisible(row, name, options) : false;
                    }}
                    priceOf={(name) => priceOf(scope.rowId, name)}
                    onEditPrice={(name) => openEditor(scope, name)}
                    artOf={(name) => arts[artKeyForClass(scope.code, name)] ?? emptyArt()}
                    onEditArt={(name) =>
                      setArtTarget({
                        key: artKeyForClass(scope.code, name),
                        title: `صورة «${name}»`,
                        subtitle: `البطاقة دي جوّه ${scope.label}. الصورة بتخص الفئة نفسها، مش الخدمة.`,
                      })
                    }
                    scopeArt={arts[scope.code] ?? emptyArt()}
                    onEditScopeArt={() =>
                      setArtTarget({
                        key: scope.code,
                        title: `صورة «${scope.label}»`,
                        subtitle: `الصورة اللي بتظهر على بطاقة «${scope.label}» نفسها في تطبيق الراكب.`,
                      })
                    }
                  />
                ))}
              </ServiceUnit>
            );
          })}
        </div>
      )}

      <ArtPicker
        open={artTarget !== null}
        title={artTarget?.title ?? ''}
        subtitle={artTarget?.subtitle}
        value={artTarget ? arts[artTarget.key] ?? emptyArt() : emptyArt()}
        onClose={() => setArtTarget(null)}
        onSave={saveArt}
      />

      <Modal
        open={editor !== null}
        title={editor ? `سعر ${editor.name} في ${editor.scopeLabel}` : ''}
        onClose={() => setEditor(null)}
        footer={
          <>
            <button
              type="button"
              className={btnCls}
              disabled={saving}
              onClick={() => void savePrice(false)}
            >
              {saving ? 'جارٍ الحفظ…' : 'حفظ'}
            </button>
            {editor && priceOf(editor.rowId, editor.name) !== null ? (
              <button type="button" className={ghostCls} disabled={saving} onClick={() => void savePrice(true)}>
                ورّث سعر النطاق
              </button>
            ) : null}
            <button type="button" className={ghostCls} onClick={() => setEditor(null)}>
              إلغاء
            </button>
          </>
        }
      >
        <Field label="السعر" hint="لو سيبتها فاضية، الفئة بتاخد سعر النطاق.">
          <input
            className={inputCls}
            inputMode="decimal"
            dir="ltr"
            value={draft}
            onChange={(event) => setDraft(event.target.value)}
          />
        </Field>
      </Modal>
    </>
  );
}
