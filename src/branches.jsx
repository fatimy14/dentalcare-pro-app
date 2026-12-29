import { useEffect, useState } from 'react';
import { t, locale } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form, fullName, List, useRows } from './ui.jsx';

const add = async (table, row) => check(await supabase.from(table).insert(row));
const set = async (table, id, row) => check(await supabase.from(table).update(row).eq('id', id));
const byId = rows => Object.fromEntries(rows.map(r => [r.id, r]));

export function Branches({ org, emr }) {
  const [tab, setTab] = useState('Branches');
  const branches = useRows('dcp_branches', org.id);
  const staff = useRows('dcp_branch_staff', org.id);
  const moves = useRows('dcp_patient_branches', org.id, 'seq');
  const patients = useRows('patients', org.id);
  const members = useRows('organization_members', org.id, 'joined_at', true);
  const [people, setPeople] = useState({});
  const ids = members.rows.map(m => m.user_id).join();
  useEffect(() => {
    if (ids) supabase.from('profiles').select('id,full_name,email').in('id', ids.split(',')).then(r => setPeople(byId(r.data || [])));
  }, [ids]);
  const person = id => people[id]?.full_name || people[id]?.email || '…';
  const br = byId(branches.rows), pat = byId(patients.rows);
  const open = branches.rows.filter(b => b.active).map(b => [b.id, b.name]);
  // newest move first, so the first row seen for a patient is where they are now
  const current = {};
  moves.rows.forEach(m => { current[m.patient_id] ||= m.branch_id; });
  const count = (values, id) => values.filter(v => v === id).length;
  return <>
    <div className="tabs">{['Branches', 'Patients', 'Staff'].map(x => <button type="button" key={x} className={tab === x ? 'tab active' : 'tab'} onClick={() => setTab(x)}>{t(x)}</button>)}</div>
    <p className="muted">{t('Branches organise your clinic. They do not limit which records a person can see.')}</p>
    {tab === 'Branches' && <>
      {emr.branches && <Form title="Add branch" fields={[['name', 'Name'], ['address', 'Address', 'text?'], ['phone', 'Phone', 'tel?']]}
        onSave={async v => { await add('dcp_branches', { ...v, org_id: org.id }); branches.reload(); }} />}
      <div className="card"><h2>{t('Branches')}</h2><List state={branches} empty="Nothing recorded yet." render={b => <>
        <strong>{b.name}{!b.active && ` · ${t('Closed')}`}</strong>
        <small>{[b.address, b.phone].filter(Boolean).join(' · ')}</small>
        <small>{t('Patients')}: {count(Object.values(current), b.id)} · {t('Staff')}: {count(staff.rows.filter(s => s.active).map(s => s.branch_id), b.id)}</small>
        {emr.branches && <button type="button" className="textlink" onClick={async () => { await set('dcp_branches', b.id, { active: !b.active }); branches.reload(); }}>{t(b.active ? 'Close branch' : 'Reopen branch')}</button>}
      </>} /></div>
    </>}
    {tab === 'Patients' && <>
      {emr.branch_patients && <Form title="Assign or transfer patient" fields={[['patient_id', 'Patient', 'select', patients.rows.map(p => [p.id, `${fullName(p)} (${p.mrn})`])], ['branch_id', 'Branch', 'select', open], ['note', 'Notes', 'text?']]}
        onSave={async v => { await add('dcp_patient_branches', { ...v, org_id: org.id }); moves.reload(); }} />}
      <div className="card"><h2>{t('Transfer history')}</h2><List state={moves} empty="Nothing recorded yet." render={m => <>
        <strong>{fullName(pat[m.patient_id])} → {br[m.branch_id]?.name}</strong>
        <small>{new Date(m.created_at).toLocaleString(locale)}{m.note && ` · ${m.note}`}</small></>} /></div>
    </>}
    {tab === 'Staff' && <>
      {emr.branches && <Form title="Assign staff" fields={[['user_id', 'Staff member', 'select', members.rows.filter(m => m.status === 'active').map(m => [m.user_id, person(m.user_id)])], ['branch_id', 'Branch', 'select', open]]}
        onSave={async v => {
          const old = staff.rows.find(s => s.user_id === v.user_id && s.branch_id === v.branch_id);
          if (old) await set('dcp_branch_staff', old.id, { active: true }); else await add('dcp_branch_staff', { ...v, org_id: org.id });
          staff.reload();
        }} />}
      <div className="card"><h2>{t('Staff')}</h2><List state={{ ...staff, rows: staff.rows.filter(s => s.active) }} empty="Nothing recorded yet." render={s => <>
        <strong>{person(s.user_id)}</strong><small>{br[s.branch_id]?.name}</small>
        {emr.branches && <button type="button" className="textlink" onClick={async () => { await set('dcp_branch_staff', s.id, { active: false }); staff.reload(); }}>{t('Remove')}</button>}
      </>} /></div>
    </>}
  </>;
}
