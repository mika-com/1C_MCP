import { existsSync, readdirSync } from 'fs';
import { resolve } from 'path';





export function discoverTests(testPaths) {
  const paths = Array.isArray(testPaths) ? testPaths : [testPaths];
  const files = [];
  function walk(dir) {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      if (entry.name.startsWith('_') || entry.name.startsWith('.')) continue;
      const full = resolve(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.name.endsWith('.test.mjs')) files.push(full);
    }
  }
  for (const p of paths) {
    const full = resolve(p);
    if (full.endsWith('.test.mjs')) {
      if (existsSync(full)) files.push(full);
    } else if (existsSync(full)) {
      walk(full);
    }
  }
  return [...new Set(files)].sort();
}



export async function resetState(ctx) {
  try { if (typeof ctx.dismissPendingErrors === 'function') await ctx.dismissPendingErrors(); } catch {}
  let attempts = 0;
  let lastError = null;
  for (let i = 0; i < 10; i++) {
    try {
      const state = await ctx.getFormState();


      if (state.form == null) return { clean: true, attempts };
      attempts++;
      const r = await ctx.closeForm({ save: false });




      if (r?.nothingToClose) return { clean: true, attempts, desktop: true };





    } catch (e) { lastError = e; break; }
  }


  try {
    const state = await ctx.getFormState();
    if (state.form == null) return { clean: true, attempts };
    return {
      clean: false, attempts, lastError,
      form: state.form,


      title: state.title || state.activeTab || null,
      modal: !!state.modal,
    };
  } catch (e) {
    return { clean: false, attempts, lastError: lastError || e };
  }
}
