/**
 * Reads a point out of whatever the operator pasted: a Google Maps link (the
 * `@lat,lng` part, a `?q=`/`?ll=`/`?center=` parameter, or the `!3d!4d` pair)
 * or a plain "lat,lng".
 *
 * Returns null rather than a guess: a wrong point sends a captain to the wrong
 * street, which is worse than refusing the paste. A shortened
 * `maps.app.goo.gl` link carries no coordinates, so it cannot be read here and
 * the caller has to say so instead of failing silently.
 */
export function parseLatLng(raw: string): { lat: number; lng: number } | null {
  const text = raw.trim();
  if (!text) return null;
  const patterns = [
    /@(-?\d{1,3}\.\d+),(-?\d{1,3}\.\d+)/,
    /[?&](?:q|ll|center)=(-?\d{1,3}\.\d+),(-?\d{1,3}\.\d+)/,
    /!3d(-?\d{1,3}\.\d+)!4d(-?\d{1,3}\.\d+)/,
    /^(-?\d{1,3}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)$/,
  ];
  for (const pattern of patterns) {
    const match = text.match(pattern);
    if (!match) continue;
    const lat = Number(match[1]);
    const lng = Number(match[2]);
    if (Number.isFinite(lat) && Number.isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180) {
      return { lat, lng };
    }
  }
  return null;
}
