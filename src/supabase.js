import { createClient } from '@supabase/supabase-js';

// The publishable key is safe in the browser: Row Level Security protects the data.
const url = import.meta.env.VITE_SUPABASE_URL || 'https://fjzuywfqowundjesggts.supabase.co';
const key = import.meta.env.VITE_SUPABASE_ANON_KEY || 'sb_publishable_MruvDCHdKkpPdYJiwfNkmA_KvyNwdi9';

export const supabase = createClient(url, key);
