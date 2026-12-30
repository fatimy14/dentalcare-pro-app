import { useEffect, useState } from 'react';
import { lang, t } from './i18n.jsx';

// Legal text. English is the official version; Hausa is a translation.
// Have a Nigerian data-protection lawyer review it before real patient data is stored.
const UPDATED = '30/12/2026';
const CONTACT = 'WhatsApp +234 701 409 0661';

const docs = {
  'Privacy Policy': {
    en: [
      ['Who we are', `DentalCare Pro is a clinic management app for dental clinics and dental hospitals. Contact us: ${CONTACT}.`],
      ['Who is responsible for patient data', 'Your clinic decides what patient information to record and why, so your clinic is the data controller. We process it on your clinic’s behalf. Your clinic must have a lawful basis, such as the patient’s consent where required, and must tell patients how their information is used. Patients should send requests about their records to their clinic.'],
      ['What is stored', 'Account details (name, email, phone); clinic details; and what your clinic records about patients: identity and contact details, appointments, dental chart, treatment plans, invoices and payments; messages between patient and clinic, including photos and voice messages; and files such as X-rays. The camera and microphone are used only when you attach a photo or record a voice message. Health information is sensitive: record only what is needed for care.'],
      ['How it is used', 'Only to run the app, keep it secure, give support, manage subscriptions and obey the law. We do not sell data and we show no adverts.'],
      ['Who can see it', 'Each clinic’s records are separated from other clinics, and staff see what their role allows. Our administrator can technically reach the database, and will do so only for support, security or a legal duty.'],
      ['Services we rely on', 'Supabase (database and sign-in), GitHub Pages (hosts the app) and Google Fonts (lettering). They receive technical information such as your IP address. Data may be stored or processed outside Nigeria. WhatsApp, SMS, call and email buttons open your own apps, which have their own terms.'],
      ['On your device', 'Your browser keeps your sign-in, your chosen language and, briefly, an invitation code. We use no advertising or tracking cookies.'],
      ['Security', 'Connections are encrypted (HTTPS). No system is perfectly safe: use a strong password, do not share accounts, and suspend staff who leave. If we learn of a breach affecting your clinic’s data, we will tell you without delay and within 72 hours.'],
      ['Keeping and deleting', 'Records stay while your clinic account exists, including after a plan ends. The clinic owner may ask us for a copy or for deletion. We will act within 30 days, unless the law requires records to be kept. You can also delete your own sign-in and personal details in the app; records the clinic holds stay with the clinic.'],
      ['Your rights', 'Under the Nigeria Data Protection Act 2023 you may ask to see, correct, delete or receive your personal data, object to its use, and complain to the Nigeria Data Protection Commission (NDPC).'],
    ],
    ha: [
      ['Su waye mu', `DentalCare Pro manhaja ce ta tafiyar da asibitocin haƙori. Tuntuɓe mu: ${CONTACT}.`],
      ['Wa ke da alhakin bayanan marasa lafiya', 'Asibitinka ne ke yanke shawarar bayanan da za a rubuta da dalilin rubutawa, don haka asibitin ne mai kula da bayanan (data controller). Mu muna sarrafa su ne a madadinsa. Dole asibitin ya samu hujjar doka, kamar izinin mara lafiya idan ana buƙata, ya kuma sanar da marasa lafiya yadda ake amfani da bayanansu. Mara lafiya ya kai buƙata game da bayanansa ga asibitinsa.'],
      ['Me ake adanawa', 'Bayanan account (suna, email, waya); bayanan asibiti; da abin da asibiti ya rubuta game da marasa lafiya: suna da lambobi, lokutan ganawa, taswirar haƙora, tsarin magani, takardun biya da kuɗin da aka biya; saƙonni tsakanin mara lafiya da asibiti, har da hotuna da saƙon murya; da fayiloli kamar X-ray. Ana amfani da kyamara da makirufo ne kawai idan ka tura hoto ko ka naɗi saƙon murya. Bayanan lafiya na da muhimmanci sosai: a rubuta abin da ake buƙata kawai.'],
      ['Yadda ake amfani da su', 'Don tafiyar da manhajar, kare ta, taimako, kula da biyan kuɗi da bin doka kawai. Ba ma sayar da bayanai, kuma ba ma nuna talla.'],
      ['Wa zai iya gani', 'An raba bayanan kowane asibiti da na wasu, kuma kowane ma’aikaci yana ganin abin da matsayinsa ya ba shi. Mai kula da tsarinmu yana iya kaiwa ga database, zai yi haka ne kawai don taimako, tsaro ko umarnin doka.'],
      ['Ayyukan da muke dogaro da su', 'Supabase (database da shiga), GitHub Pages (inda manhajar take) da Google Fonts (rubutu). Suna samun bayanan fasaha kamar adireshin IP. Ana iya adana ko sarrafa bayanai a wajen Najeriya. Maɓallan WhatsApp, SMS, kira da email suna buɗe manhajojinka, waɗanda suke da nasu sharuɗɗa.'],
      ['A kan wayarka', 'Browser ɗinka yana ajiye shigarka, yaren da ka zaɓa, da lambar gayyata na ɗan lokaci. Ba ma amfani da cookies na talla ko bin diddigi.'],
      ['Tsaro', 'Ana ɓoye hanyar sadarwa (HTTPS). Babu tsarin da yake da tsaro ɗari bisa ɗari: yi amfani da password mai ƙarfi, kada a raba account, a dakatar da ma’aikacin da ya bar aiki. Idan muka gano an kutsa cikin bayanan asibitinka, za mu sanar da kai ba tare da jinkiri ba, cikin awa 72.'],
      ['Ajiyewa da gogewa', 'Bayanai suna nan matuƙar account ɗin asibiti yana nan, har bayan tsari ya ƙare. Mai asibiti yana iya neman kwafi ko a goge. Za mu yi hakan cikin kwana 30, sai dai idan doka ta ce a ajiye. Kana kuma iya goge shigarka da bayananka da kanka a cikin manhajar; bayanan da asibiti ke riƙe suna nan wurinsa.'],
      ['Haƙƙinka', 'A ƙarƙashin Nigeria Data Protection Act 2023, kana iya neman ganin bayananka, gyara su, goge su ko karɓar su, ƙin yadda ake amfani da su, da kai ƙara ga Nigeria Data Protection Commission (NDPC).'],
    ],
  },
  'Terms of Use': {
    en: [
      ['Agreement', 'By using DentalCare Pro you accept these terms. If you sign up for a clinic, you confirm you are allowed to act for it.'],
      ['Not medical advice', 'The app is a record-keeping tool. It does not diagnose or recommend treatment. Clinical decisions remain with qualified professionals, who must check that records are correct.'],
      ['Your duties', 'Keep your password private, give staff only the access they need, record information lawfully and do not misuse or try to break into the service.'],
      ['Trial and payment', 'New clinics get a 14-day free trial. Plans are paid in advance, monthly or yearly. Nothing is charged automatically. When a trial or plan ends, records can be read but not added or changed. We will give 30 days’ notice of a price change.'],
      ['Refunds', `To ask for a refund, contact us: ${CONTACT}. Requests are considered case by case, and your rights under Nigerian consumer law are not affected.`],
      ['Availability and backups', 'The service is new and may sometimes be unavailable or have faults. At present we do not promise automatic backups or recovery of lost data. Keep your own copy of important information.'],
      ['Liability', 'As far as the law allows, we are not responsible for indirect losses, and our total liability is limited to what your clinic paid us in the previous 12 months. Nothing here removes a right the law does not allow us to remove.'],
      ['Ending', 'You may stop at any time. We may suspend an account that breaks these terms or puts others at risk.'],
      ['Law', 'These terms follow the laws of the Federal Republic of Nigeria.'],
    ],
    ha: [
      ['Yarjejeniya', 'Amfani da DentalCare Pro yana nufin ka yarda da waɗannan sharuɗɗa. Idan ka yi wa asibiti rajista, ka tabbatar kana da ikon wakiltarsa.'],
      ['Ba shawarar likita ba ce', 'Manhajar kayan adana bayanai ce. Ba ta gano cuta ko ba da shawarar magani. Hukuncin lafiya na hannun ƙwararru, su ne za su tabbatar bayanan daidai suke.'],
      ['Nauyinka', 'Ka ɓoye password ɗinka, ka ba ma’aikata izinin da suke buƙata kawai, ka rubuta bayanai bisa doka, kada ka yi amfani da manhajar ta hanyar da bai dace ba ko ƙoƙarin kutsawa cikinta.'],
      ['Gwaji da biya', 'Sabon asibiti yana samun gwaji kyauta na kwana 14. Ana biyan tsari tun farko, wata-wata ko shekara-shekara. Ba a cire kuɗi kai tsaye. Idan gwaji ko tsari ya ƙare, ana iya karanta bayanai amma ba ƙarawa ko canjawa. Za mu sanar kwana 30 kafin canjin farashi.'],
      ['Mayar da kuɗi', `Don neman a mayar da kuɗi, tuntuɓe mu: ${CONTACT}. Za a duba kowace buƙata daban, kuma wannan bai shafi haƙƙinka a dokar kare masu saye ta Najeriya ba.`],
      ['Samuwa da backup', 'Manhajar sabuwa ce, wani lokaci tana iya kasa aiki ko ta samu matsala. A yanzu ba mu yi alƙawarin backup ko dawo da bayanan da suka ɓace ba. Ka ajiye naka kwafin bayanai masu muhimmanci.'],
      ['Iyakar alhaki', 'Gwargwadon yadda doka ta yarda, ba mu da alhakin asarar da ba ta kai tsaye ba, kuma jimillar alhakinmu ba za ta wuce abin da asibitinka ya biya mu a watanni 12 da suka gabata ba. Babu abin da ke nan da zai cire haƙƙin da doka ta hana cirewa.'],
      ['Dakatarwa', 'Kana iya daina amfani a kowane lokaci. Muna iya dakatar da account ɗin da ya karya waɗannan sharuɗɗa ko ya jefa wasu cikin haɗari.'],
      ['Doka', 'Waɗannan sharuɗɗa suna bin dokokin Tarayyar Najeriya.'],
    ],
  },
};

export function LegalLinks() {
  const [open, setOpen] = useState('');
  useEffect(() => {
    if (!open) return;
    const close = () => setOpen('');
    addEventListener('popstate', close);
    return () => removeEventListener('popstate', close);
  }, [open]);
  const show = name => { history.pushState({ inApp: true }, '', location.href); setOpen(name); };
  const doc = docs[open];
  return <div className="legal-links">
    {Object.keys(docs).map(name => <button type="button" key={name} className="textlink" onClick={() => show(name)}>{t(name)}</button>)}
    {doc && <div className="legal" role="dialog" aria-modal="true" aria-label={t(open)}>
      <article dir="ltr" lang={lang === 'ha' ? 'ha' : 'en'}>
        <button type="button" className="secondary" onClick={() => history.back()}>{t('Close')}</button>
        <h1>{t(open)}</h1>
        <small>{UPDATED}</small>
        {(doc[lang] || doc.en).map(([title, body]) => <section key={title}><h3>{title}</h3><p>{body}</p></section>)}
      </article>
    </div>}
  </div>;
}
