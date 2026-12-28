import { useCallback, useEffect, useState } from 'react';
import { locale, t } from './i18n.jsx';
import { supabase } from './supabase';

export const check = r => { if (r.error) throw r.error; return r.data; };
export const fullName = p => p ? `${p.first_name} ${p.last_name}` : '—';
export const when = v => v ? new Date(v).toLocaleString(locale, { dateStyle: 'medium', timeStyle: 'short' }) : '—';
export const money = (v, c) => `${c || ''} ${Number(v || 0).toLocaleString(undefined, { minimumFractionDigits: 2 })}`.trim();
export const code = prefix => `${prefix}-${crypto.getRandomValues(new Uint32Array(1))[0].toString(36).toUpperCase()}`;

export function useRows(table, orgId, order = 'created_at', ascending = false) {
  const [state, set] = useState({ rows: [], loading: true, error: '' });
  const reload = useCallback(async () => {
    const r = await supabase.from(table).select('*').eq('org_id', orgId).order(order, { ascending }).limit(1000);
    set({ rows: r.data || [], loading: false, error: r.error?.message || '' });
  }, [table, orgId, order, ascending]);
  useEffect(() => { reload(); }, [reload]);
  return { ...state, reload };
}

// fields: [name, label, type, options]. A type ending in "?" is optional.
export function Form({ title, fields, initial = {}, button = 'Save', onSave }) {
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState(null);
  async function submit(e) {
    e.preventDefault();
    const form = e.currentTarget;
    const values = {};
    for (const [k, v] of new FormData(form)) values[k] = v.trim() === '' ? null : v.trim();
    setBusy(true); setMsg(null);
    try { await onSave(values); form.reset(); setMsg({ ok: true, text: t('Saved.') }); }
    catch (err) { setMsg({ text: t(err.message || 'Something went wrong.') }); }
    finally { setBusy(false); }
  }
  return <form className="card" onSubmit={submit}>
    <h2>{t(title)}</h2>
    {fields.map(([name, label, type = 'text', options]) => {
      const required = !type.endsWith('?'), kind = type.replace('?', '');
      const props = { name, required, defaultValue: initial[name] ?? '' };
      return <label key={name}>{t(label)}
        {kind === 'select'
          ? <select {...props}><option value="">—</option>{options.map(o => <option key={o[0]} value={o[0]}>{t(o[1])}</option>)}</select>
          : kind === 'textarea'
          ? <textarea {...props} rows={3} />
          : <input {...props} type={kind} {...(kind === 'number' ? { min: 0, step: '0.01' } : {})} />}
      </label>;
    })}
    <button className="primary full" disabled={busy}>{t(busy ? 'Saving…' : button)}</button>
    {msg && <p className={msg.ok ? 'notice ok' : 'notice'} role="status">{msg.text}</p>}
  </form>;
}

export function List({ state, empty, render }) {
  if (state.loading) return <p className="muted">{t('Loading…')}</p>;
  if (state.error) return <p className="notice" role="alert">{state.error}</p>;
  if (!state.rows.length) return <p className="muted">{t(empty)}</p>;
  return <div className="rows">{state.rows.map(r => <div className="row-item" key={r.id}>{render(r)}</div>)}</div>;
}
