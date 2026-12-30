import { useCallback, useEffect, useState } from 'react';
import { t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form } from './ui.jsx';

const verify = async (factorId, code) => check(await supabase.auth.mfa.challengeAndVerify({ factorId, code: code.replace(/\s/g, '') }));
const verified = async () => (check(await supabase.auth.mfa.listFactors()).totp || []).find(f => f.status === 'verified');

// Shown after the password, for accounts that have an authenticator app.
export function MfaChallenge({ done }) {
  return <main className="auth-wrap"><div>
    <Form title="Enter your 6-digit code" button="Verify" fields={[['code', 'Code from your authenticator app']]}
      onSave={async v => { const f = await verified(); if (f) await verify(f.id, v.code); done(); }} />
    <button className="textlink" onClick={() => supabase.auth.signOut()}>{t('Sign out')}</button>
  </div></main>;
}

export function MfaSettings() {
  const [on, setOn] = useState(null);
  const [setup, setSetup] = useState(null);
  const [error, setError] = useState('');
  const load = useCallback(async () => {
    try { setOn(await verified() || false); } catch (e) { setError(e.message); }
  }, []);
  useEffect(() => { load(); }, [load]);

  async function start() {
    setError('');
    try {
      // an abandoned earlier attempt would block a new one
      const list = check(await supabase.auth.mfa.listFactors()).all || [];
      for (const f of list.filter(x => x.status !== 'verified')) check(await supabase.auth.mfa.unenroll({ factorId: f.id }));
      setSetup(check(await supabase.auth.mfa.enroll({ factorType: 'totp' })));
    } catch (e) { setError(e.message); }
  }

  async function remove() {
    if (!confirm(t('Turn off two-step sign-in?'))) return;
    setError('');
    try { check(await supabase.auth.mfa.unenroll({ factorId: on.id })); await load(); }
    catch (e) { setError(e.message); }
  }

  if (on === null) return error ? <p className="notice">{t(error)}</p> : null;
  return <div className="card"><h2>{t('Two-step sign-in')}</h2>
    {error && <p className="notice" role="alert">{t(error)}</p>}
    {on ? <><p className="notice ok">{t('On. A code from your authenticator app is needed to sign in.')}</p>
      <button type="button" className="secondary" onClick={remove}>{t('Turn off')}</button></>
      : !setup ? <><p className="muted">{t('Protect your account with a code from an app such as Google Authenticator.')}</p>
        <button type="button" className="secondary" onClick={start}>{t('Set up')}</button></>
      : <>
        <p>{t('In your authenticator app choose “Enter a setup key” and type this key, or scan the picture from another screen.')}</p>
        <input readOnly value={setup.totp.secret} onFocus={e => e.target.select()} />
        <img src={setup.totp.qr_code} alt="QR" width="180" height="180" style={{ background: '#fff' }} />
        <p className="fine">{t('Keep your phone safe. If you lose it, the account owner must remove this in Supabase.')}</p>
        <Form title="Confirm" button="Verify" fields={[['code', 'Code from your authenticator app']]}
          onSave={async v => { await verify(setup.id, v.code); setSetup(null); await load(); }} />
      </>}
  </div>;
}
