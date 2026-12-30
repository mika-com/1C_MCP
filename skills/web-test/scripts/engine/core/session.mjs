import { chromium } from 'playwright';
import { softDeadline } from './deadline.mjs';
import { statSync, mkdirSync, readdirSync, openSync, closeSync } from 'fs';
import { join as pathJoin, dirname } from 'path';
import { removePathSync } from './fsutil.mjs';
import { tmpdir, userInfo } from 'os';
import {
  browser, page, sessionPrefix, seanceId, recorder, highlightMode,
  contexts, activeContextName, activeMode, persistentUserDataDir,
  setBrowser, setPage, setSessionPrefix, setSeanceId, setHighlightMode,
  setActiveContextName, setActiveMode, setPersistentUserDataDir,
  isConnected, LOAD_TIMEOUT, INIT_TIMEOUT, EXT_ID,
} from './state.mjs';
import { closeModals } from './errors.mjs';
import { stopRecording } from '../recording/capture.mjs';
import { getPageState } from '../nav/navigation.mjs';



function findExtension(overridePath) {
  if (overridePath) {
    try { if (statSync(overridePath).isDirectory()) return overridePath; } catch {}
    return null;
  }
  const localAppData = process.env.LOCALAPPDATA;
  if (!localAppData) return null;
  const browsers = [
    pathJoin(localAppData, 'Google', 'Chrome', 'User Data'),
    pathJoin(localAppData, 'Microsoft', 'Edge', 'User Data'),
  ];
  for (const userData of browsers) {
    try { if (!statSync(userData).isDirectory()) continue; } catch { continue; }
    let profiles;
    try { profiles = readdirSync(userData).filter(d => d === 'Default' || d.startsWith('Profile ')); } catch { continue; }
    for (const profile of profiles) {
      const extDir = pathJoin(userData, profile, 'Extensions', EXT_ID);
      try { if (!statSync(extDir).isDirectory()) continue; } catch { continue; }
      let versions;
      try { versions = readdirSync(extDir).filter(d => /^\d/.test(d)).sort(); } catch { continue; }
      if (versions.length > 0) {
        const best = pathJoin(extDir, versions[versions.length - 1]);
        try { if (statSync(pathJoin(best, 'manifest.json')).isFile()) return best; } catch {}
      }
    }
  }
  return null;
}



function explainLaunchFailure(e) {
  try {
    if (process.platform !== 'win32' || !/spawn UNKNOWN/.test(e?.message || '')) return e;
    const dir = dirname(chromium.executablePath());
    const manifests = readdirSync(dir).filter(f => f.toLowerCase().endsWith('.manifest'));
    let hint = null;
    if (manifests.length === 0) {
      hint = `Chromium side-by-side manifest (<version>.manifest) is missing next to chrome.exe in ${dir} — ` +
        'the browser install is incomplete. Reinstall: npx playwright install --force chromium';
    } else {
      for (const m of manifests) {
        try { closeSync(openSync(pathJoin(dir, m), 'r')); }
        catch (err) {
          if (err.code !== 'EPERM' && err.code !== 'EACCES') continue;
          hint = `${pathJoin(dir, m)} exists but is not readable by user ${userInfo().username} (${err.code}) — ` +
            'likely a sandbox/permissions restriction, not a broken install. Check the launch outside the sandbox';
          break;
        }
      }
    }
    if (hint) {
      const nl = e.message.indexOf('\n');
      e.message = nl < 0 ? `${e.message} — ${hint}` : `${e.message.slice(0, nl)} — ${hint}${e.message.slice(nl)}`;
    }
  } catch {}
  return e;
}

async function launchWithDiagnosis(fn) {
  try { return await fn(); }
  catch (e) { throw explainLaunchFailure(e); }
}





