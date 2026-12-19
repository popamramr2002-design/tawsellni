import { requireClient, readSetting } from '@/lib/settings';

/**
 * One service taxonomy for the whole dashboard.
 *
 * `services` is the single source of truth for the services the rider sees.
 * `service_types` are fare rows that belong to a service card (linked by
 * `service_id`, or by code for older rows). `variants` and the `ride:*` keys in
 * `app_settings` are the vehicles inside a service. The admin never shows a
 * fare row or a vehicle as a separate service.
 */

export type ServiceType = {
  id: string;
  code: string;
  name: string;
  icon: string;
  base_fare: number;
  per_km: number;
  per_min: number;
  min_fare: number;
  hourly_rate: number;
  scope: string;
  variants: string[] | null;
  sort_order: number;
  active: boolean;
  service_id?: string | null;
};

export type ServiceCard = {
  id: string;
  code: string;
  name_ar: string;
  name_en: string;
  icon: string;
  image_url: string | null;
  description: string | null;
  category: string;
  provider_type: string;
  requester_type: string;
  pricing_model: string;
  requires_tracking: boolean;
  requires_approval: boolean;
  color_theme: string;
  sort_order: number;
  active: boolean;
};

export type VehicleDetail = {
  seats?: number;
  max_weight_kg?: number;
  min_weight_kg?: number;
  description?: string;
  note?: string;
};

export type Art = { image?: string; icon?: string };

export type VehicleOption = {
  visible: boolean;
  hourly_rate: number;
};

export type Vehicle = {
  /** The display name, e.g. «فان» or «موتوسيكل». */
  name: string;
  /** Every service that offers this vehicle. */
  services: { code: string; name: string }[];
  seats: number | null;
  minWeight: number | null;
  maxWeight: number | null;
  description: string;
  image: string | null;
  hourlyRate: number | null;
  visible: boolean;
  /**
   * The `service_art` / `vehicle_details` / `vehicle_options` key
   * (`inside_city:فان` or `ride:scooter`). The app reads exactly these keys,
   * so what the admin writes is what the app shows.
   */
  key: string;
  /** The `service_types.code` the vehicle belongs to. */
  serviceCode: string;
};

const SERVICE_CARD_SELECT = [
  'id',
  'code',
  'name_ar',
  'name_en',
  'icon',
  'image_url',
  'description',
  'category',
  'provider_type',
  'requester_type',
  'pricing_model',
  'requires_tracking',
  'requires_approval',
  'color_theme',
  'sort_order',
  'active',
].join(', ');

const SERVICE_TYPE_SELECT = [
  'id',
  'code',
  'name',
  'icon',
  'base_fare',
  'per_km',
  'per_min',
  'min_fare',
  'hourly_rate',
  'scope',
  'variants',
  'sort_order',
  'active',
  'service_id',
].join(', ');

export async function loadServiceCards(): Promise<ServiceCard[]> {
  const sb = requireClient();
  const { data, error } = await sb.from('services').select(SERVICE_CARD_SELECT).order('sort_order', {
    ascending: true,
  });
  if (error) throw new Error(`تعذّر تحميل الخدمات: ${error.message}`);
  return (data ?? []) as unknown as ServiceCard[];
}

export async function loadServiceTypes(): Promise<ServiceType[]> {
  const sb = requireClient();
  const { data, error } = await sb
    .from('service_types')
    .select(SERVICE_TYPE_SELECT)
    .order('sort_order', { ascending: true });
  if (error) throw new Error(`تعذّر تحميل الخدمات والأسعار: ${error.message}`);
  return ((data ?? []) as unknown as Partial<ServiceType>[]).map((row) => ({
    ...(row as ServiceType),
    service_id: row.service_id ?? null,
  }));
}

export type SettingsBundle = {
  details: Record<string, VehicleDetail>;
  art: Record<string, Art>;
  options: Record<string, VehicleOption>;
};

