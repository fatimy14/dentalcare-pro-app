import { useCallback, useEffect, useState } from 'react';
import { locale, t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form, List } from './ui.jsx';

export function SuperAdmin() {
  const [state, setState] = useState({ rows: [], loading: true, error: '' });
  const [search, setSearch] = useState('');
  const [open, setOpen] = useState('');
  const load = useCallback(async () => {
    const r = await supabase.rpc('platform_clinics');
    setState({ rows: r.data || [], loading: false, error: r.error?.message || '' });
  }, []);
  useEffect(() => { load(); }, [load]);
  const rows = state.rows.filter(c => `${c.name} ${c.id}`.toLowerCase().includes(search.toLowerCase()));
  const date = v => v ? new Date(v).toLocaleDateString(locale, { dateStyle: 'medium' }) : '—';
  return <>
    <label>{t('Search by name or Clinic ID')}<input value={search} onChange={e => setSearch(e.target.value)} /></label>
    <div className="card"><h2>{t('Clinics')} ({rows.length})</h2><List state={{ ...state, rows }} empty="Nothing recorded yet." render={c => <>
      <strong>{c.name}</strong>
      <small>{t(c.status)} · {c.plan || '—'} · {date(c.ends_at)}</small>
      <small>{t('Staff')}: {c.staff} · {t('Patients')}: {c.patients} · {date(c.created_at)}</small>
      {c.last_note && <small>{c.last_note}</small>}
      <button type="button" className="textlink" onClick={() => setOpen(open === c.id ? '' : c.id)}>{t('Manage plan')}</button>
      {open === c.id && <>
        <Form title="Activate or renew" button="Activate" fields={[['plan', 'Plan', 'select', [['starter', 'Starter'], ['clinic', 'Clinic'], ['hospital', 'Hospital']]], ['months', 'Months', 'number'], ['note', 'Payment reference or reason']]} initial={{ months: 1 }}
          onSave={async v => {
            if (!confirm(t('Activate this plan for {name}?', { name: c.name }))) throw new Error('Cancelled.');
            check(await supabase.rpc('platform_activate', { p_org: c.id, p_plan: v.plan, p_months: Number(v.months), p_note: v.note })); await load();
          }} />
        <Form title="End plan (read-only)" button="End plan" fields={[['note', 'Reason']]}
          onSave={async v => {
            if (!confirm(t('{name} will become read-only. Continue?', { name: c.name }))) throw new Error('Cancelled.');
            check(await supabase.rpc('platform_end', { p_org: c.id, p_note: v.note })); await load();
          }} />
      </>}
    </>} /></div>
  </>;
}