async function waitForClientOrStartupBlock(pg, url, timeout = INIT_TIMEOUT) {
  let outcome;
  try {
    outcome = await pg.waitForFunction(() => {
      if (document.querySelector('#themesCell_theme_0')) return 'client';
      const box = document.querySelector('#messageBoxText');
      if (box && box.offsetWidth > 0 && box.textContent.trim()) return 'blocked';
      const auth = document.querySelector('#authWindow');
      if (auth && auth.offsetWidth > 0) return 'auth';
      return false;
    }, null, { timeout }).then(h => h.jsonValue());
  } catch {

    await pg.waitForTimeout(5000);
    return;
  }
  if (outcome === 'client') return;



  await pg.waitForTimeout(600);
  const evidence = await pg.evaluate(() => {


    const visibleText = (el) => (el && el.offsetWidth > 0) ? (el.innerText || '').trim() : '';
    if (document.querySelector('#themesCell_theme_0')) return null;
    const text = visibleText(document.querySelector('#messageBoxText'));
    if (text) return { kind: 'blocked', text, seances: visibleText(document.querySelector('#seancesToFinish')) };
    const auth = document.querySelector('#authWindow');
    if (auth && auth.offsetWidth > 0) return { kind: 'auth', text: visibleText(auth) };
    return null;
  }).catch(() => null);
  if (!evidence) return;

  const oneLine = (s) => s.replace(/\s+/g, ' ').trim().slice(0, 300);

  if (evidence.kind === 'auth') {




    throw new Error(
      `1C requires interactive login before the web client loads: "${oneLine(evidence.text)}"` +
      '\n  The engine cannot supply credentials — publish the infobase with a user' +
      ' (web-publish -UserName … → Usr=/Pwd= in the vrd) or put one in the connection string.' +
      `\n  URL: ${url}`
    );
  }

  throw new Error(
    `1C startup blocked before the web client loaded: "${oneLine(evidence.text)}"` +
    (evidence.seances ? `\n  Sessions the platform offers to terminate: ${oneLine(evidence.seances)}` : '') +
    '\n  The engine does not press this dialog\'s buttons: its countdown auto-start may terminate' +
    ' someone else\'s session on this machine.' +
    `\n  If this is a licence shortage — release 1C sessions and retry. URL: ${url}`
  );
}



export async function connect(url, { extensionPath } = {}) {
  if (isConnected()) {
    await page.goto(url, { waitUntil: 'domcontentloaded', timeout: LOAD_TIMEOUT });
  } else {
    const extPath = findExtension(extensionPath);
    if (extPath) {

      setPersistentUserDataDir(pathJoin(tmpdir(), 'pw-1c-ext-' + Date.now()));
      mkdirSync(persistentUserDataDir, { recursive: true });
      const context = await launchWithDiagnosis(() => chromium.launchPersistentContext(persistentUserDataDir, {
        headless: false,
        args: [
          '--start-maximized',
          '--disable-extensions-except=' + extPath,
          '--load-extension=' + extPath,
        ],
        viewport: null,
        permissions: ['clipboard-read', 'clipboard-write'],
      }));
      setBrowser(context);
      setPage(context.pages()[0] || await context.newPage());
    } else {

      setBrowser(await launchWithDiagnosis(() => chromium.launch({ headless: false, args: ['--start-maximized'] })));
      const context = await browser.newContext({
        viewport: null,
        permissions: ['clipboard-read', 'clipboard-write'],
      });
      setPage(await context.newPage());
    }


    page.on('dialog', dialog => dialog.accept().catch(() => {}));


    setSessionPrefix(null);
    setSeanceId(null);
    page.on('request', req => {
      if (seanceId) return;
      const m = req.url().match(/^(https?:\/\/[^/]+\/[^/]+\/[^/]+)\/e1cib\/.+[?&]seanceId=([^&]+)/);
      if (m) { setSessionPrefix(m[1]); setSeanceId(m[2]); }
    });

    await page.goto(url, { waitUntil: 'domcontentloaded', timeout: LOAD_TIMEOUT });
  }




  try {
    await waitForClientOrStartupBlock(page, url);
  } catch (e) {



    await softDeadline(disconnect(), 20000, 'disconnect(startup-block)');
    throw e;
  }


  await closeModals();

  return await getPageState();
}



async function logoutSlot(slot, waitMs = 500) {
  if (!slot?.page || slot.page.isClosed() || !slot.seanceId || !slot.sessionPrefix) return;
  try {
    const logoutUrl = `${slot.sessionPrefix}/e1cib/logout?seanceId=${slot.seanceId}`;
    await slot.page.evaluate(async (url) => {
      await fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{"root":{}}' });
    }, logoutUrl);
    await slot.page.waitForTimeout(waitMs);
  } catch {}
}



