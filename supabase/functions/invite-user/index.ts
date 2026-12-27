// Supabase Edge Function (Deno). De geheime sleutel blijft uitsluitend hier.
// Zet 'Verify JWT' UIT: de functie controleert de ingelogde gebruiker zelf via my_context().
import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': Deno.env.get('APP_URL') ?? '',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};
const reply = (status: number, body: unknown) => new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
const ROLES = ['super_admin', 'hr_manager', 'project_manager', 'supervisor', 'employee'];

// Nieuwe Supabase-sleutels (sb_publishable_ / sb_secret_), met de oude als terugval.
const key = (modern: string, legacy: string): string => {
  const json = Deno.env.get(modern);
  return (json ? JSON.parse(json)['default'] : undefined) ?? Deno.env.get(legacy)!;
};

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return reply(405, { error: 'generic' });
  const url = Deno.env.get('SUPABASE_URL')!;
  // Client namens de aanroeper: RLS en rechtencontroles blijven gelden.
  const caller = createClient(url, key('SUPABASE_PUBLISHABLE_KEYS', 'SUPABASE_ANON_KEY'), { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } } });
  const body = await req.json().catch(() => null);
  const { organization_id, email, display_name, roles } = body ?? {};
  if (typeof organization_id !== 'string' || typeof email !== 'string' || typeof display_name !== 'string' ||
      !Array.isArray(roles) || !roles.length || !roles.every((r) => ROLES.includes(r))) return reply(400, { error: 'generic' });

  // Eerst rechten controleren, pas daarna iets versturen.
  const { data: ctx } = await caller.rpc('my_context');
  const m = ctx?.memberships?.find((x: { organization_id: string }) => x.organization_id === organization_id);
  if (!m?.permissions.includes('users.manage') || (roles.includes('super_admin') && !m.roles.includes('super_admin')))
    return reply(403, { error: 'forbidden' });

  const admin = createClient(url, key('SUPABASE_SECRET_KEYS', 'SUPABASE_SERVICE_ROLE_KEY'));
  const invited = await admin.auth.admin.inviteUserByEmail(email, { data: { display_name }, redirectTo: Deno.env.get('APP_URL') });
  if (invited.error) return reply(400, { error: invited.error.code === 'email_exists' ? 'user_exists' : 'generic' });

  const added = await caller.rpc('add_member', { p_org: organization_id, p_user: invited.data.user.id, p_roles: roles });
  if (added.error) {
    await admin.auth.admin.deleteUser(invited.data.user.id);  // geen account zonder lidmaatschap achterlaten
    return reply(400, { error: 'generic' });
  }
  return reply(200, { ok: true });
});
