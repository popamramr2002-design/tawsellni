import { redirect } from 'next/navigation';

/**
 * The minimum production year is now a field on each vehicle in `/vehicles`
 * and `/vehicles/edit`. Old bookmarks land on the vehicles page instead of a
 * separate tab.
 */
export default function VehicleMinYearsPage() {
  redirect('/vehicles');
}