export async function loadSettingsBundle(): Promise<SettingsBundle> {
  const sb = requireClient();
  const [details, art, options] = await Promise.all([
    readSetting<Record<string, VehicleDetail>>('vehicle_details', {}),
    readSetting<Record<string, Art>>('service_art', {}),
    readSetting<Record<string, VehicleOption>>('vehicle_options', {}),
  ]);
  return { details, art, options };
}

/** Normalised label, so «موتوسيكل » and «موتوسيكل» count as one vehicle. */
export const normalizeLabel = (value: string): string =>
  value
    .trim()
    .replace(/\s+/g, ' ')
    .replace(/[أإآ]/g, 'ا')
    .replace(/ة/g, 'ه');

/**
 * True duplicate card codes that fold into the card they copy.
 * «مندوب توصيل» (شحن داخل المدينة) and «شحن وطرود» (شحن خارج المدينة) are two
 * different services, so neither is an alias of the other.
 */
export const CARD_ALIASES: Record<string, string> = {
  delivery: 'delivery_agent',
};

/** `service_types.code` → the service card that owns the fare row. */
export const TYPE_CARD_ALIASES: Record<string, string> = {
  inside_city: 'ride',
  delivery: 'delivery_agent',
  delivery_agent: 'delivery_agent',
  intercity: 'ride',
  sedan: 'ride',
  premium: 'ride',
  scooter: 'ride',
  ride: 'ride',
  freight: 'ship',
  parcel: 'ship',
  market: 'grocery',
  grocery: 'grocery',
  school: 'school',
};

/**
 * The scopes (fare rows) each service offers. Inside and outside the city are
 * two separate groups: each has its own fare and its own vehicle list, so the
 * motorbike can be offered for one and hidden for the other.
 */
export const SERVICE_SCOPES: Record<string, { code: string; sharedWith?: string }[]> = {
  ride: [{ code: 'inside_city' }, { code: 'intercity' }],
  delivery_agent: [{ code: 'inside_city', sharedWith: 'ride' }],
  ship: [{ code: 'freight' }, { code: 'parcel' }],
  grocery: [{ code: 'market' }],
  school: [{ code: 'school' }],
};

export type ScopeKind = 'inside_city' | 'intercity' | 'freight' | 'parcel' | 'market' | 'school' | 'other';

export type ScopeInfo = {
  kind: ScopeKind;
  label: string;
  hint: string;
  icon: string;
};

const SCOPE_INFO: Record<string, ScopeInfo> = {
  inside_city: { kind: 'inside_city', label: 'داخل المدينة', hint: 'مشاوير داخل نفس المدينة', icon: '🏙️' },
  intercity: { kind: 'intercity', label: 'خارج المدينة', hint: 'مشاوير بين المدن والمحافظات', icon: '🛣️' },
  freight: { kind: 'freight', label: 'خارج المدينة', hint: 'شحن ونقل بين المدن', icon: '🚚' },
  parcel: { kind: 'parcel', label: 'الطرود', hint: 'طرود ومستندات', icon: '📦' },
  market: { kind: 'market', label: 'طازة', hint: 'طلبات السوق والتموين', icon: '🛒' },
  school: { kind: 'school', label: 'المدرسة', hint: 'اشتراكات المشوار المدرسي', icon: '🎒' },
};

/** The inside/outside group a fare row belongs to. */
export function scopeInfo(row: ServiceType): ScopeInfo {
  const known = SCOPE_INFO[row.code] ?? SCOPE_INFO[row.scope ?? ''];
  if (known) return known;
  return { kind: 'other', label: row.name, hint: 'نطاق تسعير تابع للخدمة', icon: '•' };
}

export type ServiceScopeRow = {
  row: ServiceType;
  scope: ScopeInfo;
  /** Set when two services read the same fare row (مندوب توصيل يستخدم صف داخل المدينة). */
  sharedWith: ServiceCard | null;
};

