import { page } from './state.mjs';
import { dismissPendingErrors, checkForErrors } from './errors.mjs';
import { getFormState } from '../forms/state.mjs';
import {
  detectNewFormScript,
  isInputFocusedScript,
  isInputFocusedInGridScript,
  findOpenPopupScript,
  readEddScript,
  isEddVisibleScript,
  clickEddItemViaDispatchScript,
  clickShowAllInEddScript,
} from '../../dom.mjs';



export async function safeClick(selector, { timeout, dismissErrors = false } = {}) {
  const baseOpts = timeout != null ? { timeout } : {};
  try {
    await page.click(selector, baseOpts);
  } catch (e) {
    if (!e.message.includes('intercepts pointer events')) throw e;
    try {
      await page.click(selector, { ...baseOpts, force: true });
    } catch (e2) {
      if (!e2.message.includes('intercepts pointer events')) throw e2;
      if (dismissErrors) await dismissPendingErrors();
      await page.keyboard.press('Escape');
      await page.waitForTimeout(500);
      await page.click(selector, baseOpts);
    }
  }
}



export async function findFieldInputId(formNum, fieldName) {
  return await page.evaluate(`(() => {
    const p = 'form${formNum}_';
    const name = ${JSON.stringify(fieldName)};
    const el = document.querySelector('[id="' + p + name + '"], [id="' + p + name + '_i0"]');
    return el ? el.id : null;
  })()`);
}



export async function detectNewForm(prevFormNum, { strict = false } = {}) {
  return page.evaluate(detectNewFormScript(prevFormNum, { strict }));
}



export async function isInputFocused({ allowTextarea = false } = {}) {
  return page.evaluate(isInputFocusedScript({ allowTextarea }));
}



export async function isInputFocusedInGrid({ gridSelector } = {}) {
  return page.evaluate(isInputFocusedInGridScript(gridSelector));
}



export async function findOpenPopup() {
  return page.evaluate(findOpenPopupScript());
}



export async function readEdd() {
  return page.evaluate(readEddScript());
}



export async function isEddVisible() {
  return page.evaluate(isEddVisibleScript());
}



export async function clickEddItemViaDispatch(itemName) {
  return page.evaluate(clickEddItemViaDispatchScript(itemName));
}



export async function clickShowAllInEdd() {
  return page.evaluate(clickShowAllInEddScript());
}



export async function returnFormState(extras = {}) {
  const state = await getFormState();
  Object.assign(state, extras);
  const err = await checkForErrors();
  if (err) state.errors = err;
  return state;
}



export async function modifierClick(x, y, modifier, { dbl = false } = {}) {
  const modKey = modifier === 'ctrl' ? 'Control' : modifier === 'shift' ? 'Shift' : null;
  if (modKey) await page.keyboard.down(modKey);
  if (dbl) await page.mouse.dblclick(x, y);
  else await page.mouse.click(x, y);
  if (modKey) await page.keyboard.up(modKey);
}
