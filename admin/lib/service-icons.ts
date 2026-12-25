import type { IconName } from '@/components/icons';

/**
 * The icon a service row asks for, drawn from the panel's own set.
 *
 * `services.icon` holds a material icon name (`local_taxi`, `shopping_basket`).
 * The panel has one icon set, so the row's name is translated here — once, in
 * one file — instead of each screen inventing an emoji. A name with no match
 * returns null, and the card prints the service's first letter rather than an
 * empty square: an empty square reads as broken.
 */
const BY_ROW_ICON: Record<string, IconName> = {
  local_taxi: 'scooter',
  local_shipping: 'box',
  delivery_dining: 'scooter',
  shopping_basket: 'tag',
  storefront: 'tag',
  school: 'users',
  restaurant: 'message',
  restaurant_menu: 'message',
  kitchen: 'message',
  inventory: 'box',
  construction: 'gear',
  home_repair_service: 'gear',
  medical_services: 'shield',
  support_agent: 'message',
  payments: 'wallet',
};

export const serviceIcon = (rowIcon: string | null | undefined): IconName | null => {
  const key = (rowIcon ?? '').trim();
  if (!key) return null;
  return BY_ROW_ICON[key] ?? null;
};
