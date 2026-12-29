import { useState } from 'react';
import { t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form, fullName, List, money, useRows } from './ui.jsx';

const add = async (table, row) => check(await supabase.from(table).insert(row));
const byId = rows => Object.fromEntries(rows.map(r => [r.id, r]));
const next = { draft: [['submitted', 'Mark as submitted']], submitted: [['approved', 'Approve'], ['rejected', 'Reject']], approved: [['paid', 'Record payment']] };
const statusName = { draft: 'Draft', submitted: 'Submitted', approved: 'Approved', rejected: 'Rejected', paid: 'Paid' };

export function Insurance({ org, emr }) {
  const [tab, setTab] = useState('Claims');
  const patients = useRows('patients', org.id);
  const insurers = useRows('dcp_insurers', org.id);
  const policies = useRows('dcp_policies', org.id);
  const claims = useRows('dcp_claims', org.id);
  const pat = byId(patients.rows), ins = byId(insurers.rows), pol = byId(policies.rows);
  const cash = v => money(v, org.currency);
  const policyName = p => `${fullName(pat[p.patient_id])} · ${ins[p.insurer_id]?.name || ''} · ${p.policy_no}`;
  const advance = async (c, status, v = {}) => {
    check(await supabase.rpc('dcp_claim_advance', { p_claim: c.id, p_status: status, p_amount: v.amount ? Number(v.amount) : null, p_note: v.note || null }))
    claims.reload();
  };
  return <>
    <div className="tabs">{['Claims', 'Policies', 'Insurers'].map(x => <button type="button" key={x} className={tab === x ? 'tab active' : 'tab'} onClick={() => setTab(x)}>{t(x)}</button>)}</div>
    {tab === 'Claims' && <>
      {emr.claims && <Form title="New claim" fields={[['policy_id', 'Policy', 'select', policies.rows.map(p => [p.id, policyName(p)])], ['service_date', 'Date of service', 'date'], ['description', 'Service given', 'textarea'], ['total', 'Total amount', 'number']]}
        onSave={async v => { await add('dcp_claims', { ...v, patient_id: pol[v.policy_id].patient_id, org_id: org.id }); claims.reload(); }} />}
      <div className="card"><h2>{t('Claims')}</h2><List state={claims} empty="Nothing recorded yet." render={c => <>
        <strong>{fullName(pat[c.patient_id])} · {cash(c.total)}</strong>
        <small className="pre">{c.service_date} · {c.description}</small>
        <small>{t('Insurer pays')}: {cash(c.insurer_amount)} · {t('Patient pays')}: {cash(c.patient_amount)}</small>
        <small>{t(statusName[c.status])}{c.approved_amount != null && ` · ${t('Approved')}: ${cash(c.approved_amount)}`}{c.paid_amount != null && ` · ${t('Paid')}: ${cash(c.paid_amount)}`}</small>
        {c.decision_note && <small className="pre">{c.decision_note}</small>}
        {emr.claims && (next[c.status] || []).map(([status, label]) => <details key={status}><summary>{t(label)}</summary>
          <Form title={label} fields={status === 'approved' || status === 'paid' ? [['amount', 'Amount', 'number'], ['note', 'Notes', 'text?']] : [['note', 'Notes', 'text?']]}
            onSave={v => advance(c, status, v)} /></details>)}
      </>} /></div>
    </>}
    {tab === 'Policies' && <>
      {emr.policy && <Form title="Add patient policy" fields={[['patient_id', 'Patient', 'select', patients.rows.map(p => [p.id, `${fullName(p)} (${p.mrn})`])], ['insurer_id', 'Insurer', 'select', insurers.rows.map(i => [i.id, i.name])],
        ['policy_no', 'Policy number'], ['coverage_percent', 'Percentage covered', 'number'], ['valid_from', 'Valid from', 'date'], ['valid_to', 'Valid until', 'date']]}
        onSave={async v => { await add('dcp_policies', { ...v, org_id: org.id }); policies.reload(); }} />}
      <div className="card"><h2>{t('Policies')}</h2><List state={policies} empty="Nothing recorded yet." render={p => <>
        <strong>{policyName(p)}</strong><small>{Number(p.coverage_percent)}% · {p.valid_from} – {p.valid_to}</small></>} /></div>
    </>}
    {tab === 'Insurers' && <>
      {emr.claims && <Form title="Add insurer" fields={[['name', 'Name'], ['phone', 'Phone', 'tel?'], ['email', 'Email', 'email?']]}
        onSave={async v => { await add('dcp_insurers', { ...v, org_id: org.id }); insurers.reload(); }} />}
      <div className="card"><h2>{t('Insurers')}</h2><List state={insurers} empty="Nothing recorded yet." render={i => <>
        <strong>{i.name}</strong><small>{[i.phone, i.email].filter(Boolean).join(' · ')}</small></>} /></div>
    </>}
  </>;
}