/**
 * The fare rows a service shows in the admin, in scope order. For «الركاب»
 * these are داخل المدينة (`inside_city`) and خارج المدينة (`intercity`).
 */
export function scopesForCard(
  card: ServiceCard,
  allCards: ServiceCard[],
  types: ServiceType[],
): ServiceScopeRow[] {
  const byCode = new Map(types.map((row) => [row.code, row]));
  const seen = new Set<string>();
  const out: ServiceScopeRow[] = [];

  const add = (row: ServiceType, sharedWithCode?: string) => {
    if (seen.has(row.id)) return;
    seen.add(row.id);
    out.push({
      row,
      scope: scopeInfo(row),
      sharedWith: sharedWithCode
        ? allCards.find((item) => item.code === sharedWithCode) ?? null
        : null,
    });
  };

  const map = SERVICE_SCOPES[card.code];
  if (map) {
    for (const entry of map) {
      const row = byCode.get(entry.code);
      if (row) add(row, entry.sharedWith);
    }
    return out;
  }

  for (const row of types) {
    if (ownerCode(row, allCards) === card.code) add(row);
  }
  return out;
}

/** A variant is a vehicle name. Anything with `:` is a leaked key, not a name. */
export const isVariantName = (value: string): boolean => {
  const label = value.trim();
  return label.length > 0 && !label.includes(':');
};

/** Clean, unique vehicle names a fare row lists. */
export function cleanVariants(variants: string[] | null | undefined): string[] {
  const seen = new Set<string>();
  const out: string[] = [];
  for (const raw of variants ?? []) {
    if (!isVariantName(raw)) continue;
    const name = raw.trim();
    const key = normalizeLabel(name);
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(name);
  }
  return out;
}

/**
 * The vehicles of ONE fare row (one scope). Every row keeps its own list and
 * its own `${row.code}:${vehicle}` settings, so the motorbike is one entry in
 * «داخل المدينة» and another in «خارج المدينة».
 */
export function rowVehicles(row: ServiceType, settings: SettingsBundle): Vehicle[] {
  return cleanVariants(row.variants).map((name) => {
    const key = `${row.code}:${name}`;
    const detail = settings.details[key] ?? {};
    const option = settings.options[key];
    return {
      name,
      services: [{ code: row.code, name: row.name }],
      seats: detail.seats ?? null,
      minWeight: detail.min_weight_kg ?? null,
      maxWeight: detail.max_weight_kg ?? null,
      description: detail.description ?? '',
      image: settings.art[key]?.image ?? null,
      hourlyRate: option?.hourly_rate ?? null,
      visible: option?.visible ?? true,
      key,
      serviceCode: row.code,
    };
  });
}

/** The ride scopes whose vehicles appear on the rider home tabs. */
export const isRideScopeCode = (code: string): boolean =>
  code === 'inside_city' || code === 'intercity';

/**
 * The booking screen reads `ride:<key>` (scooter, private, tricycle, van, bus)
 * while the service rows list the Arabic name. This map keeps the two in sync,
 * so adding or hiding «موتوسيكل» in the admin changes the booking screen too.
 */
export const RIDE_KEY_BY_NAME: Record<string, string> = {
  [normalizeLabel('موتوسيكل')]: 'scooter',
  [normalizeLabel('سكوتر')]: 'scooter',
  [normalizeLabel('ملاكي')]: 'private',
  [normalizeLabel('سيارة')]: 'private',
  [normalizeLabel('توك توك')]: 'tricycle',
  [normalizeLabel('تروسيكل')]: 'tricycle',
  [normalizeLabel('فان')]: 'van',
  [normalizeLabel('أتوبيس')]: 'bus',
  [normalizeLabel('اتوبيس')]: 'bus',
  [normalizeLabel('باص')]: 'bus',
};

export function rideKeyForName(name: string): string | null {
  return RIDE_KEY_BY_NAME[normalizeLabel(name)] ?? null;
}

