import { useCallback, useEffect, useRef, useState } from 'react';
import { locale, t } from './i18n.jsx';
import { supabase } from './supabase';
import { check } from './ui.jsx';

const BUCKET = 'chat-media';
const EXT = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'audio/webm': 'webm', 'audio/ogg': 'ogg', 'audio/mp4': 'm4a' };
export const POLL = 3000;

// Browsers only allow sound after the person has touched the page once.
let audio;
if (typeof window !== 'undefined') window.addEventListener('pointerdown', () => {
  try { audio ||= new (window.AudioContext || window.webkitAudioContext)(); audio.resume(); } catch { /* no sound */ }
});
export function ding() {
  window.dings = (window.dings || 0) + 1;
  try {
    navigator.vibrate?.(200);
    [880, 1320].forEach((f, i) => {
      const o = audio.createOscillator(), g = audio.createGain(), at = audio.currentTime + i * 0.15;
      o.frequency.value = f; g.gain.setValueAtTime(0.25, at); g.gain.exponentialRampToValueAtTime(0.001, at + 0.3);
      o.connect(g).connect(audio.destination); o.start(at); o.stop(at + 0.3);
    });
  } catch { /* no sound */ }
}

// Phone photos are far larger than a chat needs.
async function shrink(file) {
  try {
    const img = await createImageBitmap(file), k = Math.min(1, 1600 / Math.max(img.width, img.height));
    const c = document.createElement('canvas'); c.width = img.width * k; c.height = img.height * k;
    c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
    return await new Promise(done => c.toBlob(b => done(b || file), 'image/jpeg', 0.8));
  } catch { return file; }
}

function Media({ path }) {
  const [url, setUrl] = useState('');
  useEffect(() => { supabase.storage.from(BUCKET).createSignedUrl(path, 3600).then(r => setUrl(r.data?.signedUrl || '')); }, [path]);
  if (!url) return <span className="muted">…</span>;
  return /\.(webm|ogg|m4a)$/.test(path) ? <audio controls preload="metadata" src={url} />
    : <a href={url} target="_blank" rel="noreferrer"><img src={url} alt={t('Photo')} /></a>;
}

// mine: whether "my side" is the patient. load(after) returns { folder, messages } newer than that number.
export function Chat({ patientSide, load, post, onNew, visible = true }) {
  const [messages, setMessages] = useState([]);
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [recording, setRecording] = useState(false);
  const folder = useRef(''), last = useRef(0), first = useRef(true), running = useRef(false), box = useRef(null), recorder = useRef(null);

  const poll = useCallback(async () => {
    if (running.current) return;
    running.current = true;
    try {
      const r = await load(last.current);
      folder.current = r.folder;
      const fresh = r.messages.filter(m => m.seq > last.current);
      if (fresh.length) {
        last.current = Math.max(...fresh.map(m => m.seq));
        setMessages(old => [...old, ...fresh]);
        if (!first.current && fresh.some(m => m.from_patient !== patientSide)) { ding(); onNew?.(); }
      }
      first.current = false;
    } catch (e) { setError(e.message); } finally { running.current = false; }
  }, [load, patientSide, onNew]);

  useEffect(() => { poll(); const id = setInterval(poll, POLL); return () => clearInterval(id); }, [poll]);
  useEffect(() => { if (box.current) box.current.scrollTop = box.current.scrollHeight; }, [messages, visible]);
  // stop the microphone if the chat is closed while recording
  useEffect(() => () => { const r = recorder.current; if (r) { r.onstop = null; r.stream.getTracks().forEach(x => x.stop()); } }, []);

  async function send(body, file) {
    setBusy(true); setError('');
    try {
      let path = null;
      if (file) {
        const type = file.type.split(';')[0];
        if (!EXT[type]) throw new Error('This kind of file cannot be sent.');
        if (file.size > 5 * 1024 * 1024) throw new Error('The file is larger than 5 MB.');
        path = `${folder.current}/${crypto.randomUUID()}.${EXT[type]}`;
        check(await supabase.storage.from(BUCKET).upload(path, file, { contentType: type }));
      }
      await post(body, path);
      await poll();
      return true;
    } catch (e) { setError(e.message); return false; } finally { setBusy(false); }
  }

  async function submit(e) {
    e.preventDefault();
    const body = text.trim();
    if (body && !busy && await send(body)) setText('');
  }

  async function record() {
    setError('');
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      const r = new MediaRecorder(stream), chunks = [];
      r.ondataavailable = e => chunks.push(e.data);
      r.onstop = () => {
        stream.getTracks().forEach(x => x.stop());
        if (r.keep) send('🎤', new Blob(chunks, { type: (r.mimeType || chunks[0]?.type || 'audio/webm').split(';')[0] }));
        recorder.current = null; setRecording(false);
      };
      recorder.current = r; r.start(); setRecording(true);
      // two minutes is the most one message holds
      setTimeout(() => { if (r.state === 'recording') { r.keep = true; r.stop(); } }, 120000);
    } catch { setError('Allow the microphone to record a voice message.'); }
  }
  const stop = keep => { const r = recorder.current; if (r?.state === 'recording') { r.keep = keep; r.stop(); } };

  return <div className="chat" hidden={!visible}>
    <div className="chat-log" ref={box}>
      {!messages.length && <p className="muted">{t('No messages yet.')}</p>}
      {messages.map(m => <div key={m.id} className={m.from_patient === patientSide ? 'bubble mine' : 'bubble'}>
        {m.attachment && <Media path={m.attachment} />}
        {!(m.attachment && (m.body === '🎤' || m.body === '📷')) && <span>{m.body}</span>}
        <small>{new Date(m.created_at).toLocaleString(locale, { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })}</small>
      </div>)}
    </div>
    {error && <p className="notice" role="alert">{t(error)}</p>}
    {recording ? <div className="chat-bar">
      <span className="rec">● {t('Recording…')}</span>
      <button type="button" className="secondary" onClick={() => stop(false)}>{t('Cancel')}</button>
      <button type="button" className="chat-send" aria-label={t('Send')} onClick={() => stop(true)}>➤</button>
    </div> : <form className="chat-bar" onSubmit={submit}>
      <label className="chat-icon" title={t('Photo')}>📷<input type="file" accept="image/*" aria-label={t('Photo')} disabled={busy}
        onChange={async e => { const f = e.target.files[0]; e.target.value = ''; if (f) send('📷', await shrink(f)); }} /></label>
      <input value={text} maxLength={2000} placeholder={t('Message')} aria-label={t('Message')} onChange={e => setText(e.target.value)} />
      {text.trim() ? <button className="chat-send" aria-label={t('Send')} disabled={busy}>➤</button>
        : <button type="button" className="chat-send" aria-label={t('Voice message')} disabled={busy} onClick={record}>🎤</button>}
    </form>}
  </div>;
}
