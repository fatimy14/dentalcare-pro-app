import { MfaSettings } from './mfa.jsx';
import { DeleteAccount } from './delete.jsx';
import { useEffect, useState } from 'react';
import { LanguagePicker, locale, t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form, money } from './ui.jsx';

export function Logo({ size = 48 }) {
  return <svg className="logo" width={size} height={size} viewBox="0 0 64 64" role="img" aria-label="DentalCare Pro logo">
    <rect width="64" height="64" rx="16" fill="#0f766e" />
    <path fill="#fff" d="M22 13c4 0 6 2.500 10 2.500S38 13 42 13c7 0 11 5.500 11 13 0 6-3 9-4 14-1 6-2 12-6 12-5 0-3-14-11-14s-6 14-11 14c-4 0-5-6-6-12-1-5-4-8-4-14 0-7.500 4-13 11-13z" />
    <path fill="#0f766e" d="M29 21h6v5h5v6h-5v5h-6v-5h-5v-6h5z" />
  </svg>;
}

// Business WhatsApp number shown to clinics that want to subscribe.
const SALES_WHATSAPP = '2347014090661';

// Google Play does not allow selling a subscription inside the Android app outside its own billing,
// so there the page only shows the plan's status.
const inAndroidApp = (() => {
  try {
    if (document.referrer.startsWith('android-app://')) sessionStorage.setItem('dcp.android', '1');
    return sessionStorage.getItem('dcp.android') === '1';
  } catch { return false; }
})();

export function subscriptionState(org) {
  const trial = org.subscription_status === 'trialing';
  const end = trial ? org.trial_ends_at : org.current_period_end;
  const ms = end ? new Date(end) - Date.now() : null;
  const ok = (trial && ms > 0) || (org.subscription_status === 'active' && (ms === null || ms > 0));
  return { trial, ok, end, days: ms > 0 ? Math.ceil(ms / 86400000) : 0 };
}

export function Subscription({ org }) {
  const [plans, setPlans] = useState(null);
  const [error, setError] = useState('');
  useEffect(() => {
    supabase.from('plans').select('*').order('price_monthly').then(r => { setPlans(r.data || []); setError(r.error?.message || ''); });
  }, []);
  const [currency, setCurrency] = useState(org.currency === 'NGN' ? 'NGN' : 'USD');
  const [period, setPeriod] = useState('monthly');
  const yearly = period === 'yearly';
  const price = p => currency === 'NGN'
    ? (yearly ? p.price_annual : p.price_monthly)
    : (yearly ? p.price_annual_usd : p.price_monthly_usd);
  const toggle = (label, value, set, options) => <div className="tabs" role="group" aria-label={label}>
    {options.map(([v, text]) => <button type="button" key={v} aria-pressed={value === v} className={value === v ? 'tab active' : 'tab'} onClick={() => set(v)}>{t(text)}</button>)}
  </div>;
  const sub = subscriptionState(org);
  const date = sub.end ? new Date(sub.end).toLocaleDateString(locale, { dateStyle: 'long' }) : '';
  return <>
    <div className="card"><h2>{t(sub.ok ? (sub.trial ? 'Free trial' : 'Active plan') : 'Plan ended')}</h2>
      <p>{sub.ok ? (sub.trial ? t('{n} days left. Ends {date}.', { n: sub.days, date }) : date ? t('Active until {date}.', { date }) : t('Active.')) : t(inAndroidApp ? 'You can still view your records.' : 'You can still view your records. Subscribe to add or change them.')}</p>
      <small className="muted">{t(inAndroidApp ? 'Clinic ID' : 'Clinic ID (send this when you pay)')}</small><p className="link">{org.id}</p></div>
    {!inAndroidApp && <>
    {error && <p className="notice">{error}</p>}
    {plans === null && <p className="muted">{t('Loading plans…')}</p>}
    {toggle('Billing period', period, setPeriod, [['monthly', 'Monthly'], ['yearly', 'Yearly']])}
    {toggle('Currency', currency, setCurrency, [['NGN', 'Naira (₦)'], ['USD', 'Dollar ($)']])}
    <div className="stats">{(plans || []).map(p => <div className="card" key={p.id}>
      <h2>{p.name}{p.id === org.plan_id ? ' ✓' : ''}</h2>
      <strong>{price(p) == null ? t('Contact us') : money(price(p), currency)}</strong><small> {t(yearly ? 'per year' : 'per month')}</small>
      {yearly && price(p) != null && <small className="save">{t('Save {a} a year', { a: money((currency === 'NGN' ? p.price_monthly : p.price_monthly_usd) * 12 - price(p), currency) })}</small>}
      <ul>{p.features.map(f => <li key={f}>{t(f)}</li>)}</ul></div>)}</div>
    <p className="muted">{t('To subscribe, contact the DentalCare Pro team with your Clinic ID. Online payment is coming soon.')}</p>
    <a className="primary full whatsapp" target="_blank" rel="noreferrer"
      href={`https://wa.me/${SALES_WHATSAPP}?text=${encodeURIComponent(t('Hello, I want to subscribe to DentalCare Pro. Clinic: {name}. Clinic ID: {id}', { name: org.name, id: org.id }))}`}>{t('Subscribe on WhatsApp')}</a>
    </>}
  </>;
}

export function Profile({ user }) {
  const [profile, setProfile] = useState(null);
  const [error, setError] = useState('');
  useEffect(() => {
    supabase.from('profiles').select('full_name,phone,email').eq('id', user.id).single()
      .then(r => { if (r.error) setError(r.error.message); else setProfile(r.data); });
  }, [user.id]);
  if (error) return <p className="notice">{error}</p>;
  if (!profile) return <p className="muted">{t('Loading…')}</p>;
  return <>
    <div className="card profile-head"><div className="avatar big">{(profile.full_name || user.email)[0].toUpperCase()}</div>
      <div><h2>{profile.full_name || t('Add your name')}</h2><small className="muted">{user.email}</small></div></div>
    <Form key={`${profile.full_name}|${profile.phone}`} title="My details" initial={profile} fields={[['full_name', 'Full name'], ['phone', 'Phone', 'tel?']]}
      onSave={async v => {
        check(await supabase.from('profiles').update(v).eq('id', user.id));
        setProfile({ ...profile, ...v });
      }} />
    <Form title="Change password" button="Change password" fields={[['password', 'New password (12 or more characters)', 'password'], ['again', 'Type it again', 'password']]}
      onSave={async v => {
        if (!v.password || v.password.length < 12) throw new Error(t('Use at least 12 characters.'));
        if (v.password !== v.again) throw new Error(t('The two passwords are not the same.'));
        check(await supabase.auth.updateUser({ password: v.password }));
      }} />
    <MfaSettings />
    <button className="secondary" onClick={() => supabase.auth.signOut()}>{t('Sign out')}</button>
    <LanguagePicker />
    <DeleteAccount />
    <p><a href="./privacy.html" target="_blank" rel="noreferrer">{t('Privacy policy')}</a></p>
  </>;
}
