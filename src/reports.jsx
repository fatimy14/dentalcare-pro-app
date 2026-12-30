import { useEffect, useState } from 'react';
import { t } from './i18n.jsx';
import { money, useRows } from './ui.jsx';
import { supabase } from './supabase';

// Spreadsheet programs run cells that start with = + - @, so those get a leading apostrophe.
export function toCsv(rows, columns) {
  const cell = v => {
    let s = v == null ? '' : String(v);
    if (/^[=+\-@\t\r]/.test(s) && !/^-?\d+(\.\d+)?$/.test(s)) s = `'${s}`;
    return `"${s.replaceAll('"', '""')}"`;
  };
  return [columns.map(cell), ...rows.map(r => columns.map(c => cell(r[c])))].map(r => r.join(',')).join('\r\n');
}

function download(name, rows, columns) {
  const url = URL.createObjectURL(new Blob(['\ufeff', toCsv(rows, columns)], { type: 'text/csv;charset=utf-8' }));
  const a = Object.assign(document.createElement('a'), { href: url, download: `${name}-${new Date().toISOString().slice(0, 10)}.csv` });
  a.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

function Export({ label, table, org, columns, order }) {
  const data = useRows(table, org.id, order);
  return <>
    {data.error && <p className="notice">{data.error}</p>}
    <button type="button" className="secondary" disabled={data.loading || !data.rows.length} onClick={() => download(table.replace('dcp_', ''), data.rows, columns)}>{t(label)} ({data.rows.length})</button>
  </>;
}

// Days are counted in the viewer's own time zone, not UTC.
const periodKey = (value, length) => {
  const d = new Date(value), two = n => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`.slice(0, length);
};

function Summary({ org }) {
  const [period, setPeriod] = useState('Monthly');
  const invoices = useRows('invoices', org.id);
  const expenses = useRows('expenses', org.id, 'spent_on');
  const groups = {}, length = { Daily: 10, Monthly: 7, Yearly: 4 }[period];
  const group = k => groups[k] ||= { total: 0, balance: 0, refunded: 0, spent: 0 };
  for (const i of invoices.rows) {
    const g = group(periodKey(i.created_at, length));
    g.total += Number(i.total); g.balance += Number(i.balance); g.refunded += Number(i.refunded || 0);
  }
  // spent_on is already a calendar date, so it is not shifted by time zone
  for (const e of expenses.rows) group(String(e.spent_on).slice(0, length)).spent += Number(e.amount);
  return <div className="card print-area"><h2>{t('Invoice summary')}: {org.name}</h2>
    <div className="tabs no-print">{['Daily', 'Monthly', 'Yearly'].map(x => <button type="button" key={x} className={period === x ? 'tab active' : 'tab'} onClick={() => setPeriod(x)}>{t(x)}</button>)}</div>
    {invoices.error && <p className="notice">{invoices.error}</p>}
    {Object.keys(groups).sort().reverse().map(k => <p key={k}><strong>{k}</strong><br />
      <small>{t('Invoiced')}: {money(groups[k].total, org.currency)} · {t('Collected')}: {money(groups[k].total - groups[k].balance - groups[k].refunded, org.currency)} · {t('Outstanding')}: {money(groups[k].balance, org.currency)}</small><br />
      <small>{t('Expenses')}: {money(groups[k].spent, org.currency)} · {t('Net')}: {money(groups[k].total - groups[k].balance - groups[k].refunded - groups[k].spent, org.currency)}</small></p>)}
    {!Object.keys(groups).length && <p className="muted">{t('Nothing recorded yet.')}</p>}
    {expenses.error && <p className="notice">{expenses.error}</p>}
    <p className="muted">{t('Based on the latest 1,000 records that your role can see.')}</p>
    <button type="button" className="secondary no-print" onClick={() => window.print()}>{t('Print or save as PDF')}</button>
  </div>;
}

function ByDoctor({ org }) {
  const [month, setMonth] = useState(() => periodKey(new Date(), 7));
  const appointments = useRows('appointments', org.id, 'start_at');
  const [doctors, setDoctors] = useState([]);
  useEffect(() => { supabase.rpc('clinic_doctors', { o: org.id }).then(r => setDoctors(r.data || [])); }, [org.id]);
  const rows = appointments.rows.filter(a => periodKey(a.start_at, 7) === month);
  const groups = {};
  rows.forEach(a => {
    const g = groups[a.doctor_id || ''] ||= { all: 0, completed: 0, missed: 0 };
    g.all++; if (a.status === 'completed') g.completed++; if (a.status === 'no_show') g.missed++;
  });
  const name = id => doctors.find(d => d.id === id)?.name || t('No doctor chosen');
  return <div className="card"><h2>{t('Appointments by doctor')}</h2>
    <label>{t('Month')}<input type="month" value={month} onChange={e => setMonth(e.target.value)} /></label>
    {appointments.error && <p className="notice">{appointments.error}</p>}
    {Object.entries(groups).map(([id, g]) => <p key={id}><strong>{name(id)}</strong><br />
      <small>{t('Appointments')}: {g.all} · {t('completed')}: {g.completed} · {t('no_show')}: {g.missed}</small></p>)}
    {!rows.length && <p className="muted">{t('Nothing recorded yet.')}</p>}
  </div>;
}

// Each button is mounted only for a role that may read that table.
export function ReportExports({ org, emr }) {
  return <>
    <Summary org={org} />
    <ByDoctor org={org} />
    <div className="card"><h2>{t('Download for Excel (CSV)')}</h2>
      <Export label="Patients" table="patients" org={org} columns={['mrn', 'first_name', 'last_name', 'phone', 'created_at']} />
      <Export label="Appointments" table="appointments" org={org} columns={['start_at', 'end_at', 'status', 'reason']} />
      <Export label="Invoices" table="invoices" org={org} columns={['number', 'created_at', 'currency', 'total', 'balance', 'status']} />
      {emr.rx_read && <><Export label="Medicine stock" table="dcp_batches" org={org} columns={['batch_no', 'expiry', 'received', 'quantity', 'cost', 'supplier']} />
        <Export label="Stock movements" table="dcp_stock_moves" org={org} columns={['created_at', 'batch_id', 'change', 'reason']} /></>}
      {emr.lab_read && <Export label="Test requests" table="dcp_lab_orders" org={org} columns={['created_at', 'status', 'result', 'abnormal', 'released_at']} />}
      {emr.stock_read && <Export label="Supplies" table="dcp_items" org={org} columns={['name', 'category', 'quantity', 'unit', 'reorder_level', 'expiry', 'supplier']} />}
      {emr.insurance_read && <Export label="Claims" table="dcp_claims" org={org} columns={['service_date', 'description', 'total', 'insurer_amount', 'patient_amount', 'approved_amount', 'paid_amount', 'status']} />}
    </div>
  </>;
}
