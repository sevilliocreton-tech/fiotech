import { createRoot } from 'react-dom/client';
import { App } from './App';
import { supabaseApi } from './supabaseApi';

declare const SUPABASE_URL: string;
declare const SUPABASE_PUBLISHABLE_KEY: string;
createRoot(document.getElementById('root')!).render(<App api={supabaseApi(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY)} />);
