import { requireClient, readSetting } from '@/lib/settings';

/**
 * The two tables a service owns, plus the `app_settings` rows that hold the
 * per-vehicle values.
 *
 * `services` is the customer-facing card (name, image, description, category,
 * pricing model). `service_types` is the fare catalogue, and its `variants`
 * are the vehicles a rider picks inside that service. The app reads both, so
 * this module only types what the admin pages need and never invents a column.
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
  /** Every service that lists this name in `variants`. */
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
  return (data ?? []) as unknown as ServiceType[];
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

/**
 * Builds one entry per variant of every service, with the admin values that
 * belong to it. A name listed by two services is a different key
 * (`inside_city:فان` vs `freight:فان`), but the dashboard shows it once, with
 * both services named — the same grouping the old `/vehicles` page had.
 */
export function buildVehicles(types: ServiceType[], settings: SettingsBundle): Vehicle[] {
  const byName = new Map<string, Vehicle>();

  for (const service of types) {
    for (const variant of service.variants ?? []) {
      const key = `${service.code}:${variant}`;
      const detail = settings.details[key] ?? {};
      const option = settings.options[key];
      const image = settings.art[key]?.image ?? null;
      const current = byName.get(variant);
      if (!current) {
        byName.set(variant, {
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
      current.services.push({ code: service.code, name: service.name });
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

/** Every vehicle entry the admin needs: service variants plus the ride ones. */
export function allVehicles(types: ServiceType[], settings: SettingsBundle): Vehicle[] {
  // The ride screen always reads its vehicles from `vehicle_options` with the
  // canonical `ride:<key>` keys, even when `service_types` has no `ride` row
  // (the live DB stores the card under `services` and the row as `scooter`).
  // Include all five ride vehicles on every load so موتوسيكل is never missing.
  const rideExists = types.some((type) => isRideServiceCode(type.code));
  const rideVehicles = rideExists ? rideVehicleOptions(types, settings) : [];

  // A `ride` / `scooter` service_type may also list the same vehicles under its
  // own variants. The `ride:<key>` rows are canonical, so drop any variant
  // whose label matches a ride vehicle to keep one row per vehicle.
  const rideLabels = new Set(rideVehicles.map((vehicle) => vehicle.name));
  const serviceVariants = buildVehicles(types, settings).filter(
    (vehicle) => !(isRideServiceCode(vehicle.serviceCode) && rideLabels.has(vehicle.name)),
  );

  return [...serviceVariants, ...rideVehicles].sort((a, b) => a.name.localeCompare(b.name, 'ar'));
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
