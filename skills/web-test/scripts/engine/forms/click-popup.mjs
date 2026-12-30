import { page, ACTION_WAIT, normYo } from '../core/state.mjs';
import { readSubmenuScript } from '../../dom.mjs';
import { waitForStable } from '../core/wait.mjs';
import { returnFormState } from '../core/helpers.mjs';



export async function clickConfirmationButton(text) {
  const btnResult = await page.evaluate(`(() => {
    const norm = s => s?.trim().replace(/\\u00a0/g, ' ') || '';
    const ny = s => s.replace(/ё/gi, 'е').replace(/\\u00a0/g, ' ');
    const target = ny(${JSON.stringify(text.toLowerCase())});
    const btns = [...document.querySelectorAll('a.press.pressButton')].filter(el => el.offsetWidth > 0);
    let best = btns.find(el => ny(norm(el.innerText).toLowerCase()) === target);
    if (!best) best = btns.find(el => ny(norm(el.innerText).toLowerCase()).includes(target));
    if (best) {
      const r = best.getBoundingClientRect();
      return { name: norm(best.innerText), x: Math.round(r.x + r.width/2), y: Math.round(r.y + r.height/2) };
    }
    return { error: 'not_found', available: btns.map(el => norm(el.innerText)).filter(Boolean) };
  })()`);
  if (btnResult?.error) {
    throw new Error(`clickElement: "${text}" not found among confirmation buttons. Available: ${btnResult.available?.join(', ') || 'none'}`);
  }
  await page.mouse.click(btnResult.x, btnResult.y);
  await waitForStable();
  return returnFormState({ clicked: { kind: 'confirmation', name: btnResult.name } });
}



export async function tryClickPopupItem(text, popupItems) {
  const target = normYo(text.toLowerCase());
  let found = popupItems.find(i => normYo(i.name.toLowerCase()) === target);
  if (!found) found = popupItems.find(i => normYo(i.name.toLowerCase()).includes(target));
  if (!found) return null;


  if (found.kind === 'submenuArrow') {


    if (found.id) {
      await page.hover(`[id="${found.id}"]`);
    } else {
      await page.mouse.move(found.x, found.y);
    }
    await page.waitForTimeout(ACTION_WAIT);
    const nestedItems = await page.evaluate(readSubmenuScript());
    const extras = { clicked: { kind: 'submenuArrow', name: found.name } };
    if (Array.isArray(nestedItems)) {
      extras.submenu = nestedItems.map(i => i.name);
      extras.hint = 'Call web_click again with a submenu item name to select it';
    }
    return returnFormState(extras);
  }




  const vpHeight = await page.evaluate('window.innerHeight');
  if (found.x && found.y && found.y > 0 && found.y < vpHeight) {
    await page.mouse.click(found.x, found.y);
  } else if (found.id) {
    await page.click(`[id="${found.id}"]:visible`);
  } else if (found.x && found.y) {
    await page.mouse.click(found.x, found.y);
  }
  await waitForStable();
  return returnFormState({ clicked: { kind: 'popupItem', name: found.name } });
}
