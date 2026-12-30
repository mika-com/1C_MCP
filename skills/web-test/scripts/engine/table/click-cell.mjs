import { page } from '../core/state.mjs';
import { waitForStable } from '../core/wait.mjs';
import { modifierClick, returnFormState, isInputFocusedInGrid } from '../core/helpers.mjs';
import { scrollHorizontallyByKey } from '../core/scroll-horiz.mjs';
import {
  findGridCellScript, findFocusCellScript, snapshotGridScript,
} from '../../dom.mjs';

const REVEAL_DEFAULT_LIMIT = 50;
const PD_WAIT_MS = 300;
const FOCUS_WAIT_MS = 150;



function assertNotPictureFilter(filter) {
  for (const [k, v] of Object.entries(filter)) {
    if (typeof v === 'string' && /^pic:\d+$/.test(v.trim())) {
      throw new Error(`clickElement: "${v}" is a readTable picture value (column "${k}"), not selectable text — it can't be used as a row filter. Filter by a text column (e.g. name/number) instead.`);
    }
  }
}



export async function resolveRowIndexByFilter({ formNum, gridSelector, filter, gridName, scroll }) {
  assertNotPictureFilter(filter);
  const target = { row: filter, column: Object.keys(filter)[0] };
  let cell = await page.evaluate(findGridCellScript(formNum, gridSelector, target));
  if (cell?.error === 'row_not_found' && scroll) {
    cell = await revealAndFindCell({ formNum, gridSelector, target, scroll });
  }
  if (cell?.error) throw cellError(cell, target, gridName, scroll, 'fillTableRow');
  return cell.rowIdx;
}



export async function clickGridCell(target, ctx) {
  const { formNum, gridSelector, gridName, modifier, dblclick, scroll } = ctx;

  if (target?.row && typeof target.row === 'object') assertNotPictureFilter(target.row);


  let cell = await page.evaluate(findGridCellScript(formNum, gridSelector, target));


  if (cell?.error === 'row_not_found' && scroll && target.row && typeof target.row === 'object') {
    cell = await revealAndFindCell({ formNum, gridSelector, target, scroll });
  }

  if (cell?.error) throw cellError(cell, target, gridName, scroll);


  if (!cell.visible) {
    await scrollGridToCell({ formNum, gridSelector, target, cell });
    cell = await page.evaluate(findGridCellScript(formNum, gridSelector, target));
    if (cell?.error) {
      throw new Error(`clickElement: cell vanished after horizontal scroll: ${cell.error}`);
    }
    if (!cell.visible) {


      const ctxMsg = gridName ? ` in table "${gridName}"` : '';
      throw new Error(`clickElement: horizontal scroll could not reach column "${cell.columnText}"${ctxMsg} (cell still at x=${cell.cellX}, viewport ends at ${cell.gridRight}).`);
    }
  }


  await modifierClick(cell.x, cell.y, modifier, { dbl: !!dblclick });
  await waitForStable();
  return returnFormState({
    clicked: {
      kind: 'gridCell',
      row: target.row,
      column: cell.columnText,
      ...(dblclick ? { dblclick: true } : {}),
      ...(modifier ? { modifier } : {}),
    },
  });
}

function cellError(cell, target, gridName, scroll, who = 'clickElement') {
  const ctxMsg = gridName ? ` in table "${gridName}"` : '';
  if (cell.error === 'row_not_found') {
    const hint = scroll
      ? ' (reveal-loop exhausted)'
      : ' — pass { scroll: true } to scan beyond the current DOM window';
    return new Error(`${who}: row matching ${JSON.stringify(target.row)} not found${ctxMsg}${hint}.`);
  }
  if (cell.error === 'column_not_found' || cell.error === 'filter_column_not_found') {
    return new Error(`${who}: column "${cell.column}" not found${ctxMsg}. Available: ${(cell.available || []).join(', ')}`);
  }
  if (cell.error === 'row_out_of_range') {
    return new Error(`${who}: row index ${cell.row} out of range${ctxMsg} (loaded: ${cell.loaded}). Note: row index is into current DOM window, not absolute — long lists are virtualized.`);
  }
  return new Error(`${who}: cannot resolve cell ${JSON.stringify(target)}${ctxMsg}: ${cell.error}`);
}



async function revealAndFindCell({ formNum, gridSelector, target, scroll }) {
  const limit = typeof scroll === 'number' ? scroll : REVEAL_DEFAULT_LIMIT;

  const focusPt = await page.evaluate(findFocusCellScript(gridSelector));
  if (!focusPt) return { error: 'no_focusable_cell' };
  await page.mouse.click(focusPt.x, focusPt.y);
  await page.waitForTimeout(FOCUS_WAIT_MS);


  if (await isInputFocusedInGrid({ gridSelector })) {
    await page.keyboard.press('Escape');
    await page.waitForTimeout(150);
  }

  let prevSnap = await page.evaluate(snapshotGridScript(gridSelector));
  for (let i = 0; i < limit; i++) {
    await page.keyboard.press('PageDown');
    await page.waitForTimeout(PD_WAIT_MS);

    const cell = await page.evaluate(findGridCellScript(formNum, gridSelector, target));
    if (!cell?.error) return cell;

    const snap = await page.evaluate(snapshotGridScript(gridSelector));





    const reachedEnd = snap && (
      snap.hasBelow === false
      || (snap.hasBelow == null
        && snap.firstText === prevSnap?.firstText
        && snap.lastText === prevSnap?.lastText
        && snap.selIdx === prevSnap?.selIdx
        && snap.lineCount === prevSnap?.lineCount)
    );
    if (reachedEnd) return { error: 'row_not_found', filter: target.row };
    prevSnap = snap;
  }
  return { error: 'row_not_found', filter: target.row };
}



async function scrollGridToCell({ formNum, gridSelector, target, cell }) {
  const direction = cell.cellX > cell.gridRight ? 'ArrowRight'
                  : cell.cellRight < cell.gridX ? 'ArrowLeft'
                  : (cell.cellRight > cell.gridRight ? 'ArrowRight' : 'ArrowLeft');

  const focusPt = await page.evaluate(
    findFocusCellScript(gridSelector, { rowIdx: cell.rowIdx, direction })
  );
  if (!focusPt) throw new Error('clickElement: no visible cell to focus for horizontal scroll');
  await page.mouse.click(focusPt.x, focusPt.y);
  await page.waitForTimeout(FOCUS_WAIT_MS);


  if (await isInputFocusedInGrid({ gridSelector })) {
    await page.keyboard.press('Escape');
    await page.waitForTimeout(150);
  }

  await scrollHorizontallyByKey({
    page,
    direction,
    isFullyVisible: async () => {
      const c = await page.evaluate(findGridCellScript(formNum, gridSelector, target));
      return !!c && !c.error && c.visible;
    },
    getCenterX: async () => {
      const c = await page.evaluate(findGridCellScript(formNum, gridSelector, target));
      return c && !c.error ? c.x : null;
    },
  });
}
