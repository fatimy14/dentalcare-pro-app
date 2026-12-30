import { ReportExports } from './reports.jsx';
import { useCallback, useEffect, useState } from 'react';
import { t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, code, Form, fullName, List, money, useRows, when } from './ui.jsx';
import { Contact } from './contact.jsx';
import { Expenses, Refunds } from './finance.jsx';

const add = async (table, row) => check(await supabase.from(table).insert(row));
// .select() lets us notice when security rules silently block an update
const change = async (table, id, values) => {
  const d = check(await supabase.from(table).update(values).eq('id', id).select('id'));
  if (!d.length) throw new Error(t('You do not have permission to change this.'));
};
const run = fn => async (...a) => { try { await fn(...a); } catch (e) { alert(t(e.message)); } };
const options = rows => rows.map(p => [p.id, `${fullName(p)} (${p.mrn})`]);
const byId = rows => Object.fromEntries(rows.map(r => [r.id, r]));

const patientFields = [['first_name', 'First name'], ['last_name', 'Last name'], ['dob', 'Date of birth', 'date?'],
  ['sex', 'Sex', 'select?', [['Female', 'Female'], ['Male', 'Male']]], ['phone', 'Phone', 'tel?'],
  ['email', 'Email', 'email?'], ['address', 'Address', 'text?']];

export function Patients({ org, can }) {
  const list = useRows('patients', org.id);
  const [q, setQ] = useState('');
  const [editing, setEditing] = useState(null);
  const rows = list.rows.filter(p => [fullName(p), p.phone, p.mrn].join(' ').toLowerCase().includes(q.toLowerCase()));
  return <>
    {editing && <><Form key={editing.id} title={t('Edit {name}', { name: fullName(editing) })} fields={patientFields} initial={editing}
      onSave={async v => { await change('patients', editing.id, v); setEditing(null); list.reload(); }} />
      <button className="secondary" onClick={() => setEditing(null)}>{t('Cancel')}</button></>}
    {!editing && can('patients.create') && <Form title="Register patient" fields={patientFields} button="Save patient"
      onSave={async v => { await add('patients', { ...v, org_id: org.id, mrn: code(org.mrn_prefix || 'PT') }); list.reload(); }} />}
    <div className="card"><h2>{t('Patients')}</h2>
      <input type="search" aria-label={t('Search name, phone or number')} placeholder={t('Search name, phone or number')} value={q} onChange={e => setQ(e.target.value)} />
      <List state={{ ...list, rows }} empty="No patients found." render={p => <>
        <strong>{fullName(p)}</strong><small>{[p.mrn, p.dob, p.sex && t(p.sex), p.phone].filter(Boolean).join(' · ')}</small>
        <Contact org={org} patient={p} />
        {can('patients.edit') && <button className="secondary" onClick={() => { setEditing(p); scrollTo(0, 0); }}>{t('Edit')}</button>}
      </>} />
    </div>
  </>;
}

const statuses = ['scheduled', 'confirmed', 'checked_in', 'completed', 'cancelled', 'no_show'];

function useDoctors(orgId) {
  const [rows, setRows] = useState([]);
  useEffect(() => { supabase.rpc('clinic_doctors', { o: orgId }).then(r => setRows(r.data || [])); }, [orgId]);
  return rows;
}

