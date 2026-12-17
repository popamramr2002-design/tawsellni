import { NextResponse } from 'next/server';
import { createClient } from '@supabase/supabase-js';

export const dynamic = 'force-dynamic';

export async function GET() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY ?? process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) {
    return NextResponse.json({ status: 'error', reason: 'missing_env' }, { status: 503 });
  }
  try {
    const supabase = createClient(url, key);
    const { error } = await supabase.from('services').select('id').limit(1);
    if (error) {
      return NextResponse.json({ status: 'degraded', reason: error.message }, { status: 200 });
    }
    return NextResponse.json({ status: 'ok', timestamp: new Date().toISOString() });
  } catch (e) {
    return NextResponse.json({ status: 'error', reason: String(e) }, { status: 503 });
  }
}
