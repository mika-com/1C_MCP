import { page } from './state.mjs';
import { checkErrorsScript } from '../../dom.mjs';
import {
  getOpenReportCoordsScript, isErrorDetailLinkVisibleScript,
  readLargestVisibleTextareaScript, clickTopCloudOkButtonScript,
  clickReportCloseButtonScript,
} from '../../dom/errors-stack.mjs';
import { waitForStable } from './wait.mjs';



export async function closeModals() {
  for (let attempt = 0; attempt < 5; attempt++) {

    await page.keyboard.press('Escape');
    await page.waitForTimeout(1000);


    const clicked = await page.evaluate(`(() => {
      const btns = [...document.querySelectorAll('a.press.pressDefault')].filter(el => el.offsetWidth > 0);
      for (const btn of btns) {
        const text = (btn.innerText?.trim() || '').toLowerCase();
        if (['закрыть', 'ok', 'ок', 'нет', 'отмена'].includes(text)) {
          btn.click();
          return text;
        }
      }
      return null;
    })()`);
    if (clicked) { await page.waitForTimeout(1000); continue; }


    const tabClosed = await page.evaluate(`(() => {
      const btn = document.querySelector('.openedClose');
      if (btn && btn.offsetWidth > 0) { btn.click(); return true; }
      return false;
    })()`);
    if (tabClosed) { await page.waitForTimeout(1000); continue; }


    break;
  }
}



export async function checkForErrors() {
  return await page.evaluate(checkErrorsScript());
}



export async function dismissPendingErrors() {


  try {
    const pd = await detectPlatformDialogs();
    if (pd.length) await closePlatformDialogs();
  } catch {   }
  const err = await checkForErrors();
  if (!err?.modal) return null;
  try {

    const formNum = err.modal.formNum;
    const sel = formNum != null
      ? `#form${formNum}_container a.press.pressDefault`
      : 'a.press.pressDefault';
    const btn = await page.$(sel);
    if (btn) { await btn.click({ force: true }); await page.waitForTimeout(500); }
  } catch {   }
  await waitForStable();
  return err;
}



export async function detectPlatformDialogs() {
  return await page.evaluate(() => {
    const result = [];

    const about = document.getElementById('aboutContainer');
    if (about && about.offsetWidth > 0) result.push({ type: 'about', title: 'О программе' });

    const errJ = document.getElementById('errJournalInput');
    if (errJ && errJ.offsetWidth > 0) result.push({ type: 'supportInfo', title: 'Информация для технической поддержки' });

    if (!result.length) {
      document.querySelectorAll('[id^="ps"][id$="win"]').forEach(w => {
        if (w.offsetWidth === 0 || w.offsetHeight === 0) return;

        if (w.querySelector('[id^="form"][id$="_container"]')) return;

        const titleEl = w.querySelector('[id$="headerTopLine_cmd_Title"]');
        const title = titleEl?.textContent?.trim() || '';
        if (title) result.push({ type: 'platformWindow', title });
      });
    }
    return result;
  });
}



export async function closePlatformDialogs() {
  await page.evaluate(() => {


    const psWins = document.querySelectorAll('[id^="ps"][id$="win"]');
    for (const w of psWins) {
      if (w.offsetWidth === 0) continue;

      const closeBtn = w.querySelector('[id$="_cmd_CloseButton"]');
      if (closeBtn && closeBtn.offsetWidth > 0) {
        try { closeBtn.click(); } catch {}
      }
    }

    const extOk = document.getElementById('extOkBtn');
    if (extOk && extOk.offsetWidth > 0) try { extOk.click(); } catch {}

    const aboutOk = document.getElementById('aboutOkButton');
    if (aboutOk && aboutOk.offsetWidth > 0) try { aboutOk.click(); } catch {}
  });
  await page.waitForTimeout(300);
}