export function Appointments({ org, can }) {
  const patients = useRows('patients', org.id);
  const list = useRows('appointments', org.id, 'start_at', false);
  const names = byId(patients.rows);
  const doctors = useDoctors(org.id);
  return <>
    {can('appointments.manage') && <Form title="New appointment" button="Book appointment" fields={[
      ['patient_id', 'Patient', 'select', options(patients.rows)], ['start', 'Date and time', 'datetime-local'],
      ['minutes', 'Length in minutes', 'number'], ['doctor_id', 'Doctor', 'select?', doctors.map(d => [d.id, d.name])], ['reason', 'Reason', 'text?']]} initial={{ minutes: 30 }}
      onSave={async v => {
        const start = new Date(v.start), minutes = Number(v.minutes);
        if (!(minutes > 0)) throw new Error(t('Length must be more than 0 minutes.'));
        const end = new Date(start.getTime() + minutes * 60000);
        const clash = list.rows.some(a => !['cancelled', 'no_show'].includes(a.status) && new Date(a.start_at) < end && new Date(a.end_at) > start);
        if (clash && !confirm(t('Another appointment overlaps this time. Book anyway?'))) throw new Error(t('Not booked.'));
        await add('appointments', { org_id: org.id, patient_id: v.patient_id, start_at: start.toISOString(), end_at: end.toISOString(), reason: v.reason, doctor_id: v.doctor_id });
        list.reload();
      }} />}
    <div className="card"><h2>{t('Appointments')}</h2><List state={list} empty="No appointments yet." render={a => <>
      <strong>{fullName(names[a.patient_id])}</strong><small>{when(a.start_at)}{a.reason ? ` · ${a.reason}` : ''}</small>
      {['scheduled', 'confirmed'].includes(a.status) && new Date(a.start_at) > new Date() && <Contact reminder org={org} patient={names[a.patient_id]}
        message={t('Hello {name}, this is a reminder of your appointment at {clinic} on {date}. Please reply to confirm.', { name: names[a.patient_id]?.first_name, clinic: org.name, date: when(a.start_at) })} />}
      <select aria-label={t('Doctor')} value={a.doctor_id || ''} disabled={!can('appointments.manage')}
        onChange={run(async e => { await change('appointments', a.id, { doctor_id: e.target.value || null }); list.reload(); })}>
        <option value="">{t('Doctor')}: —</option>
        {doctors.map(d => <option key={d.id} value={d.id}>{d.name}</option>)}
      </select>
      <select aria-label={t('Status')} value={a.status} disabled={!can('appointments.manage')}
        onChange={run(async e => { await change('appointments', a.id, { status: e.target.value }); list.reload(); })}>
        {statuses.map(s => <option key={s} value={s}>{t(s.replace('_', ' '))}</option>)}
      </select></>} /></div>
  </>;
}

const range = (a, b) => Array.from({ length: Math.abs(b - a) + 1 }, (_, i) => a + (a < b ? i : -i));
const jaws = {
  permanent: [[...range(18, 11), ...range(21, 28)], [...range(48, 41), ...range(31, 38)]],
  primary: [[...range(55, 51), ...range(61, 65)], [...range(85, 81), ...range(71, 75)]],
};
const conditions = ['caries', 'filled', 'crown', 'root_canal', 'implant', 'missing', 'fracture', 'impacted', 'sealant'].map(c => [c, c.replace('_', ' ')]);

function Chart({ org, can, patient }) {
  const age = patient.dob ? (Date.now() - new Date(patient.dob)) / 31557600000 : null;
  const [dentition, setDentition] = useState(age != null && age < 13 ? 'primary' : 'permanent');
  const [tooth, setTooth] = useState(null);
  const all = useRows('dental_chart', org.id);
  const mine = all.rows.filter(r => r.patient_id === patient.id);
  const marked = new Set(mine.map(r => r.tooth));
  return <>
    <div className="card"><h2>{fullName(patient)}</h2>
      <div className="tabs">{Object.keys(jaws).map(d => <button type="button" key={d} className={dentition === d ? 'tab active' : 'tab'} onClick={() => { setDentition(d); setTooth(null); }}>{t(d)}</button>)}</div>
      {jaws[dentition].map((jaw, i) => <div className="jaw" key={i}>{jaw.map(n => <button type="button" key={n}
        className={`tooth ${marked.has(n) ? 'marked' : ''} ${tooth === n ? 'chosen' : ''}`} onClick={() => setTooth(n)}>{n}</button>)}</div>)}
      <p className="muted">{t('FDI numbering. Swipe sideways to see all teeth, then tap a tooth.')}</p>
    </div>
    {tooth && can('dental.manage') && <Form key={tooth} title={t('Record finding: tooth {n}', { n: tooth })} fields={[
      ['condition', 'Condition', 'select', conditions],
      ['status', 'Status', 'select', [['existing', 'existing'], ['active', 'active'], ['planned', 'planned'], ['completed', 'completed']]],
      ['notes', 'Notes', 'text?']]}
      onSave={async v => { await add('dental_chart', { ...v, org_id: org.id, patient_id: patient.id, tooth, dentition }); all.reload(); }} />}
    <div className="card"><h2>{t('History')}</h2><List state={{ ...all, rows: mine }} empty="No findings yet." render={r => <>
      <strong>{t('Tooth {n}', { n: r.tooth })}: {t(r.condition.replace('_', ' '))}</strong><small>{t(r.status)} · {when(r.created_at)}{r.notes ? ` · ${r.notes}` : ''}</small></>} /></div>
  </>;
}

