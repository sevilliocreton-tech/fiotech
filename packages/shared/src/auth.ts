import type { Locale, Key } from './i18n';

export const ROLES = ['super_admin', 'hr_manager', 'project_manager', 'supervisor', 'employee'] as const;
export type Role = (typeof ROLES)[number];

export interface Membership {
  organization_id: string; organization_name: string; member_id: string;
  status: 'invited' | 'active'; roles: Role[]; permissions: string[]; mfa_required: boolean;
}
export interface Context { profile: { display_name: string; locale: Locale } | null; memberships: Membership[] }
export interface Session { aal: 'aal1' | 'aal2' }
export type Step = 'login' | 'set_password' | 'no_access' | 'mfa_enroll' | 'mfa_verify' | 'app';

/** Bepaalt welk scherm na het inloggen komt. De database dwingt de rechten zelf ook af. */
export function nextStep(i: { session: Session | null; context: Context | null; needsPassword: boolean; factorId: string | null }): Step {
  if (!i.session) return 'login';
  // Een bestaande tweede factor moet altijd eerst, ook vóór een wachtwoordwijziging.
  if (i.factorId && i.session.aal !== 'aal2') return 'mfa_verify';
  if (i.needsPassword) return 'set_password';
  const m = i.context?.memberships[0];
  if (!m) return 'no_access';
  if (m.mfa_required && i.session.aal !== 'aal2') return 'mfa_enroll';
  return 'app';
}

export type Page = 'dashboard' | 'employees' | 'planning' | 'attendance' | 'leave' | 'payroll' | 'reports' | 'users';
const rules: Record<Page, (m: Membership) => boolean> = {
  dashboard: () => true,
  employees: (m) => has(m, 'employee.read_all') || m.roles.includes('supervisor'),
  planning: () => true,
  attendance: () => true,
  leave: () => true,
  payroll: (m) => has(m, 'payroll.prepare') || has(m, 'payroll.approve'),
  reports: (m) => has(m, 'report.read'),
  users: (m) => has(m, 'users.manage'),
};
const has = (m: Membership, p: string) => m.permissions.includes(p);
export const pagesFor = (m: Membership): Page[] => (Object.keys(rules) as Page[]).filter((p) => rules[p](m));
export const roleKey = (r: Role) => `role_${r}` as Key;