/** The real scope rows only; legacy fare rows (sedan, scooter, premium, pickup) are not services. */
export function scopeRows(types: ServiceType[]): ServiceType[] {
  const allowed = new Set<string>();
  for (const list of Object.values(SERVICE_SCOPES)) {
    for (const entry of list) allowed.add(entry.code);
  }
  return types.filter((row) => allowed.has(row.code));
}

export type VehicleScopeOption = {
  /** `service_types.code` the vehicle is added to. */
  code: string;
  /** Readable label, e.g. «توصيل الركاب — داخل المدينة». */
  label: string;
  row: ServiceType;
};

/**
 * The checkboxes of the vehicle form: one per real scope (inside/outside the
 * city, freight, parcels …), never a legacy fare row. The shared inside-city
 * row appears once, labelled for both services that read it.
 */
export function vehicleScopeOptions(cards: ServiceCard[], types: ServiceType[]): VehicleScopeOption[] {
  const out: VehicleScopeOption[] = [];
  const seen = new Set<string>();
  const { cards: canonical } = splitCards(cards);
  for (const card of canonical) {
    for (const entry of scopesForCard(card, cards, types)) {
      if (seen.has(entry.row.id)) continue;
      seen.add(entry.row.id);
      const services = entry.sharedWith ? `${card.name_ar} و${entry.sharedWith.name_ar}` : card.name_ar;
      out.push({
        code: entry.row.code,
        label: `${services} — ${entry.scope.label}`,
        row: entry.row,
      });
    }
  }
  if (out.length > 0) return out;
  const seenCodes = new Set<string>();
  for (const row of scopeRows(types)) {
    if (seenCodes.has(row.code)) continue;
    seenCodes.add(row.code);
    const info = scopeInfo(row);
    out.push({ code: row.code, label: `${row.name} — ${info.label}`, row });
  }
  return out;
}

/** Whether a vehicle is shown for one scope row. The ride key wins so the
 * booking screen and the rider home agree on the same vehicle. */
export function vehicleOptionVisible(
  row: ServiceType,
  name: string,
  options: Record<string, VehicleOption>,
): boolean {
  if (isRideScopeCode(row.code)) {
    const rideKey = rideKeyForName(name);
    if (rideKey) {
      const rideOption = options[`ride:${rideKey}`];
      if (rideOption) return rideOption.visible;
    }
  }
  return options[`${row.code}:${name}`]?.visible ?? true;
}

/** Known vehicle names offered as quick-add chips in the admin. */
export const COMMON_VEHICLE_NAMES: string[] = [
  'موتوسيكل',
  'ملاكي',
  'مميز',
  'فان',
  'تروسيكل',
  'ربع نقل',
  'نص نقل',
  'نقل',
  'أتوبيس',
  'توك توك',
  'طرود',
];

/** Every vehicle name already used by any fare row, for suggestions. */
export function knownVehicleNames(types: ServiceType[]): string[] {
  const names = new Map<string, string>();
  for (const row of types) {
    for (const name of cleanVariants(row.variants)) {
      if (!names.has(normalizeLabel(name))) names.set(normalizeLabel(name), name);
    }
  }
  for (const name of COMMON_VEHICLE_NAMES) {
    if (!names.has(normalizeLabel(name))) names.set(normalizeLabel(name), name);
  }
  return [...names.values()];
}

/**
 * The card code a fare row belongs to. The known code mapping wins over
 * `service_id`, because older rows can point to another card. The ride card
 * owns `inside_city` and `intercity`; «مندوب توصيل» reads the same inside-city
 * row through SERVICE_SCOPES, so both screens stay in sync with the app.
 */
function ownerCode(type: ServiceType, cards: ServiceCard[]): string | null {
  const codes = new Set(cards.map((card) => card.code));
  const alias = TYPE_CARD_ALIASES[type.code];
  if (alias && codes.has(alias)) return alias;
  if (type.service_id) {
    const byId = cards.find((card) => card.id === type.service_id);
    if (byId) {
      const target = CARD_ALIASES[byId.code];
      return target && codes.has(target) ? target : byId.code;
    }
  }
  return codes.has(type.code) ? type.code : null;
}

