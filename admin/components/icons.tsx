'use client';

/**
 * The dashboard's own icon set.
 *
 * The project ships no icon package, so these are hand-written 24px stroke
 * paths (the Lucide/Heroicons geometry) drawn with `currentColor`. They stay
 * crisp at 16–20px inside the sidebar and the top bar.
 */
export type IconName =
  | 'grid'
  | 'receipt'
  | 'users'
  | 'scooter'
  | 'box'
  | 'tag'
  | 'map'
  | 'gear'
  | 'chart'
  | 'wallet'
  | 'bell'
  | 'search'
  | 'sun'
  | 'moon'
  | 'logout'
  | 'chevron'
  | 'panel'
  | 'siren'
  | 'message'
  | 'flag'
  | 'shield'
  | 'image';

const PATHS: Record<IconName, string[]> = {
  grid: ['M3 3h7v7H3z', 'M14 3h7v7h-7z', 'M14 14h7v7h-7z', 'M3 14h7v7H3z'],
  receipt: ['M6 2h12v20l-3-2-3 2-3-2-3 2z', 'M9 7h6', 'M9 11h6', 'M9 15h4'],
  users: ['M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2', 'M9 7a4 4 0 1 0 0 8 4 4 0 0 0 0-8z', 'M22 21v-2a4 4 0 0 0-3-3.9', 'M16 3.1a4 4 0 0 1 0 7.8'],
  scooter: ['M5 17a3 3 0 1 0 0 6 3 3 0 0 0 0-6z', 'M19 17a3 3 0 1 0 0 6 3 3 0 0 0 0-6z', 'M8 18h8l-2-9h-3', 'M16 9h3l2 9'],
  box: ['M21 8v9l-9 4-9-4V8l9-4z', 'M3 8l9 4 9-4', 'M12 12v9'],
  tag: ['M20.6 13.4 13.4 20.6a2 2 0 0 1-2.8 0L3 13V3h10z', 'M7.5 7.5h.01'],
  map: ['M9 3 3 6v15l6-3 6 3 6-3V3l-6 3z', 'M9 3v15', 'M15 6v15'],
  gear: ['M12 15a3 3 0 1 0 0-6 3 3 0 0 0 0 6z', 'M19.4 15a1.7 1.7 0 0 0 .3 1.9l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-2.9 1.2V21a2 2 0 1 1-4 0v-.1A1.7 1.7 0 0 0 7 19.4a1.7 1.7 0 0 0-1.9.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1A1.7 1.7 0 0 0 3 15a1.7 1.7 0 0 0-1.2-2.9H1.7a2 2 0 1 1 0-4h.1A1.7 1.7 0 0 0 3 7a1.7 1.7 0 0 0-.3-1.9l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1A1.7 1.7 0 0 0 7 3h.1A1.7 1.7 0 0 0 9 1.7V1.7a2 2 0 1 1 4 0v.1A1.7 1.7 0 0 0 15 3a1.7 1.7 0 0 0 1.9-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1A1.7 1.7 0 0 0 19.4 7v.1a1.7 1.7 0 0 0 1.2 1.9h.1a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.2 1z'],
  chart: ['M3 3v18h18', 'M7 15l4-5 3 3 5-7'],
  wallet: ['M3 7h18v12H3z', 'M3 7l3-3h12l3 3', 'M16 13h.01'],
  bell: ['M18 8a6 6 0 1 0-12 0c0 7-3 8-3 8h18s-3-1-3-8', 'M13.7 21a2 2 0 0 1-3.4 0'],
  search: ['M11 19a8 8 0 1 0 0-16 8 8 0 0 0 0 16z', 'M21 21l-4.3-4.3'],
  sun: ['M12 17a5 5 0 1 0 0-10 5 5 0 0 0 0 10z', 'M12 1v2', 'M12 21v2', 'M4.2 4.2l1.4 1.4', 'M18.4 18.4l1.4 1.4', 'M1 12h2', 'M21 12h2', 'M4.2 19.8l1.4-1.4', 'M18.4 5.6l1.4-1.4'],
  moon: ['M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z'],
  logout: ['M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4', 'M16 17l5-5-5-5', 'M21 12H9'],
  chevron: ['M9 18l6-6-6-6'],
  panel: ['M3 3h18v18H3z', 'M9 3v18'],
  siren: ['M12 3a6 6 0 0 1 6 6v6H6V9a6 6 0 0 1 6-6z', 'M4 21h16', 'M12 1v1', 'M4.5 5.5l.7.7', 'M19.5 5.5l-.7.7'],
  message: ['M21 15a2 2 0 0 1-2 2H8l-5 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z'],
  flag: ['M4 21V4', 'M4 4h11l-1 4 1 4H4'],
  shield: ['M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z', 'M9 12l2 2 4-4'],
  image: ['M3 3h18v18H3z', 'M3 16l5-5 4 4 3-3 6 6', 'M8.5 8.5h.01'],
};

export function Icon({
  name,
  size = 18,
  className,
}: {
  name: IconName;
  size?: number;
  className?: string;
}) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={1.7}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      className={className}
    >
      {PATHS[name].map((d) => (
        <path key={d} d={d} />
      ))}
    </svg>
  );
}
