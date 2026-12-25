import { useEffect, useState } from 'react';
import { loadServiceNames } from './catalogue';

/**
 * An order's kind, and the service it belongs to.
 *
 * Four screens printed the same four words for the same four kinds — «مشوار»,
 * «شحنة»، «طازة»، «مدرسة» — and one of them was a service name typed by hand.
 * The mapping lives here once, and the word comes from the service row; the
 * generic word below is only for a kind whose service row has been deleted.
 */
export const ORDER_KIND_SERVICE: Record<string, string> = {
  ride: 'ride',
  shipment: 'ship',
  grocery: 'grocery',
  school: 'school',
};

/** Only for a kind whose service row is gone: never a second copy of a name. */
const GENERIC: Record<string, string> = {
  ride: 'مشوار',
  shipment: 'شحنة',
  grocery: 'بقالة',
  school: 'مدرسة',
};

/** The service's own name when the row exists; a plain word when it does not. */
export const orderKindLabel = (kind: string, names: Record<string, string>): string => {
  const code = ORDER_KIND_SERVICE[kind];
  const fromRow = code ? names[code] : undefined;
  return fromRow ?? GENERIC[kind] ?? kind;
};

/**
 * The service names, for a component that has no loader of its own.
 *
 * One read per mount, shared by the four screens that label an order's kind.
 * An empty map renders the plain word below, never a wrong name.
 */
export function useServiceNames(): Record<string, string> {
  const [names, setNames] = useState<Record<string, string>>({});
  useEffect(() => {
    let live = true;
    loadServiceNames()
      .then((next) => {
        if (live) setNames(next);
      })
      .catch(() => {
        // A failed read leaves the plain word in place; it never blocks a row.
      });
    return () => {
      live = false;
    };
  }, []);
  return names;
}