function PickPatient({ patients, value, onChange }) {
  return <div className="card"><label>{t('Patient')}
    <select value={value} onChange={e => onChange(e.target.value)}><option value="">{t('Select a patient')}</option>
      {options(patients).map(o => <option key={o[0]} value={o[0]}>{o[1]}</option>)}</select></label></div>;
}

export function DentalChart({ org, can }) {
  const patients = useRows('patients', org.id);
  const [id, setId] = useState('');
  const patient = patients.rows.find(p => p.id === id);
  return <><PickPatient patients={patients.rows} value={id} onChange={setId} />
    {/* key: never carry one patient's chart state over to another */}
    {patient && <Chart key={patient.id} org={org} can={can} patient={patient} />}</>;
}

export function TreatmentPlans({ org, can }) {
  const patients = useRows('patients', org.id);
  const plans = useRows('treatment_plans', org.id);
  const items = useRows('treatment_items', org.id, 'created_at', true);
  const names = byId(patients.rows);
  const manage = can('treatment.manage');
  return <>
    {manage && <Form title="New treatment plan" fields={[['patient_id', 'Patient', 'select', options(patients.rows)], ['title', 'Plan title'], ['notes', 'Notes', 'text?']]}
      onSave={async v => { await add('treatment_plans', { ...v, org_id: org.id, currency: org.currency }); plans.reload(); }} />}
    {manage && <Form title="Add procedure to a plan" fields={[
      ['plan_id', 'Plan', 'select', plans.rows.map(p => [p.id, `${fullName(names[p.patient_id])}: ${p.title}`])],
      ['procedure', 'Procedure'], ['cost', 'Cost', 'number']]}
      onSave={async v => { await add('treatment_items', { ...v, org_id: org.id }); items.reload(); }} />}
    <div className="card"><h2>{t('Treatment plans')}</h2><List state={plans} empty="No plans yet." render={p => {
      const mine = items.rows.filter(i => i.plan_id === p.id);
      return <><strong>{p.title}</strong><small>{fullName(names[p.patient_id])} · {money(mine.reduce((s, i) => s + Number(i.cost), 0), p.currency)}</small>
        {mine.map(i => <small key={i.id}>• {i.procedure}: {money(i.cost, p.currency)}</small>)}
        <select aria-label={t('Status')} value={p.status} disabled={!manage}
          onChange={run(async e => { await change('treatment_plans', p.id, { status: e.target.value }); plans.reload(); })}>
          {['proposed', 'approved', 'in_progress', 'completed'].map(s => <option key={s} value={s}>{t(s.replace('_', ' '))}</option>)}
        </select></>;
    }} /></div>
  </>;
}

