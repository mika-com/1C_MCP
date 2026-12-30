import { page, ensureConnected } from '../core/state.mjs';
import { getFormStateScript } from '../../dom.mjs';
import { checkForErrors, detectPlatformDialogs } from '../core/errors.mjs';
import { readFrameTexts } from './frame-text.mjs';


export async function getFormState() {
  ensureConnected();
  const state = await page.evaluate(getFormStateScript());
  const err = await checkForErrors();
  if (err) {
    state.errors = err;
    if (err.confirmation) {
      state.confirmation = err.confirmation;
      state.hint = 'Call web_click with a button name (e.g. "Да", "Нет", "Отмена") to respond';
    }
  }


  const pd = await detectPlatformDialogs();
  if (pd.length) state.platformDialogs = pd;

  if (state?.iframes) {
    try {
      const frameTexts = await readFrameTexts(page, { formNum: state.form });
      if (frameTexts.length) state.frameTexts = frameTexts;
    } catch {   }
  }
  return state;
}
