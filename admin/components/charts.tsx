'use client';

import { useMemo } from 'react';
import { number as formatNumber } from '@/lib/format';

/** Hand-rolled SVG charts — no charting dependency, no canvas, no API key. */

const nice = (value: number): string => {
  if (value >= 1_000_000) return `${(value / 1_000_000).toFixed(1)}م`;
  if (value >= 1000) return `${Math.round(value / 1000)}ألف`;
  return String(Math.round(value));
};

export type Point = { label: string; value: number };

export function LineChart({
  points,
  height = 200,
  color = 'var(--brand)',
  formatValue = nice,
  ariaLabel,
}: {
  points: Point[];
  height?: number;
  color?: string;
  formatValue?: (value: number) => string;
  ariaLabel: string;
}) {
  const width = 640;
  const pad = { top: 12, right: 8, bottom: 24, left: 44 };
  const innerW = width - pad.left - pad.right;
  const innerH = height - pad.top - pad.bottom;

  const { line, area, ticks, labels } = useMemo(() => {
    if (points.length === 0) {
      return { line: '', area: '', ticks: [] as number[], labels: [] as Point[] };
    }
    const max = Math.max(1, ...points.map((p) => p.value));
    const stepX = points.length > 1 ? innerW / (points.length - 1) : 0;
    const xy = points.map((p, i) => {
      const x = pad.left + i * stepX;
      const y = pad.top + innerH - (p.value / max) * innerH;
      return { x, y };
    });
    const path = xy.map((p, i) => `${i === 0 ? 'M' : 'L'}${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(' ');
    const areaPath = `${path} L${(pad.left + innerW).toFixed(1)},${(pad.top + innerH).toFixed(1)} L${pad.left},${(pad.top + innerH).toFixed(1)} Z`;
    const grid = [0, 0.25, 0.5, 0.75, 1].map((f) => max * (1 - f));
    const every = Math.max(1, Math.ceil(points.length / 7));
    return {
      line: path,
      area: areaPath,
      ticks: grid,
      labels: points.filter((_, i) => i % every === 0),
    };
  }, [points, innerH, innerW, pad.left, pad.top]);

  if (points.length === 0) {
    return <p className="m-0 py-8 text-center text-xs text-muted">لا توجد بيانات في هذه الفترة.</p>;
  }

  const max = Math.max(1, ...points.map((p) => p.value));
  const stepX = points.length > 1 ? innerW / (points.length - 1) : 0;

  return (
    <svg
      role="img"
      aria-label={ariaLabel}
      viewBox={`0 0 ${width} ${height}`}
      className="h-auto w-full"
      preserveAspectRatio="none"
    >
      <defs>
        <linearGradient id="lineFill" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stopColor={color} stopOpacity="0.35" />
          <stop offset="100%" stopColor={color} stopOpacity="0" />
        </linearGradient>
      </defs>
      {ticks.map((tick, i) => {
        const y = pad.top + (innerH / 4) * i;
        return (
          <g key={i}>
            <line x1={pad.left} x2={width - pad.right} y1={y} y2={y} stroke="var(--border)" strokeWidth="1" />
            <text x={width - pad.right} y={y - 4} textAnchor="end" fontSize="9" fill="var(--muted)">
              {formatValue(tick)}
            </text>
          </g>
        );
      })}
      <path d={area} fill="url(#lineFill)" />
      <path d={line} fill="none" stroke={color} strokeWidth="2.5" strokeLinejoin="round" strokeLinecap="round" />
      {points.map((p, i) => {
        const x = pad.left + i * stepX;
        const y = pad.top + innerH - (p.value / max) * innerH;
        return <circle key={p.label + i} cx={x} cy={y} r="2.5" fill={color} />;
      })}
      {labels.map((p) => {
        const index = points.indexOf(p);
        const x = pad.left + index * stepX;
        return (
          <text key={`label-${p.label}-${index}`} x={x} y={height - 6} textAnchor="middle" fontSize="9" fill="var(--muted)">
            {p.label}
          </text>
        );
      })}
    </svg>
  );
}

export type Slice = { label: string; value: number; color: string };

export function Donut({ slices, size = 168, ariaLabel }: { slices: Slice[]; size?: number; ariaLabel: string }) {
  const total = slices.reduce((sum, slice) => sum + slice.value, 0);
  const radius = 60;
  const circumference = 2 * Math.PI * radius;
  let offset = 0;

  if (total <= 0) {
    return <p className="m-0 py-8 text-center text-xs text-muted">لا توجد بيانات لعرضها.</p>;
  }

  return (
    <div className="flex flex-wrap items-center gap-5">
      <svg role="img" aria-label={ariaLabel} viewBox="0 0 160 160" className="h-40 w-40 flex-none">
        <circle cx="80" cy="80" r={radius} fill="none" stroke="var(--surface)" strokeWidth="20" />
        {slices.map((slice) => {
          const length = (slice.value / total) * circumference;
          const dash = `${length} ${circumference - length}`;
          const rotation = (offset / total) * 360 - 90;
          offset += slice.value;
          return (
            <circle
              key={slice.label}
              cx="80"
              cy="80"
              r={radius}
              fill="none"
              stroke={slice.color}
              strokeWidth="20"
              strokeDasharray={dash}
              transform={`rotate(${rotation} 80 80)`}
            />
          );
        })}
        <text x="80" y="76" textAnchor="middle" fontSize="13" fill="var(--text)" fontWeight="700">
          {formatNumber(total)}
        </text>
        <text x="80" y="92" textAnchor="middle" fontSize="9" fill="var(--muted)">
          الإجمالي
        </text>
      </svg>
      <ul className="m-0 flex list-none flex-col gap-1.5 p-0 text-xs">
        {slices.map((slice) => (
          <li key={slice.label} className="flex items-center gap-2">
            <span
              className="block h-2.5 w-2.5 rounded-xs"
              aria-hidden
              style={{ backgroundColor: slice.color }}
            />
            <span className="text-ink">{slice.label}</span>
            <span className="text-muted">
              {formatNumber(slice.value)} (
              {total > 0 ? Math.round((slice.value / total) * 100) : 0}%)
            </span>
          </li>
        ))}
      </ul>
    </div>
  );
}

export const WEEK_DAYS = ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];

export function Heatmap({
  matrix,
  ariaLabel,
  color = 'var(--brand)',
}: {
  /** 7 rows (Saturday first) × 24 columns (hour). */
  matrix: number[][];
  ariaLabel: string;
  color?: string;
}) {
  const max = Math.max(1, ...matrix.flat());
  return (
    <div className="overflow-x-auto">
      <table className="border-separate border-spacing-0.5" aria-label={ariaLabel}>
        <thead>
          <tr>
            <th className="w-16" />
            {Array.from({ length: 24 }).map((_, hour) => (
              <th key={hour} className="text-2xs font-normal text-muted">
                {hour % 3 === 0 ? hour : ''}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {matrix.map((row, dayIndex) => (
            <tr key={WEEK_DAYS[dayIndex]}>
              <th className="text-2xs font-medium text-muted">{WEEK_DAYS[dayIndex]}</th>
              {row.map((value, hour) => (
                <td key={hour} className="p-0">
                  <div
                    title={`${WEEK_DAYS[dayIndex]} ${hour}:00 — ${value}`}
                    className="h-4 w-4 rounded-xs"
                    style={{
                      backgroundColor: value === 0 ? 'var(--surface)' : color,
                      opacity: value === 0 ? 1 : 0.25 + (value / max) * 0.75,
                    }}
                  />
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
