import { useState } from 'react';
import { t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form, fullName, List, money, useRows, when } from './ui.jsx';

const add = async (table, row) => check(await supabase.from(table).insert(row));
const rpc = async (name, args) => check(await supabase.rpc(name, args));
const byId = rows => Object.fromEntries(rows.map(r => [r.id, r]));
const words = s => t(s.replaceAll('_', ' '));
const patientOptions = rows => rows.map(p => [p.id, `${fullName(p)} (${p.mrn})`]);
const today = () => new Date().toISOString().slice(0, 10);

function Tabs({ names, tab, setTab }) {
  return <div className="tabs">{names.map(x => <button type="button" key={x} className={tab === x ? 'tab active' : 'tab'} onClick={() => setTab(x)}>{t(x)}</button>)}</div>;
}

// Runs a database function, shows its error on the page, then reloads.
function useAction(reload) {
  const [error, setError] = useState('');
  const run = async (name, args) => {
    setError('');
    try { await rpc(name, args); } catch (e) { setError(t(e.message)); }
    reload();
  };
  return [error && <p className="notice" role="alert">{error}</p>, run];
}

export function Pharmacy({ org, emr }) {
  const [tab, setTab] = useState('Prescriptions');
  const patients = useRows('patients', org.id);
  const medicines = useRows('dcp_medicines', org.id);
  const batches = useRows('dcp_batches', org.id, 'expiry', true);
  const rx = useRows('dcp_prescriptions', org.id);
  const reload = () => { batches.reload(); rx.reload(); };
  const [error, run] = useAction(reload);
  const med = byId(medicines.rows), pat = byId(patients.rows);
  const medName = id => med[id] ? [med[id].name, med[id].strength].filter(Boolean).join(' ') : '—';
  const medOptions = medicines.rows.map(m => [m.id, medName(m.id)]);
  const usable = id => batches.rows.filter(b => b.medicine_id === id && b.quantity > 0 && b.expiry > today());
  const stock = id => usable(id).reduce((s, b) => s + b.quantity, 0);
  return <>
    <Tabs names={['Prescriptions', 'Medicine stock']} tab={tab} setTab={setTab} />
    {error}
    {tab === 'Prescriptions' && <>
      {emr.prescribe && <Form title="New prescription" fields={[['patient_id', 'Patient', 'select', patientOptions(patients.rows)],
        ['medicine_id', 'Medicine', 'select', medOptions], ['dosage', 'Dose'], ['route', 'How to take it', 'text?'], ['frequency', 'How often'],
        ['duration', 'For how long', 'text?'], ['quantity', 'Quantity', 'number'], ['instructions', 'Instructions', 'textarea?']]}
        onSave={async v => { await add('dcp_prescriptions', { ...v, org_id: org.id }); rx.reload(); }} />}
      <div className="card"><h2>{t('Prescriptions')}</h2><List state={rx} empty="Nothing recorded yet." render={p => {
        const open = p.status === 'pending' || p.status === 'partial';
        return <>
          <strong>{fullName(pat[p.patient_id])} · {medName(p.medicine_id)}</strong>
          <small>{[p.dosage, p.route, p.frequency, p.duration].filter(Boolean).join(' · ')}</small>
          {p.instructions && <small className="pre">{p.instructions}</small>}
          <small>{words(p.status)} · {p.dispensed}/{p.quantity} · {when(p.created_at)}</small>
          {open && emr.pharmacy && (usable(p.medicine_id).length
            ? <Form title="Dispense" button="Dispense" fields={[['batch', 'Batch', 'select', usable(p.medicine_id).map(b => [b.id, `${b.batch_no} · ${b.expiry} · ${b.quantity}`])], ['qty', 'Quantity', 'number']]}
                onSave={async v => { await rpc('dcp_dispense', { p_prescription: p.id, p_batch: v.batch, p_qty: Number(v.qty) }); reload(); }} />
            : <p className="notice">{t('No usable stock for this medicine.')}</p>)}
          {p.status === 'pending' && emr.prescribe && <button type="button" className="secondary" onClick={() => confirm(t('Cancel this prescription?')) && run('dcp_cancel_prescription', { p_id: p.id })}>{t('Cancel')}</button>}
        </>;
      }} /></div>
    </>}
    {tab === 'Medicine stock' && <>
      {emr.pharmacy && <><Form title="Register medicine" fields={[['name', 'Name'], ['strength', 'Strength', 'text?'], ['category', 'Category', 'text?'], ['reorder_level', 'Low stock level', 'number'], ['price', 'Selling price', 'number?']]}
          onSave={async v => { await add('dcp_medicines', { ...v, org_id: org.id }); medicines.reload(); }} />
        <Form title="Receive stock" fields={[['medicine_id', 'Medicine', 'select', medOptions], ['batch_no', 'Batch number'], ['expiry', 'Expiry date', 'date'], ['received', 'Quantity', 'number'], ['cost', 'Purchase price', 'number?'], ['supplier', 'Supplier', 'text?']]}
          onSave={async v => { await add('dcp_batches', { ...v, org_id: org.id }); batches.reload(); }} /></>}
      <div className="card"><h2>{t('Medicine stock')}</h2><List state={medicines} empty="Nothing recorded yet." render={m => <>
        <strong>{medName(m.id)}: {stock(m.id)}</strong>
        {m.price != null && <small>{money(m.price, org.currency)}</small>}
        {stock(m.id) <= m.reorder_level && <p className="notice">{t('Low stock')}</p>}
        {batches.rows.filter(b => b.medicine_id === m.id && b.quantity > 0).map(b => <small key={b.id}>{b.batch_no} · {b.expiry} · {b.quantity}{b.expiry <= today() ? ` · ${t('Expired')}` : ''}</small>)}
      </>} /></div>
    </>}
  </>;
}