/**
 * Splits service cards into the real services and cards that duplicate one.
 * A duplicate card is never shown as a service row; the admin sees it in a
 * separate section and can delete it.
 */
export function splitCards(cards: ServiceCard[]): {
  cards: ServiceCard[];
  duplicates: ServiceCard[];
} {
  const codes = new Set(cards.map((card) => card.code));
  const duplicates: ServiceCard[] = [];
  const canonical = cards.filter((card) => {
    const target = CARD_ALIASES[card.code];
    if (target && codes.has(target)) {
      duplicates.push(card);
      return false;
    }
    return true;
  });
  return { cards: canonical, duplicates };
}

/** The fare rows (`service_types`) that belong to one service card. */
export function typesForCard(card: ServiceCard, allCards: ServiceCard[], types: ServiceType[]): ServiceType[] {
  return types.filter((type) => ownerCode(type, allCards) === card.code);
}

/** The service card a fare row belongs to, for labels on the pricing page. */
export function cardForType(type: ServiceType, cards: ServiceCard[]): ServiceCard | null {
  const code = ownerCode(type, cards);
  return code ? cards.find((card) => card.code === code) ?? null : null;
}

/**
 * Builds one entry per variant of every service, with the admin values that
 * belong to it. A name listed by two services is a different key
 * (`inside_city:فان` vs `freight:فان`), but the vehicles directory shows it
 * once, with both services named — the same grouping the old page had.
 */
export function buildVehicles(types: ServiceType[], settings: SettingsBundle): Vehicle[] {
  const byName = new Map<string, Vehicle>();

  for (const service of types) {
    for (const rawVariant of service.variants ?? []) {
      if (!isVariantName(rawVariant)) continue;
      const variant = rawVariant.trim();
      const key = `${service.code}:${variant}`;
      const detail = settings.details[key] ?? {};
      const option = settings.options[key];
      const image = settings.art[key]?.image ?? null;
      const nameKey = normalizeLabel(variant);
      const current = byName.get(nameKey);
      if (!current) {
        byName.set(nameKey, {
          name: variant,
          services: [{ code: service.code, name: service.name }],
          seats: detail.seats ?? null,
          minWeight: detail.min_weight_kg ?? null,
          maxWeight: detail.max_weight_kg ?? null,
          description: detail.description ?? '',
          image,
          hourlyRate: option?.hourly_rate ?? null,
          visible: option?.visible ?? true,
          key,
          serviceCode: service.code,
        });
        continue;
      }
      if (!current.services.some((item) => item.code === service.code)) {
        current.services.push({ code: service.code, name: service.name });
      }
      if (!current.image && image) current.image = image;
      if (current.seats == null && detail.seats != null) current.seats = detail.seats;
      if (current.minWeight == null && detail.min_weight_kg != null) {
        current.minWeight = detail.min_weight_kg;
      }
      if (current.maxWeight == null && detail.max_weight_kg != null) {
        current.maxWeight = detail.max_weight_kg;
      }
      if (!current.description && detail.description) current.description = detail.description;
      if (option) {
        current.visible = current.visible && option.visible;
        current.hourlyRate = option.hourly_rate;
      }
    }
  }

  return [...byName.values()].sort((a, b) => a.name.localeCompare(b.name, 'ar'));
}

/** The ride booking screen offers `ride:<key>` vehicles; all are kept here. */
export const RIDE_VEHICLE_KEYS = [
  'ride:scooter',
  'ride:private',
  'ride:tricycle',
  'ride:van',
  'ride:bus',
] as const;

export const RIDE_VEHICLE_LABELS: Record<string, string> = {
  scooter: 'موتوسيكل',
  private: 'ملاكي',
  tricycle: 'توك توك',
  van: 'فان',
  bus: 'أتوبيس',
};

