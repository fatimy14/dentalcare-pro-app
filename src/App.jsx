import { LanguagePicker, t } from './i18n.jsx';
import { LegalLinks } from './legal.jsx';
import { InstallButton } from './install.jsx';
import { useCallback, useEffect, useState, useRef } from 'react';
import { supabase } from './supabase';
import { check, Form } from './ui.jsx';
import { Appointments, Billing, DentalChart, Patients, Reports, Settings as SettingsPage, Staff, TreatmentPlans } from './modules.jsx';
import { MedicalRecords } from './emr.jsx';
import { Inventory, Laboratory, Pharmacy } from './clinic.jsx';
import { Insurance } from './insurance.jsx';
import { Notifications } from './notices.jsx';
import { Branches } from './branches.jsx';
import { PortalHome, PortalStaff } from './portal.jsx';
import { PatientFiles } from './files.jsx';
import { DeleteAccount } from './delete.jsx';
import { ding } from './chat.jsx';
import { MfaChallenge } from './mfa.jsx';
import { SuperAdmin } from './platform.jsx';
import { Logo, Profile, Subscription, subscriptionState } from './account.jsx';
import { GettingStarted, PageHelp } from './help.jsx';
import {
  Activity, Bell, Building2, MessageCircle, Paperclip, Crown, CalendarDays, ChevronDown, ClipboardList, FileText, HeartPulse, FlaskConical, Package, Pill, Umbrella,
  LayoutDashboard, LogOut, Menu, Settings, ShieldCheck, ArrowLeft, CreditCard, UserRound, Users, Wallet, X
} from 'lucide-react';

const sections = [
  { name: 'Overview', icon: LayoutDashboard, description: 'Your clinic modules' },
  { name: 'Notifications', icon: Bell, description: 'Work waiting for you and stock alerts', perm: 'emr.notify', page: Notifications },
  { name: 'Patients', icon: Users, description: 'Patient records and contact information', perm: 'patients.view', page: Patients },
  { name: 'Appointments', icon: CalendarDays, description: 'Appointment scheduling and visits', perm: 'appointments.manage', page: Appointments },
  { name: 'Patient Portal', icon: MessageCircle, description: 'Patient access, requests and messages', perm: 'patients.edit', page: PortalStaff },
  { name: 'Medical Records', icon: HeartPulse, description: 'History, vital signs and consultations', perm: 'emr.read', page: MedicalRecords },
  { name: 'Patient Files', icon: Paperclip, description: 'X-rays, photos and reports', perm: 'emr.files', page: PatientFiles },
  { name: 'Dental Chart', icon: Activity, description: 'Tooth-by-tooth clinical charting', perm: 'dental.manage', page: DentalChart },
  { name: 'Treatment Plans', icon: ClipboardList, description: 'Proposed and ongoing treatments', perm: 'treatment.manage', page: TreatmentPlans },
  { name: 'Pharmacy', icon: Pill, description: 'Prescriptions and medicine stock', perm: 'emr.rx_read', page: Pharmacy },
  { name: 'Laboratory', icon: FlaskConical, description: 'Test requests and results', perm: 'emr.lab_read', page: Laboratory },
  { name: 'Inventory', icon: Package, description: 'Supplies and equipment', perm: 'emr.stock_read', page: Inventory },
  { name: 'Billing', icon: Wallet, description: 'Invoices and payments', perm: 'billing.manage', page: Billing },
  { name: 'Insurance', icon: Umbrella, description: 'Insurers, policies and claims', perm: 'emr.insurance_read', page: Insurance },
  { name: 'Branches', icon: Building2, description: 'Branches, their staff and patients', perm: 'emr.branch_read', page: Branches },
  { name: 'Staff & Invitations', icon: ShieldCheck, description: 'Clinic team and access', perm: 'staff.manage', page: Staff },
  { name: 'Reports', icon: FileText, description: 'Activity and revenue summaries', perm: 'reports.view', page: Reports },
  { name: 'Settings', icon: Settings, description: 'Clinic profile', perm: 'settings.manage', page: SettingsPage },
  { name: 'Super Admin', icon: Crown, description: 'All clinics and their subscriptions', perm: 'emr.platform', page: SuperAdmin },
  { name: 'Subscription', icon: CreditCard, description: 'Your free trial and plan', page: Subscription },
  { name: 'My Profile', icon: UserRound, description: 'Your name, phone and password', page: Profile },
];