export async function disconnect() {
  const wasMultiContext = contexts.size > 0;


  if (wasMultiContext) {
    saveActiveSlot();

    if (recorder) {
      await softDeadline(stopRecording(), 40000, 'stopRecording');
    }
    for (const [, slot] of contexts.entries()) {



      const own = await softDeadline(logoutSlot(slot), 3000, 'logoutSlot');
      if (!own.ok) await nodeLogout(slot, 3000);
    }
    contexts.clear();
    setActiveContextName(null);
    setActiveMode(null);
  }


  if (recorder) {
    await softDeadline(stopRecording(), 40000, 'stopRecording');
  }

  if (browser) {



    if (!wasMultiContext) {
      await softDeadline(logoutSlot({ page, sessionPrefix, seanceId }, 1000), 4000, 'logoutSlot');
    }
    await softDeadline(browser.close(), 10000, 'browser.close');

    try { browser.browser?.()?.process?.()?.kill('SIGKILL'); } catch {}
    try { browser.process?.()?.kill('SIGKILL'); } catch {}
    setBrowser(null);
    setPage(null);
    setSessionPrefix(null);
    setSeanceId(null);

    if (persistentUserDataDir) {
      try { removePathSync(persistentUserDataDir); } catch {}
      setPersistentUserDataDir(null);
    }
  }
}



export async function attach(wsEndpoint, session = {}) {
  if (isConnected()) return;
  setBrowser(await chromium.connect(wsEndpoint));
  const ctx = browser.contexts()[0];
  setPage(ctx?.pages()[0]);
  if (!page) throw new Error('No page found in browser');
  setSessionPrefix(session.sessionPrefix || null);
  setSeanceId(session.seanceId || null);
}



export function detach() {
  const session = { sessionPrefix, seanceId };
  setBrowser(null);
  setPage(null);
  setSessionPrefix(null);
  setSeanceId(null);
  return session;
}


export function getSession() {
  return { sessionPrefix, seanceId };
}







function saveActiveSlot() {
  if (!activeContextName) return;
  const slot = contexts.get(activeContextName);
  if (!slot) return;
  slot.page = page;
  slot.sessionPrefix = sessionPrefix;
  slot.seanceId = seanceId;
  slot.highlightMode = highlightMode;



}


function activateSlot(name) {
  const slot = contexts.get(name);
  if (!slot) throw new Error(`Context "${name}" not found. Create it via createContext() first.`);
  setPage(slot.page);
  setSessionPrefix(slot.sessionPrefix);
  setSeanceId(slot.seanceId);
  setHighlightMode(slot.highlightMode || false);
  setActiveContextName(name);
}


function attachSessionListeners(pg, slot, name) {
  pg.on('dialog', dialog => dialog.accept().catch(() => {}));






  slot.net = { lastEventAt: Date.now(), inFlight: 0, requests: 0, responses: 0 };
  const settled = () => { slot.net.inFlight = Math.max(0, slot.net.inFlight - 1); slot.net.lastEventAt = Date.now(); };
  pg.on('requestfinished', settled);
  pg.on('requestfailed', settled);
  pg.on('response', () => { slot.net.responses++; slot.net.lastEventAt = Date.now(); });

  pg.on('request', req => {
    slot.net.requests++;
    slot.net.inFlight++;
    slot.net.lastEventAt = Date.now();
    if (slot.seanceId) return;
    const m = req.url().match(/^(https?:\/\/[^/]+\/[^/]+\/[^/]+)\/e1cib\/.+[?&]seanceId=([^&]+)/);
    if (m) {
      slot.sessionPrefix = m[1];
      slot.seanceId = m[2];
      if (activeContextName === name) {
        setSessionPrefix(m[1]);
        setSeanceId(m[2]);
      }
    }
  });
}





async function openAndSettle(name, url) {
  await page.goto(url, { waitUntil: 'domcontentloaded', timeout: LOAD_TIMEOUT });
  try {
    await waitForClientOrStartupBlock(page, url);
  } catch (e) {
    await softDeadline(abortContext(name), 10000, 'abortContext(startup-block)');
    throw e;
  }
  await closeModals();
  return await getPageState();
}