function parseErrorStack(raw) {
  if (!raw) return null;
  const result = { raw, entries: [] };

  const tsMatch = raw.match(/^(\d{2}\.\d{2}\.\d{4}\s+\d{1,2}:\d{2}:\d{2})/m);
  if (tsMatch) result.timestamp = tsMatch[1];

  const entryRe = /\{([^}]+)\}:\s*(.+)/g;
  let m;
  while ((m = entryRe.exec(raw)) !== null) {
    result.entries.push({ location: m[1].trim(), code: m[2].trim() });
  }
  return result.entries.length > 0 ? result : null;
}



export async function fetchErrorStack(formNum, hasReport) {
  try {


    if (!hasReport) {
      await page.waitForTimeout(1500);
      hasReport = await page.evaluate((fn) => {
        const el = document.getElementById('form' + fn + '_OpenReport#text');
        return !!(el && el.offsetWidth > 2 && el.textContent.trim());
      }, formNum);
    }
    if (hasReport) return await fetchStackViaReport(formNum);
    return await fetchStackViaHamburger(formNum);
  } catch {
    return null;
  } finally {

    try { await closePlatformDialogs(); } catch {}

    try {
      const sel = formNum != null
        ? `#form${formNum}_container a.press.pressDefault`
        : 'a.press.pressDefault';
      const btn = await page.$(sel);
      if (btn) await btn.click({ force: true });
      await page.waitForTimeout(300);
    } catch {}
  }
}



async function fetchStackViaReport(formNum) {

  const coords = await page.evaluate(getOpenReportCoordsScript(formNum));
  if (!coords) return null;

  await page.mouse.click(coords.x, coords.y);


  let found = false;
  for (let i = 0; i < 20; i++) {
    await page.waitForTimeout(500);
    found = await page.evaluate(isErrorDetailLinkVisibleScript());
    if (found) break;
  }
  if (!found) return null;


  await page.getByText('подробный текст ошибки').click();
  await page.waitForTimeout(2000);


  const raw = await page.evaluate(readLargestVisibleTextareaScript());


  try {
    await page.evaluate(clickTopCloudOkButtonScript());
    await page.waitForTimeout(300);
  } catch {}


  try {
    await page.evaluate(clickReportCloseButtonScript());
    await page.waitForTimeout(300);
  } catch {}

  return parseErrorStack(raw);
}



async function fetchStackViaHamburger(formNum) {

  try {
    const sel = formNum != null
      ? `#form${formNum}_container a.press.pressDefault`
      : 'a.press.pressDefault';
    const btn = await page.$(sel);
    if (btn) await btn.click({ force: true });
    await page.waitForTimeout(500);
  } catch {}


  await page.click('#captionbarMore', { timeout: 5000 });
  await page.waitForTimeout(1000);


  await page.getByText('О программе...', { exact: true }).click({ timeout: 5000 });
  await page.waitForTimeout(2000);


  await page.click('#aboutHyperLink', { timeout: 5000 });


  let raw = null;
  for (let i = 0; i < 20; i++) {
    await page.waitForTimeout(500);
    raw = await page.evaluate(() => {
      const el = document.getElementById('errJournalInput');
      return (el && el.offsetWidth > 0 && el.value.length > 50) ? el.value : null;
    });
    if (raw) break;
  }
  if (!raw) return null;


  const separator = / - - - - /;
  const errSection = raw.indexOf('\n\n') !== -1 ? raw.substring(raw.indexOf('\n\n')) : raw;

  const errIdx = raw.indexOf('Ошибки:');
  let errorText = errIdx !== -1 ? raw.substring(errIdx + 'Ошибки:'.length).trim() : raw;

  const lines = errorText.split('\n');
  const firstBlockLines = [];
  let inBlock = false;
  for (const line of lines) {
    if (separator.test(line)) {
      if (inBlock) break;
      inBlock = true;
      continue;
    }
    if (inBlock) firstBlockLines.push(line);
  }
  const firstBlock = firstBlockLines.join('\n').trim();


  return parseErrorStack(firstBlock || errorText);
}
