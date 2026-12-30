import { page, MAX_WAIT, BUSY_MAX_WAIT, POLL_INTERVAL, STABLE_CYCLES } from './state.mjs';
import { detectFormScript } from '../../dom.mjs';



export async function waitForStable(previousFormNum = null) {
  let stableCount = 0;
  let lastSnapshot = '';
  const start = Date.now();
  let deadline = start + MAX_WAIT;

  while (Date.now() < deadline) {
    await page.waitForTimeout(POLL_INTERVAL);


    const status = await page.evaluate(`(() => {
      const loading = document.querySelector('.loadingImage, .waitCurtain, .progressBar');
      const isLoading = loading && loading.offsetWidth > 0;
      // While a dynamic list is still searching, 1C floats a state window over the grid
      // ("Поиск…") — and NOTHING else in the DOM says so: the old rows stay put, the element
      // counters below don't move, so the page looks perfectly stable with stale data.
      // Match busy markers by text, never "state window present": the same carrier also holds
      // TERMINAL report messages ("Отчет не сформирован", "Не установлено значение параметра"),
      // and waiting for those to disappear would hang until the timeout on every report.
      const busy = [...document.querySelectorAll('.stateWindowSupportSurface')].some(el =>
        el.offsetWidth > 0 && /^\\s*(Поиск|Ожид|Searching|Please wait)/i.test(el.innerText || ''));
      const formCount = document.querySelectorAll('input.editInput[id], a.press[id]').length;
      return { isLoading, busy, formCount };
    })()`);





    if (status.busy) {
      deadline = Math.min(Date.now() + MAX_WAIT, start + BUSY_MAX_WAIT);
      stableCount = 0;
      continue;
    }

    if (status.isLoading) {
      stableCount = 0;
      continue;
    }


    const snapshot = String(status.formCount);
    if (snapshot === lastSnapshot) {
      stableCount++;
    } else {
      stableCount = 0;
      lastSnapshot = snapshot;
    }


    if (previousFormNum !== null && stableCount === 1) {
      const currentForm = await page.evaluate(detectFormScript());
      if (currentForm !== previousFormNum) {

      }
    }

    if (stableCount >= STABLE_CYCLES) return;
  }

}



export async function startNetworkMonitor() {
  const client = await page.context().newCDPSession(page);
  await client.send('Network.enable');

  let pending = 0;
  let total = 0;
  let lastZeroTime = null;
  const DEBOUNCE = 300;

  client.on('Network.requestWillBeSent', () => {
    pending++;
    total++;
    lastZeroTime = null;
  });
  client.on('Network.loadingFinished', () => {
    if (--pending === 0) lastZeroTime = Date.now();
  });
  client.on('Network.loadingFailed', () => {
    if (--pending === 0) lastZeroTime = Date.now();
  });

  return {

    async waitDone(timeout = 10000) {
      const start = Date.now();
      while (Date.now() - start < timeout) {
        await page.waitForTimeout(50);


        const ui = await page.evaluate(`(() => {
          const modal = document.querySelector('#modalSurface:not([style*="display: none"])');
          const balloon = document.querySelector('.balloon');
          const confirm = document.querySelector('.confirm');
          return !!(modal || balloon || confirm);
        })()`);
        if (ui) return;


        if (total > 0 && pending === 0 && lastZeroTime !== null) {
          if (Date.now() - lastZeroTime >= DEBOUNCE) return;
        }
      }
    },

    async cleanup() {
      await client.send('Network.disable').catch(() => {});
      await client.detach().catch(() => {});
    }
  };
}



export async function waitForCondition(evalScript, timeout = 2000) {
  const start = Date.now();
  while (Date.now() - start < timeout) {
    const result = await page.evaluate(evalScript);
    if (result) return result;
    await page.waitForTimeout(100);
  }
  return null;
}