export function Billing({ org, can }) {
  const patients = useRows('patients', org.id);
  const invoices = useRows('invoices', org.id);
  const names = byId(patients.rows);
  const manage = can('billing.manage');
  const open = invoices.rows.filter(i => Number(i.balance) > 0);
  return <>
    {manage && <Form title="New invoice" button="Create invoice" fields={[['patient_id', 'Patient', 'select', options(patients.rows)],
      ['description', 'Service'], ['amount', t('Amount ({c})', { c: org.currency }), 'number'],
      ['discount', 'Discount', 'number?'], ['tax', 'Tax', 'number?']]}
      onSave={async v => {
        const amount = Number(v.amount);
        if (!(amount > 0)) throw new Error(t('Amount must be more than 0.'));
        const discount = Number(v.discount || 0), tax = Number(v.tax || 0);
        if (discount >= amount + tax) throw new Error(t('The discount is more than the amount.'));
        // one database call each; the service is also kept in notes in case the item line fails
        const inv = check(await supabase.from('invoices').insert({ org_id: org.id, patient_id: v.patient_id, number: code('INV'),
          currency: org.currency, subtotal: amount, discount, tax, total: amount - discount + tax, notes: v.description }).select('id').single());
        await add('invoice_items', { org_id: org.id, invoice_id: inv.id, description: v.description, quantity: 1, unit_price: amount, amount });
        invoices.reload();
      }} />}
    {manage && <Form title="Record payment" button="Record payment" fields={[
      ['invoice_id', 'Invoice', 'select', open.map(i => [i.id, `${i.number} · ${fullName(names[i.patient_id])} · ${money(i.balance, i.currency)}`])],
      ['amount', 'Amount paid', 'number'], ['method', 'Method', 'select', [['cash', 'Cash'], ['transfer', 'Bank transfer'], ['card', 'Card']]]]}
      onSave={async v => { await add('payments', { ...v, org_id: org.id }); invoices.reload(); }} />}
    <div className="card"><h2>{t('Invoices')}</h2><List state={invoices} empty="No invoices yet." render={i => <>
      <strong>{i.number} · {fullName(names[i.patient_id])}</strong><small>{i.notes}</small>
      <small>{t('Total {a} · Balance {b} · {s}', { a: money(i.total, i.currency), b: money(i.balance, i.currency), s: t(i.status) })}</small>
      {Number(i.discount) > 0 && <small>{t('Discount')}: {money(i.discount, i.currency)}</small>}
      {Number(i.tax) > 0 && <small>{t('Tax')}: {money(i.tax, i.currency)}</small>}
      {Number(i.refunded) > 0 && <small>{t('Refunded')}: {money(i.refunded, i.currency)}</small>}</>} /></div>
    {manage && <Unbilled org={org} names={names} done={invoices.reload} />}
    <Refunds org={org} manage={manage} invoices={invoices} names={names} />
    <Expenses org={org} manage={manage} />
  </>;
}

// Dispensed medicines and released lab tests that have no invoice yet.
function Unbilled({ org, names, done }) {
  const [state, setState] = useState({ rows: [], loading: true, error: '' });
  const load = useCallback(async () => {
    const r = await supabase.rpc('unbilled', { o: org.id });
    setState({ rows: r.data || [], loading: false, error: r.error?.message || '' });
  }, [org.id]);
  useEffect(() => { load(); }, [load]);
  return <div className="card"><h2>{t('Waiting to be billed')}</h2><List state={state} empty="Nothing waiting." render={u => <>
    <strong>{fullName(names[u.patient_id])}</strong><small>{t(u.kind === 'lab' ? 'Laboratory' : 'Pharmacy')} · {u.label}</small>
    <Form title="Bill this item" button="Create invoice" fields={[['amount', t('Amount ({c})', { c: org.currency }), 'number']]} initial={{ amount: Number(u.amount) || '' }}
      onSave={async v => { check(await supabase.rpc('bill_item', { o: org.id, p_ref: u.id, p_amount: Number(v.amount) })); await load(); done(); }} /></>} /></div>;
}

