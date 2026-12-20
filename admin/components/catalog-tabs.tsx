'use client';

import Link from 'next/link';
import { usePathname } from 'next/navigation';
import { cx } from '@/components/kit';
import { Icon, type IconName } from '@/components/icons';

/**
 * The catalogue workspace tabs. Services, vehicles and service artwork are one
 * job, so the sidebar has one entry and these tabs switch between its views.
 */
const TABS: { href: string; label: string; hint: string; icon: IconName; match: string[] }[] = [
  {
    href: '/services',
    label: 'الخدمات',
    hint: 'الأسعار والمركبات لكل خدمة',
    icon: 'tag',
    match: ['/services'],
  },
  {
    href: '/vehicles',
    label: 'كتالوج المركبات',
    hint: 'المواصفات العامة',
    icon: 'scooter',
    match: ['/vehicles'],
  },
  {
    href: '/service-art',
    label: 'مظهر الخدمات',
    hint: 'الصور والأيقونات',
    icon: 'image',
    match: ['/service-art'],
  },
];

export function CatalogTabs() {
  const pathname = usePathname();
  return (
    <nav className="ws-tabs" aria-label="مساحة الكتالوج والتسعير">
      {TABS.map((tab) => {
        const active = tab.match.some(
          (prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`),
        );
        return (
          <Link
            key={tab.href}
            href={tab.href}
            aria-current={active ? 'page' : undefined}
            className={cx('ws-tab', active && 'is-active')}
          >
            <span className="ws-tab-icon">
              <Icon name={tab.icon} size={17} />
            </span>
            <span className="ws-tab-text">
              <strong>{tab.label}</strong>
              <small>{tab.hint}</small>
            </span>
          </Link>
        );
      })}
    </nav>
  );
}