export const RIDE_SERVICE_CODE = 'ride';

export function rideVehicleOptions(types: ServiceType[], settings: SettingsBundle): Vehicle[] {
  void types;
  return RIDE_VEHICLE_KEYS.map((key) => {
    const short = key.slice('ride:'.length);
    return {
      name: RIDE_VEHICLE_LABELS[short] ?? short,
      services: [{ code: RIDE_SERVICE_CODE, name: 'توصيل الركاب' }],
      seats: null,
      minWeight: null,
      maxWeight: null,
      description: '',
      image: settings.art[key]?.image ?? null,
      hourlyRate: settings.options[key]?.hourly_rate ?? null,
      visible: settings.options[key]?.visible ?? true,
      key,
      serviceCode: RIDE_SERVICE_CODE,
    };
  });
}

/**
 * Every vehicle entry the admin needs, built from the real scope rows only
 * (inside/outside the city, freight, parcels …). Legacy fare rows are ignored.
 * The same name is one row; a name on the ride scope uses its `ride:<key>` as
 * the canonical key because the booking screen reads exactly that key.
 */
export function allVehicles(
  types: ServiceType[],
  settings: SettingsBundle,
  cards: ServiceCard[] = [],
): Vehicle[] {
  const byName = new Map<string, Vehicle>();
  const rows = vehicleScopeOptions(cards, types).map((option) => option.row);

  for (const row of rows) {
    for (const name of cleanVariants(row.variants)) {
      const rideKey = isRideScopeCode(row.code) ? rideKeyForName(name) : null;
      const rowKey = `${row.code}:${name}`;
      const key = rideKey ? `ride:${rideKey}` : rowKey;
      const detail = settings.details[rowKey] ?? settings.details[key] ?? {};
      const option = settings.options[rowKey] ?? settings.options[key];
      const image = settings.art[rowKey]?.image ?? settings.art[key]?.image ?? null;
      const visible = rideKey
        ? settings.options[key]?.visible ?? settings.options[rowKey]?.visible ?? true
        : option?.visible ?? true;
      const nameKey = normalizeLabel(name);
      const current = byName.get(nameKey);
      if (!current) {
        byName.set(nameKey, {
          name,
          services: [{ code: row.code, name: row.name }],
          seats: detail.seats ?? null,
          minWeight: detail.min_weight_kg ?? null,
          maxWeight: detail.max_weight_kg ?? null,
          description: detail.description ?? '',
          image,
          hourlyRate: option?.hourly_rate ?? null,
          visible,
          key,
          serviceCode: row.code,
        });
        continue;
      }
      if (!current.services.some((item) => item.code === row.code)) {
        current.services.push({ code: row.code, name: row.name });
      }
      if (!current.image && image) current.image = image;
      if (current.seats == null && detail.seats != null) current.seats = detail.seats;
      if (current.minWeight == null && detail.min_weight_kg != null) {
        current.minWeight = detail.min_weight_kg;
      }
      if (current.maxWeight == null && detail.max_weight_kg != null) {
        current.maxWeight = detail.max_weight_kg;
      }
      if (!current.description && detail.description) current.description = detail.description;
      if (option && current.hourlyRate == null) current.hourlyRate = option.hourly_rate;
      current.visible = current.visible && visible;
    }
  }

  return [...byName.values()].sort((a, b) => a.name.localeCompare(b.name, 'ar'));
}

export const serviceIconFor = (code: string): string =>
  ({
    scooter: '🛵',
    ride: '🛵',
    ship: '📦',
    delivery_agent: '🛵',
    grocery: '🛒',
    school: '🎒',
  } as Record<string, string>)[code] ?? '•';

export const isRideServiceCode = (code: string): boolean => code === RIDE_SERVICE_CODE || code === 'scooter';

export type ServiceScope = 'ride' | 'shared';

export function serviceScope(code: string): ServiceScope {
  return isRideServiceCode(code) ? 'ride' : 'shared';
}
