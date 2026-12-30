import { t } from './i18n.jsx';
import { useState } from 'react';

const help = {
  Patients: ['The list of everyone your clinic treats.', ['Fill in “Register patient” and tap Save patient.', 'Use the search box to find someone by name, phone or patient number.', 'Tap Call, WhatsApp, SMS or Email under a name to contact the patient.', 'Tap Edit to correct their details.']],
  Appointments: ['Your clinic diary: who is coming, and when.', ['Register the patient first, then pick them here with a date and time.', 'Tap WhatsApp reminder or SMS reminder, check the message, then press send.', 'Change the status as the visit happens: confirmed, checked in, completed, cancelled or no show.']],
  'Medical Records': ['A patient’s history, vital signs and visits.', ['Choose the patient. Active allergies show at the top.', 'Record a consultation as a draft, check it, then sign it.', 'A signed record cannot be edited. Add an addendum to correct it.']],
  Pharmacy: ['Prescriptions and medicine stock.', ['Register medicines and receive stock by batch.', 'A doctor writes the prescription.', 'The pharmacist dispenses from a batch that has not expired. Stock updates by itself.']],
  Laboratory: ['Test requests and results.', ['Add your tests to the test list.', 'A doctor requests a test.', 'The laboratory moves it step by step; a second person verifies before release.']],
  Inventory: ['Supplies and equipment.', ['Register an item, then record what is bought and used.', 'Low stock and expired items are marked.', 'Record each service of your equipment.']],
  Notifications: ['Alerts about your own work.', ['A dot marks what you have not read.', 'Open goes to the page where the work is.']],
  'Super Admin': ['All clinics and their subscriptions.', ['Find the clinic by name or Clinic ID.', 'After payment, choose the plan and months.', 'Ending a plan makes records read-only; nothing is deleted.']],
  'Patient Files': ['X-rays, photos and reports.', ['Choose a patient.', 'Upload a photo or PDF.', 'Tap View, then Open file.']],
  'Patient Portal': ['Patient access, requests and messages.', ['Invite a patient with their email and send them the link.', 'Accept or decline appointment requests.', 'Reply to messages.']],
  Branches: ['Branches, their staff and patients.', ['Add each branch.', 'Assign staff and patients to a branch.', 'Every move is kept in the transfer history.']],
  Insurance: ['Insurers, patient policies and claims.', ['Add the insurer, then the patient’s policy.', 'Create a claim. The system works out what the insurer and the patient pay.', 'Record submission, decision and payment.']],
  'Dental Chart': ['A tooth-by-tooth record for each patient.', ['Choose the patient.', 'Choose permanent (adult) or primary (child) teeth.', 'Tap a tooth number (FDI system), choose the condition and status, then Save.', 'Marked teeth are yellow. Older findings stay in History.']],
  'Treatment Plans': ['What you propose to do for a patient, and what it will cost.', ['Create a plan with a title, for example “Fillings, lower left”.', 'Add each procedure and its cost to the plan.', 'Update the status when the patient approves and as work progresses.']],
  Billing: ['Invoices and money received.', ['Create an invoice for the service given.', 'When the patient pays, choose the invoice under Record payment and enter the amount.', 'Part payments are allowed. The balance updates by itself.']],
  'Staff & Invitations': ['Give your team their own logins.', ['Enter the person’s email and choose their role.', 'Copy the link and send it to them.', 'They open it and create an account with that same email, in the same browser.', 'Each role only sees what it needs. Use Suspend to stop someone’s access.']],
  Reports: ['A summary of your clinic.', ['See patients, visits, money invoiced, collected and still owed.']],
  Settings: ['Your clinic’s details.', ['Set the clinic name, phone, address, currency and patient number prefix.', 'The clinic name appears in reminder messages.']],
  Subscription: ['Your free trial and plan.', ['Choose Monthly or Yearly, and Naira or Dollar, to compare prices.', 'To subscribe, send your Clinic ID to the DentalCare Pro team.']],
  'My Profile': ['Your own account.', ['Add your name and phone, change your password, or sign out.']],
};

export function PageHelp({ name }) {
  const [open, setOpen] = useState(false);
  if (!help[name]) return null;
  const [about, steps] = help[name];
  return <div className="help">
    <button type="button" aria-expanded={open} onClick={() => setOpen(!open)}>ⓘ {t('How to use this page')} {open ? '▴' : '▾'}</button>
    {open && <><p>{t(about)}</p><ol>{steps.map(s => <li key={s}>{t(s)}</li>)}</ol></>}
  </div>;
}

export function GettingStarted({ allowed, open }) {
  const steps = [
    ['Settings', 'Complete your clinic details', 'Name, phone, address and currency.'],
    ['Staff & Invitations', 'Invite your team', 'Each person gets their own login.'],
    ['Patients', 'Register your patients', 'Then call or message them from the same list.'],
    ['Appointments', 'Book visits and send reminders', 'Remind patients by WhatsApp or SMS.'],
    ['Dental Chart', 'Record what you find', 'Tap a tooth and save the finding.'],
    ['Treatment Plans', 'Plan the treatment', 'List procedures and costs for the patient.'],
    ['Billing', 'Bill and receive payment', 'Create invoices and record payments.'],
  ].filter(s => allowed.some(a => a.name === s[0]));
  return <div className="card"><h2>{t('New here? Start with these steps')}</h2>
    <ol className="steps">{steps.map(([page, title, text]) => <li key={page}>
      <button type="button" onClick={() => open(page)}><strong>{t(title)} →</strong><small>{t(text)}</small></button></li>)}</ol>
    <p className="muted">{t('Every page has “How to use this page” at the top.')}</p></div>;
}
