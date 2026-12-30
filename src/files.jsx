import { useState } from 'react';
import { t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form, fullName, List, useRows, when } from './ui.jsx';

const BUCKET = 'clinical-files';
const types = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'application/pdf': 'pdf' };
const kinds = [['xray', 'X-ray'], ['photo', 'Photo'], ['report', 'Report'], ['other', 'Other']];

export function PatientFiles({ org }) {
  const patients = useRows('patients', org.id);
  const files = useRows('patient_files', org.id);
  const [patient, setPatient] = useState('');
  const [link, setLink] = useState(null);
  const [error, setError] = useState('');

  // The bucket is private: each viewing link is made on request and stops working after a minute.
  async function view(f) {
    setError(''); setLink(null);
    const r = await supabase.storage.from(BUCKET).createSignedUrl(f.path, 60);
    if (r.error) setError(r.error.message); else setLink({ id: f.id, url: r.data.signedUrl });
  }

  return <>
    <label>{t('Patient')}<select value={patient} onChange={e => { setPatient(e.target.value); setLink(null); }}><option value="">—</option>
      {patients.rows.map(p => <option key={p.id} value={p.id}>{fullName(p)} ({p.mrn})</option>)}</select></label>
    {patient && <>
      <Upload key={patient} org={org} patient={patient} done={files.reload} />
      {error && <p className="notice" role="alert">{t(error)}</p>}
      <div className="card"><h2>{t('Patient files')}</h2>
        <List state={{ ...files, rows: files.rows.filter(f => f.patient_id === patient) }} empty="Nothing recorded yet." render={f => <>
          <strong>{f.name}</strong><small>{t(Object.fromEntries(kinds)[f.kind])} · {when(f.created_at)}</small>
          {link?.id === f.id ? <a className="textlink" href={link.url} target="_blank" rel="noreferrer">{t('Open file')}</a>
            : <button type="button" className="textlink" onClick={() => view(f)}>{t('View')}</button>}
        </>} /></div>
    </>}
  </>;
}

function Upload({ org, patient, done }) {
  const [file, setFile] = useState(null);
  return <>
    <label>{t('File (photo or PDF, up to 10 MB)')}<input type="file" accept={Object.keys(types).join(',')} onChange={e => setFile(e.target.files[0] || null)} /></label>
    <Form title="Upload file" button="Upload" fields={[['kind', 'Type', 'select', kinds], ['name', 'Name', 'text?']]}
      onSave={async v => {
        if (!file) throw new Error('Choose a file first.');
        if (!types[file.type]) throw new Error('Only JPG, PNG, WEBP or PDF files.');
        if (file.size > 10 * 1024 * 1024) throw new Error('The file is larger than 10 MB.');
        const path = `${org.id}/${patient}/${crypto.randomUUID()}.${types[file.type]}`;
        check(await supabase.storage.from(BUCKET).upload(path, file, { contentType: file.type }));
        check(await supabase.from('patient_files').insert({ org_id: org.id, patient_id: patient, path, name: (v.name || file.name).slice(0, 200), kind: v.kind, size: file.size }));
        done();
      }} />
    <p className="fine">{t('Files become part of the medical record and cannot be deleted here.')}</p>
  </>;
}