export async function createContext(name, url, { extensionPath, isolation = 'tab' } = {}) {
  if (contexts.has(name)) {
    await setActiveContext(name);
    return await openAndSettle(name, url);
  }

  if (!['tab', 'window'].includes(isolation)) {
    throw new Error(`createContext: invalid isolation "${isolation}", expected 'tab' or 'window'`);
  }
  if (activeMode && activeMode !== isolation) {
    throw new Error(`createContext: cannot mix isolation modes — first context used "${activeMode}", "${name}" requested "${isolation}". Use the same mode for all contexts in one run.`);
  }


  let isFirstContext = !browser;
  if (isFirstContext) {
    const extPath = findExtension(extensionPath);
    const launchArgs = ['--start-maximized'];
    if (extPath) {
      launchArgs.push('--disable-extensions-except=' + extPath, '--load-extension=' + extPath);
    }
    if (isolation === 'tab') {

      setPersistentUserDataDir(pathJoin(tmpdir(), 'pw-1c-test-' + Date.now()));
      mkdirSync(persistentUserDataDir, { recursive: true });
      setBrowser(await launchWithDiagnosis(() => chromium.launchPersistentContext(persistentUserDataDir, {
        headless: false,
        args: launchArgs,
        viewport: null,
        permissions: ['clipboard-read', 'clipboard-write'],
      })));
    } else {

      setBrowser(await launchWithDiagnosis(() => chromium.launch({ headless: false, args: launchArgs })));
    }
    setActiveMode(isolation);
  }


  saveActiveSlot();


  let newCtx, newPage;
  if (activeMode === 'tab') {

    newCtx = browser;
    if (isFirstContext) {
      newPage = browser.pages()[0] || await browser.newPage();
    } else {
      newPage = await browser.newPage();
    }
  } else {

    newCtx = await browser.newContext({
      viewport: null,
      permissions: ['clipboard-read', 'clipboard-write'],
    });
    newPage = await newCtx.newPage();
  }

  const slot = {
    context: newCtx,
    page: newPage,
    sessionPrefix: null,
    seanceId: null,
    highlightMode: false,
  };
  contexts.set(name, slot);

  attachSessionListeners(newPage, slot, name);
  activateSlot(name);

  return await openAndSettle(name, url);
}


export async function setActiveContext(name) {
  if (activeContextName === name) return;
  if (!contexts.has(name)) throw new Error(`Context "${name}" not found. Available: [${[...contexts.keys()].join(', ')}]`);


  if (recorder && recorder._flushFrames) recorder._flushFrames();
  saveActiveSlot();
  activateSlot(name);


  if (recorder && recorder._attachPage) {
    await recorder._attachPage(page);
  }
}

export function listContexts() {
  return [...contexts.keys()];
}

export function getActiveContext() {
  return activeContextName;
}

export function hasContext(name) {
  return contexts.has(name);
}



export async function closeContext(name) {
  if (!contexts.has(name)) {
    throw new Error(`Context "${name}" not found. Available: [${[...contexts.keys()].join(', ')}]`);
  }
  if (name === activeContextName) {
    throw new Error(`closeContext: cannot close the active context "${name}". setActiveContext to another context first.`);
  }
  const slot = contexts.get(name);
  await logoutSlot(slot);
  if (activeMode === 'tab') {
    try { await slot.page.close(); } catch {}
  } else {
    try { await slot.context.close(); } catch {}
  }
  contexts.delete(name);
}



async function nodeLogout(slot, ms = 3000) {
  if (!slot?.sessionPrefix || !slot?.seanceId) return false;
  try {
    const res = await fetch(`${slot.sessionPrefix}/e1cib/logout?seanceId=${slot.seanceId}`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: '{"root":{}}',
      signal: AbortSignal.timeout(ms),
    });
    return res.status >= 200 && res.status < 300;
  } catch {
    return false;
  }
}



export async function probeContext(name, { ms = 2000 } = {}) {
  const slot = contexts.get(name);
  if (!slot?.page) return { browserAlive: false, rendererAlive: false, browserMs: 0, rendererMs: 0, pageClosed: true };
  if (slot.page.isClosed()) return { browserAlive: false, rendererAlive: false, browserMs: 0, rendererMs: 0, pageClosed: true };

  const [b, r] = await Promise.all([
    softDeadline(slot.page.context().cookies(), ms, 'browser probe'),
    softDeadline(slot.page.evaluate(() => 1), ms, 'renderer probe'),
  ]);
  return {
    browserAlive: b.ok,
    rendererAlive: r.ok,
    browserMs: b.ms,
    rendererMs: r.ms,
    pageClosed: false,
  };
}


