import { supabase } from './supabase';
import { t } from './i18n.jsx';
import { check, Form, fullName, List, money, useRows } from './ui.jsx';

const categories = ['salaries', 'supplies', 'rent', 'utilities', 'equipment', 'other'];

export function Refunds({ org, manage, invoices, names }) {
  const refunds = useRows('refunds', org.id);
  const paid = invoices.rows.filter(i => Number(i.total) - Number(i.balance) - Number(i.refunded || 0) > 0);
  const numbers = Object.fromEntries(invoices.rows.map(i => [i.id, i.number]));
  return <>
    {manage && <Form title="Record refund" button="Record refund" fields={[
      ['invoice_id', 'Invoice', 'select', paid.map(i => [i.id, `${i.number} · ${fullName(names[i.patient_id])}`])],
      ['amount', 'Amount', 'number'], ['reason', 'Reason']]}
      onSave={async v => { check(await supabase.from('refunds').insert({ ...v, org_id: org.id })); refunds.reload(); invoices.reload(); }} />}
    <div className="card"><h2>{t('Refunds')}</h2><List state={refunds} empty="Nothing recorded yet." render={r => <>
      <strong>{numbers[r.invoice_id]} · {money(r.amount, org.currency)}</strong><small>{r.reason}</small></>} /></div>
  </>;
}

export function Expenses({ org, manage }) {
  const list = useRows('expenses', org.id, 'spent_on');
  return <>
    {manage && <Form title="Record expense" button="Record expense" fields={[['spent_on', 'Date spent', 'date'],
      ['category', 'Category', 'select', categories.map(c => [c, c])], ['amount', 'Amount', 'number'], ['description', 'Details', 'text?']]}
      onSave={async v => { check(await supabase.from('expenses').insert({ ...v, org_id: org.id })); list.reload(); }} />}
    <div className="card"><h2>{t('Expenses')}</h2><List state={list} empty="Nothing recorded yet." render={e => <>
      <strong>{t(e.category)} · {money(e.amount, org.currency)}</strong><small>{e.spent_on}{e.description && ` · ${e.description}`}</small></>} /></div>
  </>;
}