const roles = ['org_admin', 'clinic_manager', 'doctor', 'dentist', 'nurse', 'clinical_assistant', 'receptionist', 'accountant', 'pharmacist', 'lab_staff', 'radiology_staff', 'inventory_manager', 'insurance_officer']
  .map(r => [r, r.replaceAll('_', ' ')]);

export function Staff({ org, can, user, basic }) {
  const members = useRows('organization_members', org.id, 'joined_at', true);
  const [people, setPeople] = useState({});
  const [link, setLink] = useState('');
  const ids = members.rows.map(m => m.user_id).join();
  const [loaded, setLoaded] = useState('');
  if (ids && ids !== loaded) {
    setLoaded(ids);
    supabase.from('profiles').select('id,full_name,email').in('id', ids.split(',')).then(r => setPeople(byId(r.data || [])));
  }
  const manage = can('staff.manage');
  return <>
    {manage && !basic && <Form title="Invite staff" button="Create invitation link" fields={[['email', 'Their email', 'email'], ['role', 'Role', 'select', roles]]}
      onSave={async v => {
        const token = check(await supabase.rpc('invite_staff', { p_org: org.id, p_email: v.email, p_role: v.role }));
        setLink(`${location.origin}${location.pathname}?invite=${token}`);
      }} />}
    {link && <div className="card"><h2>{t('Send this link to them')}</h2><p className="link">{link}</p>
      <button className="secondary" onClick={run(async () => { await navigator.clipboard.writeText(link); alert(t('Copied.')); })}>{t('Copy link')}</button></div>}
    <div className="card"><h2>{t('Team')}</h2><List state={members} empty="No staff yet." render={m => <>
      <strong>{people[m.user_id]?.full_name || people[m.user_id]?.email || '…'}</strong>
      <small>{t(m.role.replaceAll('_', ' '))} · {t(m.status)}</small>
      {manage && m.user_id !== user.id && <button className="secondary" onClick={run(async () => {
        await change('organization_members', m.id, { status: m.status === 'active' ? 'suspended' : 'active' }); members.reload();
      })}>{t(m.status === 'active' ? 'Suspend' : 'Restore')}</button>}</>} /></div>
  </>;
}

export function Reports({ org, emr = {} }) {
  const patients = useRows('patients', org.id);
  const appointments = useRows('appointments', org.id);
  const invoices = useRows('invoices', org.id);
  const sum = key => invoices.rows.reduce((s, i) => s + Number(i[key]), 0);
  const error = patients.error || appointments.error || invoices.error;
  return <>{error && <p className="notice">{error}</p>}
    <div className="stats">
      {[['Patients', patients.rows.length], ['Appointments', appointments.rows.length],
        ['Completed visits', appointments.rows.filter(a => a.status === 'completed').length],
        ['Invoiced', money(sum('total'), org.currency)], ['Collected', money(sum('total') - sum('balance') - invoices.rows.reduce((s, i) => s + Number(i.refunded || 0), 0), org.currency)],
        ['Outstanding', money(sum('balance'), org.currency)]].map(([k, v]) => <div className="card" key={k}><small>{t(k)}</small><strong>{v}</strong></div>)}
    </div>
    <p className="muted">{t('Based on the latest 1,000 records that your role can see.')}</p>
    <ReportExports org={org} emr={emr} /></>;
}

export function Settings({ org, can, refresh }) {
  if (!can('settings.manage')) return <p className="muted">{t('Only a manager can change clinic settings.')}</p>;
  return <Form title="Clinic profile" initial={org} fields={[['name', 'Clinic name'], ['phone', 'Phone', 'tel?'], ['email', 'Email', 'email?'],
    ['address', 'Address', 'text?'], ['city', 'City', 'text?'], ['currency', 'Currency (e.g. NGN)'], ['mrn_prefix', 'Patient number prefix']]}
    onSave={async v => { await change('organizations', org.id, v); await refresh(); }} />;
}
