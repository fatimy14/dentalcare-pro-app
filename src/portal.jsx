import { useCallback, useEffect, useState } from 'react';
import { LanguagePicker, t } from './i18n.jsx';
import { supabase } from './supabase';
import { Chat, ding, POLL } from './chat.jsx';
import { DeleteAccount } from './delete.jsx';
import { check, Form, fullName, List, money, useRows, when } from './ui.jsx';

const Part = ({ title, rows, render }) => <div className="card"><h2>{t(title)}</h2>
  {rows.length ? <div className="rows">{rows.map(r => <div className="row-item" key={r.id}>{render(r)}</div>)}</div>
    : <p className="muted">{t('Nothing recorded yet.')}</p>}</div>;

// What a patient sees. Everything comes from portal_home(); patients have no access to any table.
export function PortalHome({ records, reload }) {
  const [at, setAt] = useState(0);
  const r = records[at] || records[0];
  const [tab, setTab] = useState('records');
  const [unseen, setUnseen] = useState(0);
  const load = useCallback(async after => check(await supabase.rpc('portal_chat', { p_link: r.link, p_after: after })) || { folder: '', messages: [] }, [r.link]);
  const post = async (body, path) => check(await supabase.rpc('portal_post', { p_link: r.link, p_body: body, p_attachment: path }));
  const arrived = useCallback(() => setUnseen(n => n + 1), []);
  const show = x => { setTab(x); if (x === 'chat') setUnseen(0); };
  return <main className="page">
    {records.length > 1 && <div className="tabs">{records.map((x, i) => <button type="button" key={x.link} className={x === r ? 'tab active' : 'tab'} onClick={() => setAt(i)}>{x.clinic}</button>)}</div>}
    <div className="page-heading"><div><p className="eyebrow">{t('PATIENT PORTAL')}</p><h1>{r.clinic}</h1><p className="muted">{r.name}{r.phone && ` · ${r.phone}`}</p></div></div>
    <div className="tabs">{[['records', 'My records'], ['chat', 'Messages']].map(([v, name]) => <button type="button" key={v} className={tab === v ? 'tab active' : 'tab'} onClick={() => show(v)}>
      {t(name)}{v === 'chat' && tab !== 'chat' && unseen > 0 && ` (${unseen})`}</button>)}</div>
    {tab === 'chat' && <p className="muted">{t('For an emergency, call the clinic. Messages may not be read at once.')}</p>}
    <Chat key={r.link} patientSide={true} load={load} post={post} onNew={arrived} visible={tab === 'chat'} />
    {tab === 'records' && <><button type="button" className="textlink" onClick={reload}>{t('Refresh')}</button>
    <Part title="Appointments" rows={r.appointments} render={a => <><strong>{when(a.start_at)}</strong><small>{t(a.status)}</small></>} />
    <Form key={`ask-${r.link}`} title="Request an appointment" button="Send request" fields={[['at', 'Preferred date and time', 'datetime-local'], ['reason', 'Reason', 'text?']]}
      onSave={async v => { check(await supabase.rpc('portal_request', { p_link: r.link, p_at: new Date(v.at).toISOString(), p_reason: v.reason })); await reload(); }} />
    <Part title="My requests" rows={r.requests} render={q => <><strong>{when(q.preferred_at)}</strong><small>{t(q.status)}</small></>} />
    <Part title="Invoices" rows={r.invoices} render={i => <><strong>{i.number} · {money(i.total, i.currency)}</strong><small>{t('Balance')}: {money(i.balance, i.currency)} · {t(i.status)}</small></>} />
    <Part title="Test results" rows={r.results} render={x => <><strong>{x.test}: {x.result} {x.unit}</strong><small>{when(x.released_at)}</small></>} />
    <Part title="Prescriptions" rows={r.prescriptions} render={x => <><strong>{x.medicine}</strong><small>{[x.dosage, x.frequency, x.duration, x.instructions].filter(Boolean).join(' · ')}</small></>} /></>}
    <button type="button" className="textlink" onClick={() => supabase.auth.signOut()}>{t('Sign out')}</button>
    <LanguagePicker />
    <DeleteAccount />
    <p><a href="./privacy.html" target="_blank" rel="noreferrer">{t('Privacy policy')}</a></p>
  </main>;
}

