import { useState } from 'react';
import { t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form, fullName, List, useRows, when } from './ui.jsx';

const add = async (table, row) => check(await supabase.from(table).insert(row));

const categories = [['allergy', 'Allergy'], ['condition', 'Medical condition'], ['illness', 'Previous illness'], ['surgery', 'Surgery or operation'],
  ['medication', 'Medication history'], ['family', 'Family history'], ['lifestyle', 'Lifestyle and risk'], ['admission', 'Hospital admission']];
const categoryName = Object.fromEntries(categories);

const vitalFields = [['systolic', 'Blood pressure: upper (mmHg)', 'number?'], ['diastolic', 'Blood pressure: lower (mmHg)', 'number?'],
  ['heart_rate', 'Heart rate (per minute)', 'number?'], ['temperature_c', 'Temperature (°C)', 'number?'],
  ['resp_rate', 'Breathing rate (per minute)', 'number?'], ['spo2', 'Oxygen saturation (%)', 'number?'],
  ['weight_kg', 'Weight (kg)', 'number?'], ['height_cm', 'Height (cm)', 'number?'], ['note', 'Notes', 'text?']];

const noteFields = [['complaint', 'Presenting complaint', 'textarea'], ['symptoms', 'Symptoms and how long', 'textarea?'],
  ['examination', 'Examination findings', 'textarea?'], ['assessment', 'Clinical assessment', 'textarea?'],
  ['diagnosis', 'Diagnosis', 'textarea?'], ['recommendations', 'Recommendations and advice', 'textarea?'],
  ['follow_up_on', 'Follow-up date', 'date?']];

function History({ org, access, patient, list }) {
  const [error, setError] = useState('');
  async function setActive(row) {
    setError('');
    const r = await supabase.from('dcp_medical_history').update({ active: !row.active }).eq('id', row.id).select('id');
    if (r.error || !r.data.length) setError(t('You do not have permission to change this.'));
    list.reload();
  }
  return <>
    {access.history && <Form title="Add to medical history" fields={[['category', 'Type', 'select', categories], ['details', 'Details', 'textarea']]}
      onSave={async v => { await add('dcp_medical_history', { ...v, org_id: org.id, patient_id: patient.id }); list.reload(); }} />}
    <div className="card"><h2>{t('Medical history')}</h2>{error && <p className="notice">{error}</p>}
      <List state={list} empty="Nothing recorded yet." render={r => <>
        <strong>{t(categoryName[r.category])}{r.active ? '' : ` (${t('no longer active')})`}</strong>
        <small className="pre">{r.details}</small><small>{when(r.created_at)}</small>
        {access.history && <button type="button" className="secondary" onClick={() => setActive(r)}>{t(r.active ? 'Mark as no longer active' : 'Mark as active')}</button>}
      </>} /></div>
  </>;
}

function Vitals({ org, access, patient }) {
  const all = useRows('dcp_vitals', org.id);
  const list = { ...all, rows: all.rows.filter(r => r.patient_id === patient.id) };
  return <>
    {access.vitals && <Form title="Record vital signs" fields={vitalFields}
      onSave={async v => { await add('dcp_vitals', { ...v, org_id: org.id, patient_id: patient.id }); all.reload(); }} />}
    <div className="card"><h2>{t('Vital signs history')}</h2><List state={list} empty="Nothing recorded yet." render={r => <>
      <strong>{when(r.created_at)}</strong>
      {vitalFields.filter(([k]) => r[k] != null).map(([k, label]) => <small key={k}>{t(label)}: {r[k]}</small>)}
      {r.bmi != null && <small>BMI: {r.bmi}</small>}
    </>} /></div>
  </>;
}