const nextStep = { requested: ['accepted', 'Accept request'], accepted: ['sample_collected', 'Sample collected'], sample_collected: ['processing', 'Start processing'],
  results_entered: ['verified', 'Verify result'], verified: ['released', 'Release result'] };

export function Laboratory({ org, emr }) {
  const [tab, setTab] = useState('Test requests');
  const patients = useRows('patients', org.id);
  const tests = useRows('dcp_lab_tests', org.id);
  const orders = useRows('dcp_lab_orders', org.id);
  const [error, run] = useAction(orders.reload);
  const test = byId(tests.rows), pat = byId(patients.rows);
  return <>
    <Tabs names={['Test requests', 'Test list']} tab={tab} setTab={setTab} />
    {error}
    {tab === 'Test requests' && <>
      {emr.lab_order && <Form title="Request a test" fields={[['patient_id', 'Patient', 'select', patientOptions(patients.rows)],
        ['test_id', 'Test', 'select', tests.rows.map(x => [x.id, x.name])], ['clinical_note', 'Notes', 'textarea?']]}
        onSave={async v => { await add('dcp_lab_orders', { ...v, org_id: org.id }); orders.reload(); }} />}
      <div className="card"><h2>{t('Test requests')}</h2><List state={orders} empty="Nothing recorded yet." render={o => {
        const x = test[o.test_id] || {}, step = nextStep[o.status];
        const allowed = step && (step[0] === 'verified' || step[0] === 'released' ? emr.lab_verify : emr.lab_work);
        return <>
          <strong>{fullName(pat[o.patient_id])} · {x.name}</strong>
          <small>{words(o.status)} · {when(o.created_at)}</small>
          {o.clinical_note && <small className="pre">{o.clinical_note}</small>}
          {o.result && <small><b>{t('Result')}:</b> {o.result} {x.unit} {(x.ref_low != null || x.ref_high != null) && `(${x.ref_low ?? ''} – ${x.ref_high ?? ''})`} {o.abnormal && <b> · {t('Outside normal range')}</b>}</small>}
          {o.result_note && <small className="pre">{o.result_note}</small>}
          {o.status === 'processing' && emr.lab_work && <Form title="Enter result" fields={[['result', 'Result'], ['note', 'Notes', 'textarea?']]}
            onSave={async v => { await rpc('dcp_lab_advance', { p_order: o.id, p_status: 'results_entered', p_result: v.result, p_note: v.note }); orders.reload(); }} />}
          {allowed && <button type="button" className="secondary" onClick={() => run('dcp_lab_advance', { p_order: o.id, p_status: step[0] })}>{t(step[1])}</button>}
          {!['verified', 'released', 'cancelled'].includes(o.status) && (emr.lab_work || emr.lab_order) && <button type="button" className="secondary" onClick={() => confirm(t('Cancel this test request?')) && run('dcp_lab_advance', { p_order: o.id, p_status: 'cancelled' })}>{t('Cancel')}</button>}
        </>;
      }} /></div>
    </>}
    {tab === 'Test list' && <>
      {emr.lab_work && <Form title="Add a test" fields={[['name', 'Name'], ['category', 'Category', 'text?'], ['unit', 'Unit', 'text?'], ['ref_low', 'Normal from', 'text?'], ['ref_high', 'Normal to', 'text?'], ['price', 'Price', 'number?'], ['preparation', 'Preparation instructions', 'textarea?']]}
        onSave={async v => { await add('dcp_lab_tests', { ...v, org_id: org.id }); tests.reload(); }} />}
      <div className="card"><h2>{t('Test list')}</h2><List state={tests} empty="Nothing recorded yet." render={x => <>
        <strong>{x.name}</strong><small>{[x.category, x.unit, x.price != null && money(x.price, org.currency)].filter(Boolean).join(' · ')}</small>
        {x.preparation && <small className="pre">{x.preparation}</small>}</>} /></div>
    </>}
  </>;
}

