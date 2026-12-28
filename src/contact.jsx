import { t } from './i18n.jsx';
// Opens the phone's own apps. Nothing is sent until the user presses send.
function international(phone, org) {
  let n = phone.replace(/[^\d+]/g, '');
  if (n.startsWith('+')) return n.slice(1);
  if (n.startsWith('00')) return n.slice(2);
  if (n.startsWith('0') && org.currency === 'NGN') return `234${n.slice(1)}`;
  return n;
}

export function Contact({ org, patient, message, reminder }) {
  if (!patient) return null;
  const hello = message || `${t('Hello {name}, this is {clinic}.', { name: patient.first_name, clinic: org.name })} `;
  const text = encodeURIComponent(hello);
  const phone = patient.phone?.replace(/[^\d+]/g, '');
  if (!phone && !patient.email) return <small>{t('No phone or email saved for this patient.')}</small>;
  return <div className="contact">
    {phone && !reminder && <a href={`tel:${phone}`}>{t('Call')}</a>}
    {phone && <a href={`https://wa.me/${international(phone, org)}?text=${text}`} target="_blank" rel="noopener noreferrer">{reminder ? t('WhatsApp reminder') : 'WhatsApp'}</a>}
    {phone && <a href={`sms:${phone}?body=${text}`}>{reminder ? t('SMS reminder') : 'SMS'}</a>}
    {patient.email && !reminder && <a href={`mailto:${patient.email}?subject=${encodeURIComponent(org.name)}&body=${text}`}>Email</a>}
  </div>;
}
