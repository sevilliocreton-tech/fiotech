import { useCallback, useEffect, useState, type FormEvent, type ReactNode } from 'react';
import { translator, errorKey, nextStep, pagesFor, roleKey, ROLES, type Context, type Key, type Locale, type Membership, type Page, type Role, type Step } from '../../../packages/shared/src';
import type { Api, Member } from './api';

type T = (k: Key) => string;

/** Voert een actie uit met bezig-status en vertaalde foutmelding. */
function useAction() {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<Key | null>(null);
  const run = async (fn: () => Promise<void>) => {
    setBusy(true); setError(null);
    try { await fn(); } catch (e) { setError(errorKey(e instanceof Error ? e.message : '')); }
    finally { setBusy(false); }
  };
  return { busy, error, run };
}
const submit = (fn: (f: FormData) => void) => (e: FormEvent<HTMLFormElement>) => { e.preventDefault(); fn(new FormData(e.currentTarget)); };
const Alert = ({ t, error }: { t: T; error: Key | null }) => (error ? <p className="error" role="alert">{t(error)}</p> : null);

export function App({ api }: { api: Api }) {
  const [locale, setLocale] = useState<Locale>('nl');
  const [state, setState] = useState<{ step: Step | 'loading'; context: Context | null; factorId: string | null }>({ step: 'loading', context: null, factorId: null });
  const { error, run } = useAction();
  const t = translator(locale);

  const refresh = useCallback(async () => {
    const session = await api.session();
    let context: Context | null = null, factorId: string | null = null;
    if (session) {
      factorId = await api.verifiedFactor();
      context = await api.context();
      const mfaDone = !factorId || session.aal === 'aal2';
      if (mfaDone && !api.needsPassword && context.memberships.some((m) => m.status === 'invited')) {
        await api.acceptInvitation();
        context = await api.context();
      }
      if (context.profile) setLocale(context.profile.locale);
    }
    setState({ step: nextStep({ session, context, needsPassword: api.needsPassword, factorId }), context, factorId });
  }, [api]);
  useEffect(() => { void run(refresh); }, []);
  useEffect(() => { document.documentElement.lang = locale; }, [locale]);

  const changeLocale = (l: Locale) => { setLocale(l); if (state.context) void run(() => api.setLocale(l)); };
  const signOut = () => run(async () => { await api.signOut(); await refresh(); });
  const language = (
    <select aria-label={t('language')} value={locale} onChange={(e) => changeLocale(e.target.value as Locale)}>
      <option value="nl">Nederlands</option><option value="en">English</option>
    </select>
  );

  if (state.step === 'app') return <Shell api={api} t={t} context={state.context!} language={language} signOut={signOut} />;
  return (
    <main className="center">
      <div className="card narrow">
        <header className="brand"><h1>Fio<span>Tech</span></h1><p>{t('tagline')}</p></header>
        <Alert t={t} error={error} />
        {state.step === 'loading' && !error && <p>{t('loading')}</p>}
        {state.step === 'login' && <Login api={api} t={t} done={refresh} />}
        {state.step === 'set_password' && <SetPassword api={api} t={t} done={refresh} />}
        {(state.step === 'mfa_enroll' || state.step === 'mfa_verify') && <Mfa api={api} t={t} factorId={state.step === 'mfa_verify' ? state.factorId : null} done={refresh} />}
        {state.step === 'no_access' && <p>{t('noAccess')}</p>}
        <footer>{language}{state.step !== 'login' && <button className="link" onClick={signOut}>{t('signOut')}</button>}</footer>
      </div>
    </main>
  );
}

function Login({ api, t, done }: { api: Api; t: T; done: () => Promise<void> }) {
  const { busy, error, run } = useAction();
  const [forgot, setForgot] = useState(false);
  const [sent, setSent] = useState(false);
  return (
    <form onSubmit={submit((f) => run(async () => {
      const email = String(f.get('email'));
      if (forgot) { await api.resetPassword(email); setSent(true); }
      else { await api.signIn(email, String(f.get('password'))); await done(); }
    }))}>
      <label>{t('email')}<input name="email" type="email" autoComplete="username" required /></label>
      {!forgot && <label>{t('password')}<input name="password" type="password" autoComplete="current-password" required /></label>}
      <Alert t={t} error={error} />
      {sent && <p role="status">{t('resetSent')}</p>}
      <button disabled={busy}>{forgot ? t('confirm') : t('signIn')}</button>
      <button type="button" className="link" onClick={() => { setForgot(!forgot); setSent(false); }}>{forgot ? t('back') : t('forgot')}</button>
    </form>
  );
}

function SetPassword({ api, t, done }: { api: Api; t: T; done: () => Promise<void> }) {
  const { busy, error, run } = useAction();
  return (
    <form onSubmit={submit((f) => run(async () => { await api.updatePassword(String(f.get('password'))); await done(); }))}>
      <h2>{t('setPassword')}</h2>
      <label>{t('newPassword')}<input name="password" type="password" minLength={12} autoComplete="new-password" required /></label>
      <Alert t={t} error={error} />
      <button disabled={busy}>{t('save')}</button>
    </form>
  );
}