const itemCategories = [['medical', 'Medical supplies'], ['dental', 'Dental supplies'], ['consumable', 'Consumables'], ['other', 'Other']];
const equipmentStatus = [['working', 'Working'], ['needs_service', 'Needs service'], ['out_of_service', 'Out of service']];

function Orders({ org, emr, items }) {
  const orders = useRows('purchase_orders', org.id);
  const [error, run] = useAction(() => { orders.reload(); items.reload(); });
  const item = byId(items.rows);
  return <>
    {error}
    {emr.stock && <Form title="New purchase order" fields={[['item_id', 'Item', 'select', items.rows.map(i => [i.id, i.name])], ['supplier', 'Supplier'], ['quantity', 'Quantity', 'number'], ['unit_cost', 'Purchase price', 'number?']]}
      onSave={async v => { await add('purchase_orders', { ...v, org_id: org.id }); orders.reload(); }} />}
    <div className="card"><h2>{t('Purchase orders')}</h2><List state={orders} empty="Nothing recorded yet." render={o => <>
      <strong>{item[o.item_id]?.name}: {Number(o.quantity)} · {o.supplier}</strong>
      <small>{words(o.status)} · {when(o.created_at)}{o.unit_cost != null && ` · ${money(o.unit_cost, org.currency)}`}</small>
      {o.status === 'ordered' && emr.stock && <>
        <button type="button" className="secondary" onClick={() => confirm(t('Mark as received and add to stock?')) && run('po_close', { p_id: o.id, p_receive: true })}>{t('Received')}</button>
        <button type="button" className="textlink" onClick={() => confirm(t('Cancel this order?')) && run('po_close', { p_id: o.id, p_receive: false })}>{t('Cancel')}</button></>}
    </>} /></div>
  </>;
}

