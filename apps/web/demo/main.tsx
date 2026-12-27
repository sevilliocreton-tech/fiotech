// ALLEEN VOOR SCHERMTESTS. Nepgegevens in het geheugen; komt niet in de productiebuild.
import { createRoot } from 'react-dom/client';
import { App } from '../src/App';
import type { Api, Member } from '../src/api';

let signedIn = false, aal: 'aal1' | 'aal2' = 'aal1';
const members: Member[] = [
  { member_id: '1', display_name: 'Demo Directeur', email: 'directeur@example.test', status: 'active', roles: ['super_admin'] },
  { member_id: '2', display_name: 'Demo HR', email: 'hr@example.test', status: 'active', roles: ['hr_manager'] },
  { member_id: '3', display_name: 'Demo Medewerker', email: 'medewerker@example.test', status: 'invited', roles: ['employee'] },
];
const api: Api = {
  needsPassword: false,
  session: async () => (signedIn ? { aal } : null),
  signIn: async (_e, p) => { if (p !== 'demo') throw new Error('credentials'); signedIn = true; },
  signOut: async () => { signedIn = false; aal = 'aal1'; },
  resetPassword: async () => {}, updatePassword: async () => {},
  verifiedFactor: async () => 'f',
  enrollFactor: async () => ({ factorId: 'f', qr: '', secret: 'DEMO' }),
  verifyFactor: async (_f, code) => { if (code !== '123456') throw new Error('code'); aal = 'aal2'; },
  context: async () => ({ profile: { display_name: 'Demo Directeur', locale: 'nl' }, memberships: [{ organization_id: 'o', organization_name: 'Demo-organisatie', member_id: '1', status: 'active', roles: ['super_admin'], permissions: ['users.manage', 'employee.read_all', 'payroll.prepare', 'report.read'], mfa_required: true }] }),
  acceptInvitation: async () => {}, setLocale: async () => {},
  listMembers: async () => [...members],
  setRoles: async (id, roles) => { members.find((m) => m.member_id === id)!.roles = roles; },
  setStatus: async (id, status) => { members.find((m) => m.member_id === id)!.status = status; },
  invite: async (_o, email, display_name, roles) => { members.push({ member_id: String(members.length + 1), display_name, email, status: 'invited', roles }); },
};
createRoot(document.getElementById('root')!).render(<App api={api} />);
