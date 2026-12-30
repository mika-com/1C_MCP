import { page, ensureConnected, highlightMode } from './state.mjs';
import {
  detectFormScript, findClickTargetScript, resolveGridScript,
  readSubmenuScript, resolveCellTargetScript,
} from '../../dom.mjs';
import { dismissPendingErrors, checkForErrors } from './errors.mjs';
import { waitForStable } from './wait.mjs';
import { highlight, unhighlight } from '../recording/highlight.mjs';
import { modifierClick, returnFormState } from './helpers.mjs';
import {
  clickGridGroupTarget, clickGridTreeNodeTarget, clickGridRowTarget,
} from '../table/click-row.mjs';
import { clickGridCell } from '../table/click-cell.mjs';
import {
  clickConfirmationButton, tryClickPopupItem,
} from '../forms/click-popup.mjs';
import { clickFormTarget, focusFormField } from '../forms/click-form.mjs';
import { clickFormGroupTarget } from '../forms/click-group.mjs';
import {
  clickSpreadsheetCell, findSpreadsheetCellByText,
} from '../spreadsheet/spreadsheet.mjs';



export async function clickElement(text, { dblclick, table, toggle, expand, modifier, scroll, timeout } = {}) {
  ensureConnected();






  if (typeof text === 'object' && text !== null && text.column != null) {
    await dismissPendingErrors();
    const formNum = await page.evaluate(detectFormScript());
    if (formNum === null) throw new Error('clickElement: no form found');
    const route = await page.evaluate(resolveCellTargetScript(formNum, table));
    if (route.error === 'table_not_found') {
      throw new Error(`clickElement: table "${table}" not found. Available grids: ${(route.availableGrids || []).join(', ') || 'none'}`);
    }
    if (route.error) {
      throw new Error(`clickElement: no spreadsheet or grid on form to click cell in.`);
    }
    if (route.kind === 'spreadsheet') {
      return clickSpreadsheetCell(text, { dblclick, modifier });
    }

    return clickGridCell(text, {
      formNum,
      gridSelector: route.gridSelector,
      gridName: route.gridName,
      modifier, dblclick, scroll,
    });
  }

  await dismissPendingErrors();
  if (highlightMode) {
    try { await highlight(text, { table }); await page.waitForTimeout(500); await unhighlight(); } catch {}
  }

  try {

    const pending = await checkForErrors();
    if (pending?.confirmation) {
      return await clickConfirmationButton(text);
    }



    const popupItems = await page.evaluate(readSubmenuScript());
    if (Array.isArray(popupItems) && popupItems.length > 0) {
      const popupResult = await tryClickPopupItem(text, popupItems);
      if (popupResult) return popupResult;
    }


    let formNum = await page.evaluate(detectFormScript());
    if (formNum === null) throw new Error(`clickElement: no form found`);

    let gridSelector;
    if (table) {
      const resolved = await page.evaluate(resolveGridScript(formNum, table));
      if (resolved.error) throw new Error(`clickElement: table "${table}" not found. Available: ${resolved.available?.map(a => a.name).join(', ') || 'none'}`);
      gridSelector = resolved.gridSelector;
    }

    let target = await page.evaluate(findClickTargetScript(formNum, text, { tableName: table, gridSelector }));


    if (target?.error) {
      for (let retry = 0; retry < 4; retry++) {
        await page.waitForTimeout(500);
        const newForm = await page.evaluate(detectFormScript());
        if (newForm !== null && newForm !== formNum) {
          formNum = newForm;
          target = await page.evaluate(findClickTargetScript(formNum, text, { tableName: table, gridSelector }));
          if (!target?.error) break;
        }
      }
    }


    if (target?.error) {
      const ssCell = await findSpreadsheetCellByText(formNum, text);
      if (ssCell) {
        const cx = ssCell.box.x + ssCell.box.width / 2;
        const cy = ssCell.box.y + ssCell.box.height / 2;
        await modifierClick(cx, cy, modifier, { dbl: !!dblclick });
        await waitForStable();
        return returnFormState({
          clicked: { kind: 'spreadsheetCell', name: ssCell.text, ...(dblclick ? { dblclick: true } : {}) },
        });
      }
      throw new Error(`clickElement: "${text}" not found. Available: ${target.available?.join(', ') || 'none'}`);
    }




    if (target.disabled) throw new Error(`clickElement: "${text}" is disabled`);


    const ctx = { formNum, modifier, dblclick, toggle, expand, timeout, table, gridSelector };
    if (target.kind === 'formGroup') return await clickFormGroupTarget(target, ctx);
    if (target.kind === 'gridGroup' || target.kind === 'gridParent') return await clickGridGroupTarget(target, ctx);
    if (target.kind === 'gridTreeNode') return await clickGridTreeNodeTarget(target, ctx);
    if (target.kind === 'gridRow') return await clickGridRowTarget(target, ctx);
    if (target.kind === 'field') return await focusFormField(target, ctx);
    return await clickFormTarget(target, ctx);
  } finally {
    if (highlightMode) try { await unhighlight(); } catch {}
  }
}