export function Inventory({ org, emr }) {
  const [tab, setTab] = useState('Supplies');
  const items = useRows('dcp_items', org.id);
  const equipment = useRows('dcp_equipment', org.id);
  const service = useRows('dcp_maintenance', org.id, 'done_on', false);
  const [error, setError] = useState('');
  async function setStatus(e, status) {
    setError('');
    const r = await supabase.from('dcp_equipment').update({ status }).eq('id', e.id).select('id');
    if (r.error || !r.data.length) setError(t('You do not have permission to change this.'));
    equipment.reload();
  }
  return <>
    <Tabs names={['Supplies', 'Purchase orders', 'Equipment']} tab={tab} setTab={setTab} />
    {error && <p className="notice">{error}</p>}
    {tab === 'Supplies' && <>
      {emr.stock && <Form title="Register item" fields={[['name', 'Name'], ['category', 'Category', 'select', itemCategories], ['unit', 'Unit', 'text?'], ['reorder_level', 'Low stock level', 'number'], ['expiry', 'Expiry date', 'date?'], ['supplier', 'Supplier', 'text?']]}
        onSave={async v => { await add('dcp_items', { ...v, org_id: org.id }); items.reload(); }} />}
      {emr.stock_use && <Form title="Record stock movement" fields={[['item', 'Item', 'select', items.rows.map(i => [i.id, `${i.name} · ${i.quantity}`])],
        ['reason', 'Type', 'select', emr.stock ? [['usage', 'Used'], ['purchase', 'Bought'], ['adjustment', 'Correction: add']] : [['usage', 'Used']]],
        ['qty', 'Quantity', 'number'], ['cost', 'Purchase price', 'number?'], ['note', 'Notes', 'text?']]}
        onSave={async v => { await rpc('dcp_move_item', { p_item: v.item, p_change: v.reason === 'usage' ? -Number(v.qty) : Number(v.qty), p_reason: v.reason, p_cost: v.cost, p_note: v.note }); items.reload(); }} />}
      <div className="card"><h2>{t('Supplies')}</h2><List state={items} empty="Nothing recorded yet." render={i => <>
        <strong>{i.name}: {Number(i.quantity)} {i.unit}</strong>
        <small>{[t(Object.fromEntries(itemCategories)[i.category]), i.supplier, i.expiry].filter(Boolean).join(' · ')}</small>
        {Number(i.quantity) <= Number(i.reorder_level) && <p className="notice">{t('Low stock')}</p>}
        {i.expiry && i.expiry <= today() && <p className="notice">{t('Expired')}</p>}
      </>} /></div>
    </>}
    {tab === 'Purchase orders' && <Orders org={org} emr={emr} items={items} />}
    {tab === 'Equipment' && <>
      {emr.stock && <Form title="Register equipment" fields={[['name', 'Name'], ['serial_no', 'Serial number', 'text?'], ['location', 'Location', 'text?'], ['purchased_on', 'Purchase date', 'date?'], ['next_service_on', 'Next service date', 'date?']]}
        onSave={async v => { await add('dcp_equipment', { ...v, org_id: org.id }); equipment.reload(); }} />}
      <div className="card"><h2>{t('Equipment')}</h2><List state={equipment} empty="Nothing recorded yet." render={e => <>
        <strong>{e.name}</strong><small>{[e.serial_no, e.location].filter(Boolean).join(' · ')}</small>
        {e.next_service_on && <small>{t('Next service date')}: {e.next_service_on}</small>}
        <select aria-label={t('Status')} value={e.status} disabled={!emr.stock} onChange={ev => setStatus(e, ev.target.value)}>
          {equipmentStatus.map(([v, label]) => <option key={v} value={v}>{t(label)}</option>)}</select>
        {service.rows.filter(m => m.equipment_id === e.id).map(m => <small key={m.id}>{m.done_on}: {m.details}{m.cost != null && ` · ${money(m.cost, org.currency)}`}</small>)}
        {emr.stock && <details><summary>{t('Record a service')}</summary><Form title="Record a service" fields={[['done_on', 'Date', 'date'], ['details', 'Details', 'textarea'], ['cost', 'Cost', 'number?']]}
          onSave={async v => { await add('dcp_maintenance', { ...v, org_id: org.id, equipment_id: e.id }); service.reload(); }} /></details>}
      </>} /></div>
    </>}
  </>;
}
