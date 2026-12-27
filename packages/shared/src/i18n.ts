const nl = {
  appName: 'FioTech', tagline: 'Slim personeelsbeheer',
  email: 'E-mailadres', password: 'Wachtwoord', newPassword: 'Nieuw wachtwoord (minimaal 12 tekens)',
  signIn: 'Inloggen', signOut: 'Uitloggen', forgot: 'Wachtwoord vergeten?', resetSent: 'Als dit adres bekend is, ontvangt u een e-mail.',
  save: 'Opslaan', cancel: 'Annuleren', loading: 'Bezig met laden…', back: 'Terug',
  setPassword: 'Kies uw wachtwoord', mfaTitle: 'Tweestapsverificatie', mfaEnroll: 'Scan de QR-code met een authenticator-app en vul de 6-cijferige code in.',
  mfaVerify: 'Vul de 6-cijferige code uit uw authenticator-app in.', mfaSecret: 'Handmatige code', code: 'Code', confirm: 'Bevestigen',
  noAccess: 'Uw account heeft geen actieve toegang. Neem contact op met uw beheerder.',
  dashboard: 'Dashboard', employees: 'Medewerkers', planning: 'Planning', attendance: 'Aanwezigheid', leave: 'Verlof', payroll: 'Loon', reports: 'Rapportages', users: 'Gebruikers',
  welcome: 'Welkom', soon: 'Deze module wordt later gebouwd.', yourRoles: 'Uw rollen', organization: 'Organisatie', language: 'Taal',
  invite: 'Gebruiker uitnodigen', name: 'Naam', roles: 'Rollen', status: 'Status', edit: 'Wijzigen', block: 'Blokkeren', unblock: 'Deblokkeren',
  confirmBlock: 'Deze gebruiker blokkeren?', invited: 'Uitgenodigd', active: 'Actief', blocked: 'Geblokkeerd', sendInvite: 'Uitnodiging versturen',
  role_super_admin: 'Directeur', role_hr_manager: 'HR Manager', role_project_manager: 'Projectmanager', role_supervisor: 'Supervisor', role_employee: 'Medewerker',
  err_credentials: 'E-mailadres of wachtwoord is onjuist.', err_code: 'De code is onjuist of verlopen.', err_last_director: 'Er moet altijd minstens één actieve directeur zijn.',
  err_role_required: 'Kies minstens één rol.', err_forbidden: 'U heeft hiervoor geen rechten.', err_user_exists: 'Dit e-mailadres heeft al een account.', err_generic: 'Er ging iets mis. Probeer het opnieuw.',
};
export type Key = keyof typeof nl;
const en: Record<Key, string> = {
  appName: 'FioTech', tagline: 'Smart Workforce Management',
  email: 'Email address', password: 'Password', newPassword: 'New password (at least 12 characters)',
  signIn: 'Sign in', signOut: 'Sign out', forgot: 'Forgot password?', resetSent: 'If this address is known, you will receive an email.',
  save: 'Save', cancel: 'Cancel', loading: 'Loading…', back: 'Back',
  setPassword: 'Choose your password', mfaTitle: 'Two-step verification', mfaEnroll: 'Scan the QR code with an authenticator app and enter the 6-digit code.',
  mfaVerify: 'Enter the 6-digit code from your authenticator app.', mfaSecret: 'Manual code', code: 'Code', confirm: 'Confirm',
  noAccess: 'Your account has no active access. Please contact your administrator.',
  dashboard: 'Dashboard', employees: 'Employees', planning: 'Scheduling', attendance: 'Attendance', leave: 'Leave', payroll: 'Payroll', reports: 'Reports', users: 'Users',
  welcome: 'Welcome', soon: 'This module will be built later.', yourRoles: 'Your roles', organization: 'Organization', language: 'Language',
  invite: 'Invite user', name: 'Name', roles: 'Roles', status: 'Status', edit: 'Edit', block: 'Block', unblock: 'Unblock',
  confirmBlock: 'Block this user?', invited: 'Invited', active: 'Active', blocked: 'Blocked', sendInvite: 'Send invitation',
  role_super_admin: 'Director', role_hr_manager: 'HR Manager', role_project_manager: 'Project Manager', role_supervisor: 'Supervisor', role_employee: 'Employee',
  err_credentials: 'Email address or password is incorrect.', err_code: 'The code is incorrect or expired.', err_last_director: 'There must always be at least one active director.',
  err_role_required: 'Choose at least one role.', err_forbidden: 'You do not have permission for this.', err_user_exists: 'This email address already has an account.', err_generic: 'Something went wrong. Please try again.',
};
export type Locale = 'nl' | 'en';
export const dictionaries: Record<Locale, Record<Key, string>> = { nl, en };
export const translator = (locale: Locale) => (key: Key) => dictionaries[locale][key];
export const errorKey = (message: string): Key => {
  const known = ['credentials', 'code', 'last_director', 'role_required', 'forbidden', 'user_exists'] as const;
  const hit = known.find((k) => message.includes(k));
  return hit ? (`err_${hit}` as Key) : 'err_generic';
};