// The clinic side.
export function PortalStaff({ org, can, onRead }) {
  const patients = useRows('patients', org.id);
  const links = useRows('portal_links', org.id);
  const messages = useRows('portal_messages', org.id, 'seq');
  const requests = useRows('portal_requests', org.id);
  const [open, setOpen] = useState('');
  const [invite, setInvite] = useState('');
  const [error, setError] = useState('');
  // keep the list of conversations and requests current without reloading the page
  useEffect(() => { const id = setInterval(() => { messages.reload(); requests.reload(); }, POLL * 2); return () => clearInterval(id); }, [messages.reload, requests.reload]);
  const load = useCallback(async after => ({ folder: `${org.id}/${open}`, messages: check(await supabase.from('portal_messages')
    .select('id,seq,from_patient,body,attachment,created_at').eq('org_id', org.id).eq('patient_id', open).gt('seq', after).order('seq', { ascending: false }).limit(200)).reverse() }), [org.id, open]);
  const post = async (body, path) => { check(await supabase.from('portal_messages').insert({ org_id: org.id, patient_id: open, from_patient: false, body, attachment: path })); messages.reload(); onRead?.(); };
  const pat = Object.fromEntries(patients.rows.map(p => [p.id, p]));
  const options = patients.rows.map(p => [p.id, `${fullName(p)} (${p.mrn})`]);
  // newest first, so the first message seen for a patient is the last one written
  const latest = {};
  messages.rows.forEach(m => { latest[m.patient_id] ||= m; });
  const active = links.rows.filter(l => l.active);
  async function run(fn, args, ...reload) {
    setError('');
    try { check(await supabase.rpc(fn, args)); reload.forEach(x => x.reload()); onRead?.(); }
    catch (e) { setError(e.message); }
  }
  if (open) return <>
    <div className="chat-head"><button type="button" className="secondary" onClick={() => { setOpen(''); onRead?.(); }}>←</button><h2>{fullName(pat[open])}</h2></div>
    <Chat key={open} patientSide={false} load={load} post={post} />
  </>;
  return <>
    {error && <p className="notice" role="alert">{t(error)}</p>}
    <div className="card"><h2>{t('Messages')}</h2>
      <List state={{ ...messages, rows: Object.values(latest) }} empty="No messages yet." render={m => <>
        <strong>{fullName(pat[m.patient_id])}{m.from_patient && ` · ${t('Needs a reply')}`}</strong><small>{m.body.slice(0, 80)}</small>
        <button type="button" className="textlink" onClick={() => setOpen(m.patient_id)}>{t('Open')}</button></>} />
      <label>{t('New conversation')}<select value="" onChange={e => setOpen(e.target.value)}><option value="">—</option>
        {options.filter(o => !latest[o[0]] && active.some(l => l.patient_id === o[0])).map(o => <option key={o[0]} value={o[0]}>{o[1]}</option>)}</select></label></div>
    <Form title="Invite patient" button="Create invitation link" fields={[['patient_id', 'Patient', 'select', options], ['email', 'Email address', 'email']]}
      onSave={async v => {
        const token = check(await supabase.rpc('portal_invite', { p_patient: v.patient_id, p_email: v.email }));
        setInvite(`${location.origin}${location.pathname}?portal=${token}`);
      }} />
    {invite && <div className="card"><p>{t('Send this link to the patient only. It works once, for 7 days.')}</p>
      <input readOnly value={invite} onFocus={e => e.target.select()} /></div>}
    {can('appointments.manage') && <div className="card"><h2>{t('Appointment requests')}</h2>
      <List state={{ ...requests, rows: requests.rows.filter(q => q.status === 'pending') }} empty="Nothing waiting." render={q => <>
        <strong>{fullName(pat[q.patient_id])}</strong><small>{when(q.preferred_at)}{q.reason && ` · ${q.reason}`}</small>
        <button type="button" className="textlink" onClick={() => run('portal_answer', { p_request: q.id, p_accept: true }, requests)}>{t('Accept')}</button>
        <button type="button" className="textlink" onClick={() => run('portal_answer', { p_request: q.id, p_accept: false }, requests)}>{t('Decline')}</button></>} /></div>}
    <div className="card"><h2>{t('Portal access')}</h2>
      <List state={{ ...links, rows: active }} empty="Nothing recorded yet." render={l => <>
        <strong>{fullName(pat[l.patient_id])}</strong>
        <button type="button" className="textlink" onClick={() => run('portal_revoke', { p_patient: l.patient_id }, links)}>{t('Remove access')}</button></>} /></div>
  </>;
}
