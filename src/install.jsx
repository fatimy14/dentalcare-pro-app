import { useEffect, useState } from 'react';
import { t } from './i18n.jsx';

// Chrome offers installation once, early: keep the offer until the user taps the button.
let offer = null;
const listeners = new Set();
const set = v => { offer = v; listeners.forEach(f => f(v)); };
addEventListener('beforeinstallprompt', e => { e.preventDefault(); set(e); });
addEventListener('appinstalled', () => set(null));

export function InstallButton() {
  const [ready, setReady] = useState(offer);
  useEffect(() => { listeners.add(setReady); setReady(offer); return () => listeners.delete(setReady); }, []);
  if (!ready) return null;
  return <button type="button" className="secondary install" onClick={async () => { const e = offer; set(null); await e.prompt(); }}>📲 {t('Install app')}</button>;
}
