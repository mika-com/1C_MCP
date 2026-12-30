import { page, ACTION_WAIT } from '../core/state.mjs';
import {
  detectFormScript, readSubmenuScript,
} from '../../dom.mjs';
import { checkForErrors } from '../core/errors.mjs';
import { waitForStable, startNetworkMonitor } from '../core/wait.mjs';
import { safeClick, returnFormState, isInputFocused } from '../core/helpers.mjs';



export async function clickFormTarget(target, ctx) {
  const { formNum, timeout } = ctx;
  let netMonitor = null;

  try {


    if (target.kind === 'button') {
      try { netMonitor = await startNetworkMonitor(); } catch {}
    }


    if (target.kind === 'tab' && !target.id && target.x && target.y) {
      await page.mouse.click(target.x, target.y);
    } else {
      const selector = `[id="${target.id}"]`;

      await safeClick(selector, { timeout: 5000 });
    }


    if (target.kind === 'submenu') {
      await page.waitForTimeout(ACTION_WAIT);
      const submenuItems = await page.evaluate(readSubmenuScript());
      const extras = { clicked: { kind: 'submenu', name: target.name } };
      if (Array.isArray(submenuItems)) {
        extras.submenu = submenuItems.map(i => i.name);
        extras.hint = 'Call web_click again with a submenu item name to select it';
      }
      return returnFormState(extras);
    }

    await waitForStable(formNum);


    const openedPopup = await page.evaluate(readSubmenuScript());
    if (Array.isArray(openedPopup) && openedPopup.length > 0) {
      return returnFormState({
        clicked: { kind: 'submenu', name: target.name },
        submenu: openedPopup.map(i => i.name),
        hint: 'Call web_click again with a submenu item name to select it',
      });
    }






    if (target.kind === 'button') {
      const postForm = await page.evaluate(detectFormScript());
      if (postForm === formNum) {
        const inGridEdit = await page.evaluate(`(() => {
          const f = document.activeElement;
          if (!f || (f.tagName !== 'INPUT' && f.tagName !== 'TEXTAREA')) return false;
          let n = f; while (n) { if (n.classList?.contains('grid')) return true; n = n.parentElement; }
          return false;
        })()`);
        if (!inGridEdit && netMonitor) {
          await netMonitor.waitDone(timeout);
          await waitForStable();
        }
      }
    }




    const extras = { clicked: { kind: target.kind, name: target.name } };
    const err = await checkForErrors();
    if (err?.confirmation) {
      extras.confirmation = err.confirmation;
      extras.hint = 'Call web_click with a button name (e.g. "Да", "Нет", "Отмена") to respond';
    }
    return returnFormState(extras);
  } finally {
    if (netMonitor) try { await netMonitor.cleanup(); } catch {}
  }
}



export async function focusFormField(target, ctx) {
  const selector = `[id="${target.id}"]`;
  await safeClick(selector, { timeout: 5000 });
  await waitForStable(ctx.formNum);
  const ok = await isInputFocused({ allowTextarea: true });
  return returnFormState({ focused: { field: target.name, id: target.id, ok } });
}