export function getContextDiagnostics(name) {
  const slot = contexts.get(name);
  if (!slot) return null;
  const net = slot.net || { lastEventAt: 0, inFlight: 0, requests: 0, responses: 0 };
  return {
    name,
    isolation: activeMode,
    net: { ...net },
    msSinceLastNetEvent: net.lastEventAt ? Date.now() - net.lastEventAt : null,
    pageClosed: slot.page ? slot.page.isClosed() : true,
  };
}



export async function abortContext(name, { logoutMs = 3000, closeMs = 5000, parkOn } = {}) {
  const out = { name, logout: 'skipped', closed: 'failed', escalated: false, notes: [] };
  const slot = contexts.get(name);
  if (!slot) { out.notes.push('not registered'); return out; }



  if (recorder && activeContextName === name) {
    const r = await softDeadline(stopRecording(), 10000, 'stopRecording');
    if (!r.ok) out.notes.push(`stopRecording: ${r.err.message.split('\n')[0]}`);
  }


  if (slot.seanceId && slot.sessionPrefix) {
    if (await nodeLogout(slot, logoutMs)) {
      out.logout = 'node';
    } else {
      const own = await softDeadline(logoutSlot(slot, 0), logoutMs, 'logoutSlot');
      if (own.ok) {
        out.logout = 'page';
      } else {

        const sibling = [...contexts.entries()].find(([n, s]) =>
          n !== name && s.page && !s.page.isClosed() && s.sessionPrefix === slot.sessionPrefix);
        if (sibling) {
          const url = `${slot.sessionPrefix}/e1cib/logout?seanceId=${slot.seanceId}`;
          const sib = await softDeadline(
            sibling[1].page.evaluate(async (u) => {
              const r = await fetch(u, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{"root":{}}' });
              return r.status;
            }, url), logoutMs, 'sibling logout');
          if (sib.ok && sib.value >= 200 && sib.value < 300) out.logout = 'sibling';
          else out.logout = 'failed';
        } else {
          out.logout = 'failed';
        }
      }
    }
    if (out.logout === 'failed') out.notes.push('license may leak until the 1C seance times out');
  }





  const lastPageInTabMode = activeMode === 'tab' && contexts.size === 1;



  if (activeMode === 'tab') {

    const c = await softDeadline(slot.page.close({ runBeforeUnload: false }), closeMs, 'page.close');
    if (c.ok) out.closed = 'page';
  } else {
    const c = await softDeadline(slot.context.close(), closeMs, 'context.close');
    if (c.ok) out.closed = 'context';
  }




  if (out.closed === 'failed') {
    out.escalated = true;
    out.notes.push('close breached its deadline — killing the browser');
    const b = browser;
    await softDeadline(Promise.resolve(b?.close?.()), 5000, 'browser.close');
    try { b?.browser?.()?.process?.()?.kill('SIGKILL'); } catch {}
    try { b?.process?.()?.kill('SIGKILL'); } catch {}
    out.closed = 'browser-killed';
    contexts.clear();
    setBrowser(null);
    setPage(null);
    setSessionPrefix(null);
    setSeanceId(null);
    setActiveContextName(null);
    setActiveMode(null);
    if (persistentUserDataDir) {
      try { removePathSync(persistentUserDataDir); } catch {}
      setPersistentUserDataDir(null);
    }
    return out;
  }

  contexts.delete(name);

  if (lastPageInTabMode) {
    out.notes.push('last tab closed — browser torn down, next createContext relaunches it');
    await softDeadline(Promise.resolve(browser?.close?.()), 5000, 'browser.close');
    try { browser?.browser?.()?.process?.()?.kill('SIGKILL'); } catch {}
    setBrowser(null);
    setPage(null);
    setSessionPrefix(null);
    setSeanceId(null);
    setActiveContextName(null);
    setActiveMode(null);
    if (persistentUserDataDir) {
      try { removePathSync(persistentUserDataDir); } catch {}
      setPersistentUserDataDir(null);
    }
    return out;
  }



  if (activeContextName === name) {
    const survivor = (parkOn && contexts.has(parkOn)) ? parkOn : [...contexts.keys()][0];
    if (survivor) {
      activateSlot(survivor);
      if (recorder) { try { await recorder._attachPage(page); } catch {   } }
    } else {


      setPage(null);
      setSessionPrefix(null);
      setSeanceId(null);
      setActiveContextName(null);
    }
  }
  return out;
}
