import { page, recorder, ensureConnected } from '../core/state.mjs';
import { detectFormScript, closeCrossScript } from '../../dom.mjs';
import { dismissPendingErrors, checkForErrors, detectPlatformDialogs, closePlatformDialogs } from '../core/errors.mjs';
import { waitForStable } from '../core/wait.mjs';
import { returnFormState } from '../core/helpers.mjs';
import { getFormState } from './state.mjs';



function pickConfirmationLabel(message, save) {
  const question = (String(message || '').match(/[^.!?]*\?/g) || []).pop() || '';
  if (/сохранит/i.test(question)) return save ? 'Да' : 'Нет';
  if (/закрыт/i.test(question)) return 'Да';
  return save ? 'Да' : 'Нет';
}



export async function closeForm({ save } = {}) {
  ensureConnected();
  await dismissPendingErrors();

  const pd = await detectPlatformDialogs();
  if (pd.length) {
    await closePlatformDialogs();
    await page.waitForTimeout(300);
    return returnFormState({ closed: true, closedPlatformDialogs: pd });
  }
  const beforeForm = await page.evaluate(detectFormScript());
  await page.keyboard.press('Escape');
  await waitForStable(beforeForm);
  let state = await getFormState();
  let err = await checkForErrors();
  let usedCross = false;
  let nothingToClose = false;




  if (!err?.confirmation && state.form === beforeForm) {
    const crossId = await page.evaluate(closeCrossScript());
    if (crossId) {
      await page.click(`#${crossId}`).catch(() => {});
      await waitForStable(beforeForm);
      state = await getFormState();
      err = await checkForErrors();
      usedCross = true;
    } else {



      nothingToClose = true;
    }
  }

  if (err?.confirmation) {
    if (save === true || save === false) {
      const label = pickConfirmationLabel(err.confirmation.message, save);
      const btnSel = `#form${err.confirmation.formNum}_container a.press.pressButton`;
      const btns = await page.$$(btnSel);
      for (const b of btns) {
        const txt = (await b.textContent()).trim();
        if (txt === label) {
          if (recorder) await page.waitForTimeout(500);
          await b.click({ force: true });
          await waitForStable(beforeForm);
          break;
        }
      }
      const afterForm = await page.evaluate(detectFormScript());


      return returnFormState({ closed: afterForm !== beforeForm, confirmationAnswered: label, closedViaCross: usedCross || undefined });
    }
    state.confirmation = err.confirmation;
    state.hint = 'Confirmation dialog shown. Click "Да" to confirm or "Нет" to cancel';
    return state;
  }
  return returnFormState({
    closed: state.form !== beforeForm,
    closedViaCross: usedCross || undefined,
    nothingToClose: nothingToClose || undefined,
  });
}
