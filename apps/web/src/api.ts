import type { Context, Locale, Role, Session } from '../../../packages/shared/src';

export interface Member { member_id: string; display_name: string; email: string; status: 'invited' | 'active' | 'blocked'; roles: Role[] }
export interface Api {
  needsPassword: boolean;
  session(): Promise<Session | null>;
  signIn(email: string, password: string): Promise<void>;
  signOut(): Promise<void>;
  resetPassword(email: string): Promise<void>;
  updatePassword(password: string): Promise<void>;
  verifiedFactor(): Promise<string | null>;
  enrollFactor(): Promise<{ factorId: string; qr: string; secret: string }>;
  verifyFactor(factorId: string, code: string): Promise<void>;
  context(): Promise<Context>;
  acceptInvitation(): Promise<void>;
  setLocale(locale: Locale): Promise<void>;
  listMembers(org: string): Promise<Member[]>;
  setRoles(member: string, roles: Role[]): Promise<void>;
  setStatus(member: string, status: 'active' | 'blocked'): Promise<void>;
  invite(org: string, email: string, name: string, roles: Role[]): Promise<void>;
}
