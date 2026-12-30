import { useState } from 'react';
import { LanguagePicker, t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form, fullName, List, money, useRows, when } from './ui.jsx';

const Thread = ({ messages, mine }) => messages.length
  ? <div className="rows">{messages.map(m => <div className="row-item" key={m.id}>
      <strong>{t(m.from_patient === mine ? 'You' : m.from_patient ? 'Patient' : 'Clinic')}</strong>
      <span style={{ display: 'block', whiteSpace: 'pre-wrap' }}>{m.body}</span><small>{when(m.created_at)}</small></div>)}</div>
  : <p className="muted">{t('No messages yet.')}</p>;

const Part = ({ title, rows, render }) => <div className="card"><h2>{t(title)}</h2>
  {rows.length ? <div className="rows">{rows.map(r => <div className="row-item" key={r.id}>{render(r)}</div>)}</div>
    : <p className="muted">{t('Nothing recorded yet.')}</p>}</div>;

// What a patient sees. Everything comes from portal_home(); patients have no access to any table.
export function PortalHome({ records, reload }) {
  const [at, setAt] = useState(0);
  const r = records[at] || records[0];
  return <main className="page">
    {records.length > 1 && <div className="tabs">{records.map((x, i) => <button type="button" key={x.link} className={x === r ? 'tab active' : 'tab'} onClick={() => setAt(i)}>{x.clinic}</button>)}</div>}
    <div className="page-heading"><div><p className="eyebrow">{t('PATIENT PORTAL')}</p><h1>{r.clinic}</h1><p className="muted">{r.name}{r.phone && ` · ${r.phone}`}</p></div></div>
    <button type="button" className="textlink" onClick={reload}>{t('Refresh')}</button>
    <Part title="Appointments" rows={r.appointments} render={a => <><strong>{when(a.start_at)}</strong><small>{t(a.status)}</small></>} />
    <Form key={`ask-${r.link}`} title="Request an appointment" button="Send request" fields={[['at', 'Preferred date and time', 'datetime-local'], ['reason', 'Reason', 'text?']]}
      onSave={async v => { check(await supabase.rpc('portal_request', { p_link: r.link, p_at: new Date(v.at).toISOString(), p_reason: v.reason })); await reload(); }} />
    <Part title="My requests" rows={r.requests} render={q => <><strong>{when(q.preferred_at)}</strong><small>{t(q.status)}</small></>} />
    <div className="card"><h2>{t('Messages')}</h2><p className="muted">{t('For an emergency, call the clinic. Messages may not be read at once.')}</p><Thread messages={r.messages} mine={true} /></div>
    <Form key={`msg-${r.link}`} title="Write to the clinic" button="Send" fields={[['body', 'Message', 'textarea']]}
      onSave={async v => { check(await supabase.rpc('portal_send', { p_link: r.link, p_body: v.body })); await reload(); }} />
    <Part title="Invoices" rows={r.invoices} render={i => <><strong>{i.number} · {money(i.total, i.currency)}</strong><small>{t('Balance')}: {money(i.balance, i.currency)} · {t(i.status)}</small></>} />
    <Part title="Test results" rows={r.results} render={x => <><strong>{x.test}: {x.result} {x.unit}</strong><small>{when(x.released_at)}</small></>} />
    <Part title="Prescriptions" rows={r.prescriptions} render={x => <><strong>{x.medicine}</strong><small>{[x.dosage, x.frequency, x.duration, x.instructions].filter(Boolean).join(' · ')}</small></>} />
    <button type="button" className="textlink" onClick={() => supabase.auth.signOut()}>{t('Sign out')}</button>
    <LanguagePicker />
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
  return <>
    {error && <p className="notice" role="alert">{t(error)}</p>}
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
    <div className="card"><h2>{t('Messages')}</h2>
      <List state={{ ...messages, rows: Object.values(latest) }} empty="No messages yet." render={m => <>
        <strong>{fullName(pat[m.patient_id])}{m.from_patient && ` · ${t('Needs a reply')}`}</strong><small>{m.body.slice(0, 80)}</small>
        <button type="button" className="textlink" onClick={() => setOpen(m.patient_id)}>{t('Open')}</button></>} /></div>
    <label>{t('Conversation with')}<select value={open} onChange={e => setOpen(e.target.value)}><option value="">—</option>
      {options.filter(o => latest[o[0]] || active.some(l => l.patient_id === o[0])).map(o => <option key={o[0]} value={o[0]}>{o[1]}</option>)}</select></label>
    {open && <>
      <div className="card"><h2>{fullName(pat[open])}</h2><Thread mine={false} messages={messages.rows.filter(m => m.patient_id === open).reverse()} /></div>
      <Form key={open} title="Reply" button="Send" fields={[['body', 'Message', 'textarea']]}
        onSave={async v => { check(await supabase.from('portal_messages').insert({ org_id: org.id, patient_id: open, from_patient: false, body: v.body })); messages.reload(); onRead?.(); }} />
    </>}
    <div className="card"><h2>{t('Portal access')}</h2>
      <List state={{ ...links, rows: active }} empty="Nothing recorded yet." render={l => <>
        <strong>{fullName(pat[l.patient_id])}</strong>
        <button type="button" className="textlink" onClick={() => run('portal_revoke', { p_patient: l.patient_id }, links)}>{t('Remove access')}</button></>} /></div>
  </>;
}
