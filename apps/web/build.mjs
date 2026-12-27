import { build } from 'esbuild';
import { cpSync, mkdirSync, rmSync } from 'node:fs';
const demo = process.argv.includes('--demo');
const out = demo ? 'dist-demo' : 'dist';
const { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } = process.env;
if (!demo && (!SUPABASE_URL || !SUPABASE_PUBLISHABLE_KEY)) throw new Error('Zet SUPABASE_URL en SUPABASE_PUBLISHABLE_KEY (nooit de service-role key).');
rmSync(out, { recursive: true, force: true }); mkdirSync(out);
cpSync('index.html', `${out}/index.html`); cpSync('src/styles.css', `${out}/styles.css`);
await build({
  entryPoints: [demo ? 'demo/main.tsx' : 'src/main.tsx'], bundle: true, minify: true, outfile: `${out}/app.js`, jsx: 'automatic',
  define: { 'process.env.NODE_ENV': '"production"', SUPABASE_URL: JSON.stringify(SUPABASE_URL ?? ''), SUPABASE_PUBLISHABLE_KEY: JSON.stringify(SUPABASE_PUBLISHABLE_KEY ?? '') },
});
