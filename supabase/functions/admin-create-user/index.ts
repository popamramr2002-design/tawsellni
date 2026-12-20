// Admin-only user creation.
//
// The dashboard never holds the service-role key. It calls this function with
// the signed-in admin's access token; the function checks `users.role = 'admin'`
// and then creates the auth account + profile + wallet + role rows.
//
// Phone accounts mirror `verify-otp` (`<phone>@phone.tawsellni.app`) so the
// admin-created user can sign in with the normal OTP flow. Email accounts get
// the password the admin types (minimum 8 characters).
//
// deno-lint-ignore-file no-explicit-any
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const ROLES = ['rider', 'captain', 'guardian', 'artisan', 'delivery_agent', 'admin'] as const;

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });
}

function normalisePhone(raw: string): string | null {
  const digits = raw.replace(/[^\d]/g, '');
  if (digits.startsWith('20') && digits.length === 12) return digits;
  if (digits.startsWith('0') && digits.length === 11) return `20${digits.slice(1)}`;
  if (digits.length === 10) return `20${digits}`;
  return null;
}

function randomPassword(): string {
  const bytes = new Uint8Array(24);
  crypto.getRandomValues(bytes);
  return Array.from(bytes).map((b) => b.toString(16).padStart(2, '0')).join('');
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'method_not_allowed' }, 405);

  const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
  if (!token) return json({ error: 'unauthorized' }, 401);

  const admin = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
  );

  // Only an active admin may create accounts.
  const { data: caller, error: callerError } = await admin.auth.getUser(token);
  if (callerError || !caller?.user) return json({ error: 'unauthorized' }, 401);
  const { data: callerProfile } = await admin
    .from('users')
    .select('role, status')
    .eq('id', caller.user.id)
    .maybeSingle();
  if (!callerProfile || callerProfile.role !== 'admin' || callerProfile.status !== 'active') {
    return json({ error: 'forbidden' }, 403);
  }

  let payload: any;
  try {
    payload = await req.json();
  } catch {
    return json({ error: 'invalid_json' }, 400);
  }

  const name = String(payload.name ?? '').trim();
  const rawPhone = String(payload.phone ?? '').trim();
  const email = String(payload.email ?? '').trim().toLowerCase();
  const password = String(payload.password ?? '');
  const primaryRole = String(payload.role ?? 'rider');

  if (name.length < 2) return json({ error: 'invalid_name', message: 'الاسم مطلوب' }, 422);
  if (!ROLES.includes(primaryRole as (typeof ROLES)[number])) {
    return json({ error: 'invalid_role' }, 422);
  }

  const phone = rawPhone ? normalisePhone(rawPhone) : null;
  if (rawPhone && !phone) return json({ error: 'invalid_phone', message: 'رقم الهاتف غير صحيح' }, 422);
  if (!phone && !email) return json({ error: 'phone_or_email_required' }, 422);
  if (!phone && password.length < 8) {
    return json({ error: 'weak_password', message: 'كلمة المرور 8 أحرف على الأقل' }, 422);
  }

  const roles: string[] = [primaryRole];
  if (Array.isArray(payload.roles)) {
    for (const role of payload.roles) {
      const value = String(role);
      if (ROLES.includes(value as (typeof ROLES)[number]) && !roles.includes(value)) roles.push(value);
    }
  }

  const loginEmail = phone ? `${phone}@phone.tawsellni.app` : email;
  const loginPassword = password.length >= 8 ? password : randomPassword();

  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email: loginEmail,
    password: loginPassword,
    email_confirm: true,
    ...(phone ? { phone, user_metadata: { phone } } : { user_metadata: {} }),
  });

  if (createError || !created?.user) {
    const message = `${createError?.message ?? ''}`.toLowerCase();
    if (message.includes('already') || message.includes('registered') || message.includes('duplicate')) {
      return json({ error: 'user_exists', message: 'يوجد حساب بهذا الرقم أو البريد بالفعل' }, 409);
    }
    console.error('create user failed', createError?.message);
    return json({ error: 'create_failed', message: createError?.message ?? 'تعذّر إنشاء الحساب' }, 500);
  }

  const userId = created.user.id;

  const { error: userError } = await admin.from('users').insert({
    id: userId,
    name,
    phone: phone ?? null,
    role: primaryRole,
    status: 'active',
    role_selected: true,
  });

  if (userError) {
    await admin.auth.admin.deleteUser(userId);
    const message = userError.message.toLowerCase();
    if (message.includes('duplicate') || message.includes('unique')) {
      return json({ error: 'user_exists', message: 'رقم الهاتف مسجّل بالفعل' }, 409);
    }
    console.error('profile insert failed', userError.message);
    return json({ error: 'profile_failed', message: userError.message }, 500);
  }

  await admin
    .from('wallets')
    .upsert({ user_id: userId, balance: 0, currency: 'EGP' }, { onConflict: 'user_id', ignoreDuplicates: true });

  await admin.from('user_roles').upsert(
    roles.map((role) => ({
      user_id: userId,
      role,
      active: role === primaryRole,
      status: 'approved',
    })),
    { onConflict: 'user_id,role' },
  );

  if (roles.includes('captain')) {
    await admin.from('captain_profiles').upsert({ user_id: userId }, { onConflict: 'user_id', ignoreDuplicates: true });
  }
  if (roles.includes('artisan')) {
    await admin.from('artisan_profiles').upsert({ user_id: userId }, { onConflict: 'user_id', ignoreDuplicates: true });
  }
  if (roles.includes('delivery_agent')) {
    await admin.from('delivery_agent_profiles').upsert({ user_id: userId }, { onConflict: 'user_id', ignoreDuplicates: true });
  }

  return json(
    {
      ok: true,
      user: {
        id: userId,
        name,
        phone: phone ?? null,
        email: phone ? null : email,
        role: primaryRole,
        roles,
      },
    },
    201,
  );
});
