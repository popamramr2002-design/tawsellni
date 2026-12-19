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
  inside_city: 'delivery_agent',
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
 * The card code a fare row belongs to. The known code mapping wins over
 * `service_id`, because older rows can point to another card: `inside_city`
 * sits on the ride card in the database while the app reads it for the
 * «مندوب توصيل» screen.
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

/** A variant is a vehicle name. Anything with `:` is a leaked key, not a name. */
const isVariantName = (value: string): boolean => {
  const label = value.trim();
  return label.length > 0 && !label.includes(':');
};

/**
 * Builds one entry per variant of every service, with the admin values that
 * belong to it. A name listed by two services is a different key
 * (`inside_city:فان` vs `freight:فان`), but the dashboard shows it once, with
 * both services named — the same grouping the old `/vehicles` page had.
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
 * Every vehicle entry the admin needs: service variants plus the ride ones.
 * The same vehicle name (e.g. «فان» or «موتوسيكل») is one row. The ride key
 * (`ride:van`) stays the canonical key because the app reads it, and every
 * other service that lists the same name is added to its `services` list.
 */
export function allVehicles(types: ServiceType[], settings: SettingsBundle): Vehicle[] {
  const rideExists = types.some((type) => isRideServiceCode(type.code));
  const rideVehicles = rideExists ? rideVehicleOptions(types, settings) : [];

  const byName = new Map<string, Vehicle>();
  for (const vehicle of rideVehicles) byName.set(normalizeLabel(vehicle.name), vehicle);

  for (const vehicle of buildVehicles(types, settings)) {
    const nameKey = normalizeLabel(vehicle.name);
    const existing = byName.get(nameKey);
    if (!existing) {
      byName.set(nameKey, vehicle);
      continue;
    }
    for (const service of vehicle.services) {
      if (!existing.services.some((item) => item.code === service.code)) {
        existing.services.push(service);
      }
    }
    if (!existing.image && vehicle.image) existing.image = vehicle.image;
    if (existing.seats == null && vehicle.seats != null) existing.seats = vehicle.seats;
    if (existing.minWeight == null && vehicle.minWeight != null) existing.minWeight = vehicle.minWeight;
    if (existing.maxWeight == null && vehicle.maxWeight != null) existing.maxWeight = vehicle.maxWeight;
    if (!existing.description && vehicle.description) existing.description = vehicle.description;
    if (existing.hourlyRate == null && vehicle.hourlyRate != null) existing.hourlyRate = vehicle.hourlyRate;
    existing.visible = existing.visible && vehicle.visible;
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
