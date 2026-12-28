import { createClient } from '@supabase/supabase-js';

// The publishable key is safe in the browser: Row Level Security protects the data.
const url = import.meta.env.VITE_SUPABASE_URL || 'https://lbepxzxatuzvklwsjeaj.supabase.co';
const key = import.meta.env.VITE_SUPABASE_ANON_KEY || 'sb_publishable_KYbo2BX9KIAQh4z2AHgJ2g_cP781cFS';

export const supabase = createClient(url, key);