function Consultations({ org, access, patient, user }) {
  const all = useRows('dcp_consultations', org.id);
  const addenda = useRows('dcp_addenda', org.id, 'created_at', true);
  const [editing, setEditing] = useState(null);
  const [error, setError] = useState('');
  const list = { ...all, rows: all.rows.filter(r => r.patient_id === patient.id) };
  async function sign(id) {
    if (!confirm(t('Sign this record? After signing it cannot be edited, only added to.'))) return;
    setError('');
    const r = await supabase.rpc('dcp_sign_consultation', { p_id: id });
    if (r.error) setError(t(r.error.message)); else { setEditing(null); all.reload(); }
  }
  return <>
    {access.consult && !editing && <Form title="New consultation" button="Save draft" fields={noteFields}
      onSave={async v => { await add('dcp_consultations', { ...v, org_id: org.id, patient_id: patient.id }); all.reload(); }} />}
    {editing && <><Form key={editing.id} title="Edit draft" button="Save draft" fields={noteFields} initial={editing}
      onSave={async v => {
        const d = check(await supabase.from('dcp_consultations').update(v).eq('id', editing.id).select('id'));
        if (!d.length) throw new Error(t('You do not have permission to change this.'));
        setEditing(null); all.reload();
      }} /><button type="button" className="secondary" onClick={() => setEditing(null)}>{t('Cancel')}</button></>}
    <div className="card"><h2>{t('Previous visits')}</h2>{error && <p className="notice">{error}</p>}
      <List state={list} empty="No consultations yet." render={c => {
        const mine = access.consult && c.created_by === user.id;
        return <>
          <strong>{when(c.created_at)} · {t(c.status === 'signed' ? 'Signed' : 'Draft')}</strong>
          {noteFields.filter(([k]) => c[k]).map(([k, label]) => <small className="pre" key={k}><b>{t(label)}:</b> {c[k]}</small>)}
          {addenda.rows.filter(a => a.consultation_id === c.id).map(a => <small className="pre" key={a.id}><b>{t('Addendum')} ({when(a.created_at)}):</b> {a.body}</small>)}
          {addenda.error && <p className="notice">{addenda.error}</p>}
          {c.status === 'draft' && mine && <>
            <button type="button" className="secondary" onClick={() => { setEditing(c); scrollTo(0, 0); }}>{t('Edit')}</button>
            <button type="button" className="secondary" onClick={() => sign(c.id)}>{t('Sign record')}</button></>}
          {c.status === 'signed' && access.consult && <details><summary>{t('Add an addendum')}</summary>
            <Form title="Addendum" fields={[['body', 'Details', 'textarea']]}
              onSave={async v => { await add('dcp_addenda', { ...v, org_id: org.id, consultation_id: c.id }); addenda.reload(); }} /></details>}
        </>;
      }} /></div>
  </>;
}

function Record({ org, access, patient, user }) {
  const [tab, setTab] = useState('Consultations');
  const history = useRows('dcp_medical_history', org.id);
  const mine = { ...history, rows: history.rows.filter(r => r.patient_id === patient.id) };
  const allergies = mine.rows.filter(r => r.category === 'allergy' && r.active);
  return <>
    <div className="card"><h2>{fullName(patient)}</h2><small>{[patient.mrn, patient.dob, patient.sex && t(patient.sex)].filter(Boolean).join(' · ')}</small>
      {history.error && <p className="notice">{history.error}</p>}
      {allergies.length > 0 && <p className="notice" role="alert"><b>{t('Allergies')}:</b> {allergies.map(a => a.details).join('; ')}</p>}
      <div className="tabs">{['Consultations', 'Vital signs', 'Medical history'].map(x => <button type="button" key={x} className={tab === x ? 'tab active' : 'tab'} onClick={() => setTab(x)}>{t(x)}</button>)}</div>
    </div>
    {tab === 'Consultations' && <Consultations org={org} access={access} patient={patient} user={user} />}
    {tab === 'Vital signs' && <Vitals org={org} access={access} patient={patient} />}
    {tab === 'Medical history' && <History org={org} access={access} patient={patient} list={mine} />}
  </>;
}

export function MedicalRecords({ org, user, emr }) {
  const patients = useRows('patients', org.id);
  const [id, setId] = useState('');
  const patient = patients.rows.find(p => p.id === id);
  return <>
    <div className="card"><label>{t('Patient')}<select value={id} onChange={e => setId(e.target.value)}>
      <option value="">{t('Select a patient')}</option>
      {patients.rows.map(p => <option key={p.id} value={p.id}>{fullName(p)} ({p.mrn})</option>)}</select></label></div>
    {/* key: never carry one patient's unsaved notes over to another */}
    {patient && <Record key={patient.id} org={org} access={emr} patient={patient} user={user} />}
  </>;
}
