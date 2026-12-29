import { t, locale } from './i18n.jsx';
import { supabase } from './supabase';
import { check, List, useRows } from './ui.jsx';

const kinds = {
  lab_requested: ['New laboratory request', 'Laboratory'], lab_released: ['Laboratory result is ready', 'Laboratory'],
  prescription: ['New prescription to dispense', 'Pharmacy'], low_medicine: ['Medicine is running low', 'Pharmacy'],
  low_item: ['Supplies are running low', 'Inventory'],
};

export function Notifications({ org, onRead }) {
  const notes = useRows('dcp_notifications', org.id);
  const reads = useRows('dcp_notification_reads', org.id);
  const seen = new Set(reads.rows.map(r => r.notification_id));
  const unread = notes.rows.filter(n => !seen.has(n.id));
  const mark = async list => {
    check(await supabase.from('dcp_notification_reads').insert(list.map(n => ({ org_id: org.id, notification_id: n.id }))));
    await reads.reload();
    onRead?.();
  };
  return <div className="card"><h2>{t('Notifications')}</h2>
    {unread.length > 1 && <button type="button" className="textlink" onClick={() => mark(unread)}>{t('Mark all as read')}</button>}
    <List state={notes} empty="No notifications yet." render={n => <>
      <strong>{!seen.has(n.id) && `● ${t('New')} · `}{t(kinds[n.kind]?.[0] || n.kind)}{n.detail && `: ${n.detail}`}</strong>
      <small>{new Date(n.created_at).toLocaleString(locale)}</small>
      {kinds[n.kind] && <button type="button" className="textlink" onClick={() => { location.hash = `#/${kinds[n.kind][1]}`; }}>{t('Open')}</button>}
      {!seen.has(n.id) && <button type="button" className="textlink" onClick={() => mark([n])}>{t('Mark as read')}</button>}
    </>} /></div>;
}