function fromHash() {
  try { const n = decodeURIComponent(location.hash.replace(/^#\//, '')); return sections.some(s => s.name === n) ? n : 'Overview'; }
  catch { return 'Overview'; }
}

function AuthScreen() {
  const [mode, setMode] = useState('signin');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState('');

  async function submit(e) {
    e.preventDefault();
    setMessage('');
    setBusy(true);
    const result = mode === 'signin'
      ? await supabase.auth.signInWithPassword({ email, password })
      : await supabase.auth.signUp({ email, password, options: { emailRedirectTo: location.origin + location.pathname } });
    setBusy(false);
    if (result.error) setMessage(result.error.message);
    else if (mode === 'signup') setMessage('Account request submitted. Check your email if email confirmation is enabled.');
  }

  async function forgot() {
    if (!email) { setMessage('Enter your email address first.'); return; }
    const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo: location.origin + location.pathname });
    setMessage(error ? error.message : 'If that email is registered, a reset link has been sent.');
  }

  return <main className="auth-wrap">
    <section className="auth-card">
      <Logo size={60} />
      <p className="eyebrow">{t('CLINIC MANAGEMENT')}</p>
      <h1>DentalCare Pro</h1>
      <p className="muted">{t('Clinic Manager for dental clinics and dental hospitals.')}</p>
      <div className="tabs">
        <button className={mode === 'signin' ? 'tab active' : 'tab'} onClick={() => {setMode('signin'); setMessage('');}}>{t('Sign in')}</button>
        <button className={mode === 'signup' ? 'tab active' : 'tab'} onClick={() => {setMode('signup'); setMessage('');}}>{t('Create account')}</button>
      </div>
      <form onSubmit={submit}>
        <label>{t('Email address')}</label>
        <input type="email" value={email} onChange={e => setEmail(e.target.value)} placeholder="you@clinic.com" required autoComplete="email" />
        <label>{t('Password')}</label>
        <input type="password" value={password} onChange={e => setPassword(e.target.value)} placeholder={t('Enter your password')} required minLength={mode === 'signin' ? 8 : 12} autoComplete={mode === 'signin' ? 'current-password' : 'new-password'} />
        <button className="primary full" disabled={busy}>{t(busy ? 'Please wait…' : mode === 'signin' ? 'Sign in securely' : 'Create account')}</button>
      </form>
      {mode === 'signup' && <p className="fine">{t('By creating an account you agree to the Terms of Use and Privacy Policy.')}</p>}
      <button type="button" className="textlink" onClick={forgot}>{t('Forgot password?')}</button>
      {message && <p className="notice" role="status">{t(message)}</p>}
      <p className="fine">{t('Access is controlled by your clinic account permissions.')}</p>
      <InstallButton />
      <LanguagePicker />
      <LegalLinks />
    </section>
  </main>;
}

function TrialBanner({ org, open }) {
  const sub = subscriptionState(org);
  if (sub.ok && !sub.trial) return null;
  return <button type="button" className={sub.ok ? 'banner' : 'banner expired'} onClick={open}>
    {sub.ok ? t('Free trial: {n} days left. See plans →', { n: sub.days }) : t('Your plan has ended. Records are read-only. Subscribe →')}
  </button>;
}

// Starter does not include these. The database enforces the same rule (plans-limit.sql).
const clinicOnly = ['Treatment Plans', 'Billing', 'Staff & Invitations', 'Reports'];

function Dashboard({ session, org, perms, plan, emr, refresh }) {
  const [active, setSection] = useState(() => fromHash());
  useEffect(() => {
    const onPop = () => { setSection(fromHash()); setMobileOpen(false); };
    addEventListener('popstate', onPop);
    return () => removeEventListener('popstate', onPop);
  }, []);
  function setActive(name) {
    if (name === active) return;
    history.pushState({ inApp: true }, '', `#/${encodeURIComponent(name)}`);
    setSection(name); scrollTo(0, 0);
  }
  function goBack() {
    if (history.state?.inApp) history.back();
    else { history.replaceState(null, '', location.pathname); setSection('Overview'); }
  }
  const [mobileOpen, setMobileOpen] = useState(false);
  const [unread, setUnread] = useState(0);
  const countUnread = useCallback(async () => {
    if (!emr.notify) return;
    const [n, r] = await Promise.all(['dcp_notifications', 'dcp_notification_reads'].map(x => supabase.from(x).select('*').eq('org_id', org.id).order('created_at', { ascending: false }).limit(1000)));
    const seen = new Set((r.data || []).map(x => x.notification_id));
    setUnread((n.data || []).filter(x => !seen.has(x.id)).length);
  }, [emr.notify, org.id]);
  const [waiting, setWaiting] = useState(0);
  const seen = useRef(null);
  const countWaiting = useCallback(async () => {
    if (!perms.includes('patients.edit')) return;
    const [m, q] = await Promise.all([supabase.from('portal_messages').select('patient_id,from_patient,seq').eq('org_id', org.id).order('seq', { ascending: false }).limit(1000),
      supabase.from('portal_requests').select('id').eq('org_id', org.id).eq('status', 'pending')]);
    // alert for a message that arrived since the last look, on whatever page the person is
    const newest = Math.max(0, ...(m.data || []).filter(x => x.from_patient).map(x => x.seq));
    if (seen.current !== null && newest > seen.current && !document.querySelector('.chat')) ding();
    if (!m.error) seen.current = newest;
    const last = {};
    (m.data || []).forEach(x => { last[x.patient_id] ??= x.from_patient; });
    setWaiting(Object.values(last).filter(Boolean).length + (q.data || []).length);
  }, [perms, org.id]);
  useEffect(() => { countUnread(); countWaiting(); }, [countUnread, countWaiting, active]);
  useEffect(() => { const id = setInterval(countWaiting, 5000); return () => clearInterval(id); }, [countWaiting]);
  const [signingOut, setSigningOut] = useState(false);
  const can = p => p.startsWith('emr.') ? !!emr[p.slice(4)] : perms.includes(p);
  const allowed = sections.filter(s => !s.perm || can(s.perm));
  const selected = allowed.find(s => s.name === active) || allowed[0];
  const sub = subscriptionState(org);
  const basic = plan === 'starter' && sub.ok && !sub.trial;
  const locked = name => basic && clinicOnly.includes(name);
  const pageCan = locked(selected.name) ? p => can(p) && !['treatment.manage', 'billing.manage'].includes(p) : can;

  async function signOut() {
    setSigningOut(true);
    await supabase.auth.signOut();
    setSigningOut(false);
  }

  const nav = <><div className="side-brand"><Logo size={38} /><div><strong>DentalCare Pro</strong><small>{org.name}</small></div></div>
    <div className="nav-label">{t('WORKSPACE')}</div>
    {allowed.map(item => <button key={item.name} className={`nav-item ${active === item.name ? 'selected' : ''}`} onClick={() => {setActive(item.name); setMobileOpen(false);}}><item.icon size={18}/><span>{t(item.name)}{locked(item.name) && ' 🔒'}{item.name === 'Notifications' && unread > 0 && ` (${unread})`}{item.name === 'Patient Portal' && waiting > 0 && ` (${waiting})`}</span></button>)}
    <div className="side-bottom"><div className="secure"><ShieldCheck size={16}/><span>{t('Secure workspace')}</span></div><button className="nav-item" onClick={signOut} disabled={signingOut}><LogOut size={18}/><span>{t(signingOut ? 'Signing out…' : 'Sign out')}</span></button></div>
  </>;

  return <div className="app-shell">
    <aside className="sidebar">{nav}</aside>
    {mobileOpen && <div className="mobile-drawer"><button className="close-drawer" onClick={() => setMobileOpen(false)}><X/></button>{nav}</div>}
    <main className="main-area">
      <header className="topbar"><button className="menu-btn" onClick={() => setMobileOpen(true)}><Menu/></button><div className="crumb">{t('Clinic workspace')} <span>/</span> {t(selected.name)}</div><button type="button" className="user-chip" aria-label="My profile" onClick={() => setActive('My Profile')}><div className="avatar">{(session.user.email || 'U')[0].toUpperCase()}</div><span>{session.user.email}</span><ChevronDown size={15}/></button></header>
      <div className="page">
        {selected.name !== 'Overview' && <button type="button" className="back" onClick={goBack}><ArrowLeft size={18}/> {t('Back')}</button>}
        <TrialBanner org={org} open={() => setActive('Subscription')} />
        <div className="page-heading"><div><p className="eyebrow">DENTALCARE PRO</p><h1>{t(selected.name)}</h1><p className="muted">{t(selected.description)}</p></div></div>
        <PageHelp key={`help-${selected.name}`} name={selected.name} />
        {selected.name === 'Overview' ? <>
          <InstallButton />
          <GettingStarted allowed={allowed} open={setActive} />
          <div className="welcome"><div><p className="eyebrow light">{t('WELCOME TO YOUR WORKSPACE')}</p><h2>{t('Your clinic, in one place.')}</h2><p>{t('Manage your daily clinic workflow from a single workspace.')}</p></div><div className="welcome-icon"><Activity size={44}/></div></div>
          <div className="section-title">{t('Clinic modules')}</div>
          <div className="module-grid">{allowed.slice(1).map(item => <button className="module-card" key={item.name} onClick={() => setActive(item.name)}><div className="module-icon"><item.icon size={20}/></div><strong>{t(item.name)}{locked(item.name) && ' 🔒'}</strong><p>{t(item.description)}</p><span>{t('Open module →')}</span></button>)}</div>
        </> : <>
          {locked(selected.name) && <button type="button" className="banner" onClick={() => setActive('Subscription')}>{t('This is part of the Clinic plan. Upgrade to use it →')}</button>}
          {!(locked(selected.name) && selected.name === 'Reports') && <selected.page key={selected.name} org={org} can={pageCan} basic={basic} user={session.user} emr={emr} refresh={refresh} onRead={selected.name === 'Patient Portal' ? countWaiting : countUnread} />}
        </>}
      </div>
      <footer>© {new Date().getFullYear()} DentalCare Pro <span>•</span> {t('Patient privacy comes first')}<LegalLinks /></footer>
    </main>
  </div>;
}

// Staff invitations and patient portal invitations arrive as links; keep the token until the person has signed in.
const keep = param => {
  const key = `dcp.${param}`;
  let link = new URLSearchParams(location.search).get(param);
  const store = {
    get: () => { try { return link || localStorage.getItem(key); } catch { return link; } },
    set: v => { if (!v) link = null; try { v ? localStorage.setItem(key, v) : localStorage.removeItem(key); } catch { /* private mode */ } },
  };
  if (link) store.set(link);
  return store;
};
const invite = keep('invite'), portal = keep('portal');

function Workspace({ session }) {
  const [state, setState] = useState({ loading: true });
  const load = useCallback(async () => {
    try {
      let notice = '';
      for (const [link, fn] of [[invite, 'accept_invitation'], [portal, 'portal_accept']]) {
        const token = link.get();
        if (!token) continue;
        const r = await supabase.rpc(fn, { p_token: token });
        if (r.error) notice = 'The invitation could not be used. Check you signed in with the invited email.';
        link.set(null);
      }
      const orgs = check(await supabase.from('organizations').select('*').order('created_at', { ascending: false }).limit(1));
      const org = orgs[0];
      const perms = org ? check(await supabase.rpc('my_perms', { o: org.id })) : [];
      // Hidden until the medical records migration has been applied to the database.
      const emr = (org && (await supabase.rpc('dcp_access', { p_org: org.id })).data) || {};
      if (org && (await supabase.rpc('file_can', { p_org: org.id })).data === true) emr.files = true;
      if (org && (await supabase.rpc('is_platform_admin')).data === true) emr.platform = true;
      let plan = '';
      if (org?.plan_id) plan = check(await supabase.from('plans').select('code').eq('id', org.plan_id))[0]?.code || '';
      // Someone who belongs to no clinic may be a patient.
      const records = org ? [] : (await supabase.rpc('portal_home')).data || [];
      setState({ org, perms, plan, emr, notice, records });
    } catch (e) { setState({ error: e.message }); }
  }, []);
  useEffect(() => { load(); }, [load]);

  if (state.loading) return <div className="loading">{t('Loading your clinic…')}</div>;
  if (state.error) return <main className="auth-wrap"><div className="card"><p className="notice">{t(state.error)}</p><button className="primary full" onClick={load}>{t('Try again')}</button></div></main>;
  if (!state.org && state.records.length) return <PortalHome records={state.records} reload={load} />;
  if (!state.org) return <main className="auth-wrap"><div>
    {state.notice && <p className="notice">{t(state.notice)}</p>}
    <Form title="Create your clinic" button="Create clinic" fields={[['name', 'Clinic name'],
      ['type', 'Type', 'select', [['dental', 'Dental clinic'], ['hospital', 'Dental hospital']]]]}
      onSave={async v => { check(await supabase.rpc('create_organization', { p_name: v.name, p_type: v.type })); await load(); }} />
    <button className="textlink" onClick={() => supabase.auth.signOut()}>{t('Sign out')}</button><LanguagePicker /><DeleteAccount /></div></main>;
  return <Dashboard session={session} org={state.org} perms={state.perms} plan={state.plan} emr={state.emr} refresh={load} />;
}

export default function App() {
  const [session, setSession] = useState(null);
  const [loading, setLoading] = useState(true);
  const [recovering, setRecovering] = useState(false);
  // 'ask' when this account has an authenticator and this session has not used it yet
  const [mfa, setMfa] = useState('checking');
  const userId = session?.user.id;
  const checkMfa = useCallback(async () => {
    if (!userId) return setMfa('checking');
    const r = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
    setMfa(r.data?.nextLevel === 'aal2' && r.data.currentLevel !== 'aal2' ? 'ask' : 'ok');
  }, [userId]);
  useEffect(() => { checkMfa(); }, [checkMfa]);

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => { setSession(data.session); setLoading(false); });
    const { data: listener } = supabase.auth.onAuthStateChange((event, next) => {
      if (event === 'PASSWORD_RECOVERY') setRecovering(true);
      if (event === 'SIGNED_OUT') setRecovering(false);
      setSession(next);
    });
    return () => listener.subscription.unsubscribe();
  }, []);

  if (loading) return <div className="loading">{t('Loading DentalCare Pro…')}</div>;
  if (!session) return <AuthScreen />;
  if (recovering) return <main className="auth-wrap"><Form title="Set a new password" fields={[['password', 'New password (12 or more characters)', 'password']]}
    onSave={async v => {
      if (!v.password || v.password.length < 12) throw new Error('Use at least 12 characters.');
      check(await supabase.auth.updateUser({ password: v.password })); setRecovering(false);
    }} /></main>;
  if (mfa === 'checking') return <div className="loading">{t('Loading DentalCare Pro…')}</div>;
  if (mfa === 'ask') return <MfaChallenge done={checkMfa} />;
  // key: a different user always starts with a fresh workspace
  return <Workspace key={session.user.id} session={session} />;
}
