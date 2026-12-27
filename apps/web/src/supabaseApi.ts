import { createClient } from '@supabase/supabase-js';
import type { Api } from './api';

export function supabaseApi(url: string, anonKey: string): Api {
  // Uitnodigings- en herstellinks dragen hun type in de URL; lees dit vóór de client de URL opschoont.
  const linkType = new URLSearchParams(window.location.hash.slice(1)).get('type');
  const sb = createClient(url, anonKey);
  const ok = <T>(r: { data: T; error: { message: string } | null }): T => {
    if (r.error) throw new Error(r.error.message);
    return r.data;
  };
  const api: Api = {
    needsPassword: linkType === 'invite' || linkType === 'recovery',
    async session() {
      if (!ok(await sb.auth.getSession()).session) return null;
      const level = ok(await sb.auth.mfa.getAuthenticatorAssuranceLevel())?.currentLevel;
      return { aal: level === 'aal2' ? 'aal2' : 'aal1' };
    },
    async signIn(email, password) {
      const { error } = await sb.auth.signInWithPassword({ email, password });
      if (error) throw new Error('credentials');
    },
    async signOut() { await sb.auth.signOut(); },
    async resetPassword(email) { ok(await sb.auth.resetPasswordForEmail(email, { redirectTo: window.location.origin })); },
    async updatePassword(password) { ok(await sb.auth.updateUser({ password })); api.needsPassword = false; },
    async verifiedFactor() { return ok(await sb.auth.mfa.listFactors())?.totp[0]?.id ?? null; },
    async enrollFactor() {
      // Ruim een eerder afgebroken registratie op.
      const all = ok(await sb.auth.mfa.listFactors())?.all ?? [];
      for (const f of all.filter((x) => x.status === 'unverified')) ok(await sb.auth.mfa.unenroll({ factorId: f.id }));
      const d = ok(await sb.auth.mfa.enroll({ factorType: 'totp' }))!;
      return { factorId: d.id, qr: d.totp.qr_code, secret: d.totp.secret };
    },
    async verifyFactor(factorId, code) {
      const { error } = await sb.auth.mfa.challengeAndVerify({ factorId, code });
      if (error) throw new Error('code');
    },
    async context() { return ok(await sb.rpc('my_context')); },
    async acceptInvitation() { ok(await sb.rpc('accept_invitation')); },
    async setLocale(locale) {
      const user = ok(await sb.auth.getUser()).user;
      if (user) ok(await sb.from('user_profiles').update({ locale }).eq('id', user.id));
    },
    async listMembers(org) { return ok(await sb.rpc('list_members', { p_org: org })) ?? []; },
    async setRoles(member, roles) { ok(await sb.rpc('set_member_roles', { p_member: member, p_roles: roles })); },
    async setStatus(member, status) { ok(await sb.rpc('set_member_status', { p_member: member, p_status: status })); },
    async invite(organization_id, email, display_name, roles) {
      const { data, error } = await sb.functions.invoke('invite-user', { body: { organization_id, email, display_name, roles } });
      if (error || data?.error) throw new Error(data?.error ?? (await error?.context?.json?.().catch(() => null))?.error ?? 'generic');
    },
  };
  return api;
}