function Mfa({ api, t, factorId, done }: { api: Api; t: T; factorId: string | null; done: () => Promise<void> }) {
  const { busy, error, run } = useAction();
  const [enrol, setEnrol] = useState<{ factorId: string; qr: string; secret: string } | null>(null);
  useEffect(() => { if (!factorId) void run(async () => setEnrol(await api.enrollFactor())); }, [factorId]);
  const id = factorId ?? enrol?.factorId;
  return (
    <form onSubmit={submit((f) => run(async () => { await api.verifyFactor(id!, String(f.get('code'))); await done(); }))}>
      <h2>{t('mfaTitle')}</h2>
      <p>{t(factorId ? 'mfaVerify' : 'mfaEnroll')}</p>
      {enrol && <><img className="qr" src={enrol.qr} alt="QR" /><p className="muted">{t('mfaSecret')}: <code>{enrol.secret}</code></p></>}
      <label>{t('code')}<input name="code" inputMode="numeric" pattern="[0-9]{6}" maxLength={6} autoComplete="one-time-code" required /></label>
      <Alert t={t} error={error} />
      <button disabled={busy || !id}>{t('confirm')}</button>
    </form>
  );
}

function Shell({ api, t, context, language, signOut }: { api: Api; t: T; context: Context; language: ReactNode; signOut: () => void }) {
  const m: Membership = context.memberships[0]!;
  const [page, setPage] = useState<Page>('dashboard');
  return (
    <div className="shell">
      <nav>
        <h1>Fio<span>Tech</span></h1>
        {pagesFor(m).map((p) => <button key={p} aria-current={p === page ? 'page' : undefined} onClick={() => setPage(p)}>{t(p)}</button>)}
      </nav>
      <div className="content">
        <header className="top"><strong>{m.organization_name}</strong><span className="spacer" />{language}<button className="link" onClick={signOut}>{t('signOut')}</button></header>
        <main>
          <h2>{t(page)}</h2>
          {page === 'dashboard' && <section className="card"><p>{t('welcome')}, {context.profile?.display_name}</p><p className="muted">{t('yourRoles')}: {m.roles.map((r) => t(roleKey(r))).join(', ')}</p></section>}
          {page === 'users' && <Users api={api} t={t} org={m.organization_id} />}
          {page !== 'dashboard' && page !== 'users' && <section className="card"><p className="muted">{t('soon')}</p></section>}
        </main>
      </div>
    </div>
  );
}

const RoleBoxes = ({ t, selected }: { t: T; selected: Role[] }) => (
  <fieldset><legend>{t('roles')}</legend>{ROLES.map((r) => <label key={r} className="check"><input type="checkbox" name="roles" value={r} defaultChecked={selected.includes(r)} />{t(roleKey(r))}</label>)}</fieldset>
);

function Users({ api, t, org }: { api: Api; t: T; org: string }) {
  const { busy, error, run } = useAction();
  const [members, setMembers] = useState<Member[] | null>(null);
  const [editing, setEditing] = useState<Member | 'new' | null>(null);
  const load = async () => setMembers(await api.listMembers(org));
  useEffect(() => { void run(load); }, [org]);
  const done = async () => { setEditing(null); await load(); };
  return (
    <>
      <Alert t={t} error={error} />
      {editing === null && <button onClick={() => setEditing('new')}>{t('invite')}</button>}
      {editing !== null && (
        <form className="card" key={editing === 'new' ? 'new' : editing.member_id} onSubmit={submit((f) => run(async () => {
          const roles = f.getAll('roles') as Role[];
          if (!roles.length) throw new Error('role_required');
          if (editing === 'new') await api.invite(org, String(f.get('email')), String(f.get('name')), roles);
          else await api.setRoles(editing.member_id, roles);
          await done();
        }))}>
          {editing === 'new'
            ? <><h3>{t('invite')}</h3><label>{t('name')}<input name="name" required /></label><label>{t('email')}<input name="email" type="email" required /></label></>
            : <h3>{editing.display_name}</h3>}
          <RoleBoxes t={t} selected={editing === 'new' ? ['employee'] : editing.roles} />
          <div className="row"><button disabled={busy}>{t(editing === 'new' ? 'sendInvite' : 'save')}</button><button type="button" className="link" onClick={() => setEditing(null)}>{t('cancel')}</button></div>
        </form>
      )}
      {!members ? <p>{t('loading')}</p> : (
        <div className="card scroll">
          <table>
            <thead><tr><th>{t('name')}</th><th>{t('roles')}</th><th>{t('status')}</th><th /></tr></thead>
            <tbody>{members.map((x) => (
              <tr key={x.member_id}>
                <td>{x.display_name}<br /><span className="muted">{x.email}</span></td>
                <td>{x.roles.map((r) => t(roleKey(r))).join(', ')}</td>
                <td><span className={`badge ${x.status}`}>{t(x.status)}</span></td>
                <td><div className="row">
                  <button className="link" onClick={() => setEditing(x)}>{t('edit')}</button>
                  {x.status !== 'invited' && <button className="link" disabled={busy} onClick={() => {
                    if (x.status === 'blocked' || window.confirm(t('confirmBlock'))) void run(async () => { await api.setStatus(x.member_id, x.status === 'blocked' ? 'active' : 'blocked'); await load(); });
                  }}>{t(x.status === 'blocked' ? 'unblock' : 'block')}</button>}
                </div></td>
              </tr>))}</tbody>
          </table>
        </div>
      )}
    </>
  );
}
