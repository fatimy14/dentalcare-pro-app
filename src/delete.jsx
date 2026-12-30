import { t } from './i18n.jsx';
import { supabase } from './supabase';
import { check, Form } from './ui.jsx';

export function DeleteAccount() {
  return <details className="card"><summary>{t('Delete my account')}</summary>
    <p className="muted">{t('Your sign-in and personal details are removed for good. Records a clinic holds about its patients and work stay with the clinic.')}</p>
    <p><a href="./delete-account.html" target="_blank" rel="noreferrer">{t('How deletion works')}</a></p>
    <Form title="Delete my account" button="Delete my account" fields={[['word', 'Type DELETE to confirm']]}
      onSave={async v => {
        if (v.word.trim() !== 'DELETE') throw new Error('Type DELETE to confirm');
        check(await supabase.rpc('delete_my_account'));
        await supabase.auth.signOut({ scope: 'local' });
      }} />
  </details>;
}
