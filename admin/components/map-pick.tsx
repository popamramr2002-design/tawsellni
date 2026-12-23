'use client';

import { useEffect, useRef, useState } from 'react';

/**
 * Tap-to-pick map, built out of OpenStreetMap tiles.
 *
 * It exists because the operator was asked to paste a Google Maps link to place
 * a kitchen's pickup point, and a pasted short link (maps.app.goo.gl) carries no
 * coordinates at all — so the field was often skipped, the kitchen stayed
 * «ناقصة», and dispatch refused every one of its orders. A pin is something the
 * operator can see and put down, so that is what the field asks for.
 *
 * No key, no library: a tile grid drawn around a centre, and the inverse of the
 * Web Mercator projection to turn a tap back into a latitude and longitude.
 * Tiles are © OpenStreetMap contributors.
 */

export type LatLng = { lat: number; lng: number };

const TILE = 256;

/** فيصل، الجيزة — where this panel's kitchens are until a pin says otherwise. */
const DEFAULT_CENTER: LatLng = { lat: 30.0177, lng: 31.1906 };

function project(lat: number, lng: number, zoom: number): { x: number; y: number } {
  const world = TILE * 2 ** zoom;
  const rad = (lat * Math.PI) / 180;
  return {
    x: ((lng + 180) / 360) * world,
    y: ((1 - Math.log(Math.tan(rad) + 1 / Math.cos(rad)) / Math.PI) / 2) * world,
  };
}

function unproject(x: number, y: number, zoom: number): LatLng {
  const world = TILE * 2 ** zoom;
  const lng = (x / world) * 360 - 180;
  const latRad = Math.atan(Math.sinh(Math.PI * (1 - (2 * y) / world)));
  return { lat: (latRad * 180) / Math.PI, lng };
}

export function MapPick({
  value,
  onChange,
  height = 260,
}: {
  value: LatLng | null;
  onChange: (point: LatLng) => void;
  height?: number;
}) {
  const box = useRef<HTMLDivElement | null>(null);
  const [width, setWidth] = useState(360);
  const [zoom, setZoom] = useState(16);
  const [center, setCenter] = useState<LatLng>(value ?? DEFAULT_CENTER);

  useEffect(() => {
    const element = box.current;
    if (!element) return undefined;
    const measure = () => setWidth(element.clientWidth || 360);
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(element);
    return () => observer.disconnect();
  }, []);

  const centerPx = project(center.lat, center.lng, zoom);
  const originX = centerPx.x - width / 2;
  const originY = centerPx.y - height / 2;
  const world = 2 ** zoom;

  const tiles: Array<{ key: string; url: string; left: number; top: number }> = [];
  for (let ty = Math.floor(originY / TILE); ty <= Math.floor((originY + height) / TILE); ty += 1) {
    if (ty < 0 || ty >= world) continue;
    for (let tx = Math.floor(originX / TILE); tx <= Math.floor((originX + width) / TILE); tx += 1) {
      const wrapped = ((tx % world) + world) % world;
      tiles.push({
        key: `${zoom}/${tx}/${ty}`,
        url: `https://tile.openstreetmap.org/${zoom}/${wrapped}/${ty}.png`,
        left: tx * TILE - originX,
        top: ty * TILE - originY,
      });
    }
  }

  const pinPx = value ? project(value.lat, value.lng, zoom) : null;

  const pick = (event: React.MouseEvent<HTMLDivElement>) => {
    const rect = event.currentTarget.getBoundingClientRect();
    onChange(
      unproject(originX + (event.clientX - rect.left), originY + (event.clientY - rect.top), zoom),
    );
  };

  const zoomTo = (next: number) => {
    const clamped = Math.min(19, Math.max(13, next));
    setCenter(value ?? center);
    setZoom(clamped);
  };

  return (
    <div>
      <div
        ref={box}
        role="presentation"
        onClick={pick}
        style={{
          position: 'relative',
          width: '100%',
          height,
          overflow: 'hidden',
          borderRadius: 12,
          border: '1px solid var(--border)',
          background: 'var(--surface-2, #eee)',
          cursor: 'crosshair',
          touchAction: 'manipulation',
        }}
      >
        {tiles.map((tile) => (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            key={tile.key}
            src={tile.url}
            alt=""
            width={TILE}
            height={TILE}
            draggable={false}
            style={{ position: 'absolute', left: tile.left, top: tile.top, userSelect: 'none' }}
          />
        ))}

        {pinPx ? (
          <div
            aria-hidden
            style={{
              position: 'absolute',
              left: pinPx.x - originX - 11,
              top: pinPx.y - originY - 30,
              fontSize: 'var(--fs-base)',
              lineHeight: '30px',
              pointerEvents: 'none',
              filter: 'drop-shadow(0 2px 3px rgba(0,0,0,.35))',
            }}
          >
            📍
          </div>
        ) : null}

        <div style={{ position: 'absolute', left: 6, top: 6, display: 'flex', gap: 6 }}>
          <button
            type="button"
            className="btn btn-quiet"
            aria-label="تكبير"
            onClick={(event) => {
              event.stopPropagation();
              zoomTo(zoom + 1);
            }}
          >
            +
          </button>
          <button
            type="button"
            className="btn btn-quiet"
            aria-label="تصغير"
            onClick={(event) => {
              event.stopPropagation();
              zoomTo(zoom - 1);
            }}
          >
            −
          </button>
        </div>

        <span
          style={{
            position: 'absolute',
            right: 6,
            bottom: 4,
            fontSize: 'var(--fs-2xs)',
            color: '#333',
            background: 'rgba(255,255,255,.75)',
            padding: '0 4px',
            borderRadius: 4,
            pointerEvents: 'none',
          }}
        >
          © OpenStreetMap
        </span>
      </div>

      <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8, marginTop: 6 }}>
        <span style={{ fontSize: 'var(--fs-xs)', color: 'var(--muted)' }}>
          {value
            ? `${value.lat.toFixed(5)} , ${value.lng.toFixed(5)}`
            : 'دوس على الخريطة تحط الدبوس على باب المطبخ.'}
        </span>
        {value ? (
          <a
            href={`https://www.openstreetmap.org/?mlat=${value.lat}&mlon=${value.lng}#map=18/${value.lat}/${value.lng}`}
            target="_blank"
            rel="noreferrer"
            style={{ fontSize: 'var(--fs-xs)' }}
          >
            شوفها على الخريطة
          </a>
        ) : null}
      </div>
    </div>
  );
}
