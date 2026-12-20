import { redirect } from 'next/navigation';

/**
 * Captain levels and commission are edited inside `/pricing` (panel «العمولة
 * والرسوم»). Old bookmarks land there instead of a duplicate page.
 */
export default function LevelsPage() {
  redirect('/pricing');
}
