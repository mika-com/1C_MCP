import {
  page, ensureConnected, normYo, highlightMode, ACTION_WAIT,
} from '../core/state.mjs';
import {
  detectFormScript, resolveGridScript, readTableScript,
  countGridRowsScript, isTreeGridScript, findGridHeadCenterCoordsScript,
  getSelectedOrLastRowIndexScript,
  isNotInListCloudVisibleScript, clickShowAllInNotInListCloudScript,
  sortFieldKeysByColindexScript, findCellCoordsByFieldsScript,
  findNextCellCoordsByKeyScript, findCheckboxAtPointScript,
  findRowCommitClickCoordsScript, getGridEditCheckScript,
  readActiveGridCellScript, getElementCenterCoordsByIdScript,
} from '../../dom.mjs';
import { dismissPendingErrors, checkForErrors } from '../core/errors.mjs';
import { waitForStable, waitForCondition, startNetworkMonitor } from '../core/wait.mjs';
import { highlight, unhighlight } from '../recording/highlight.mjs';
import {
  safeClick, findFieldInputId, returnFormState,
  detectNewForm as helperDetectNewForm,
  isInputFocused, isInputFocusedInGrid, findOpenPopup,
  readEdd, isEddVisible, clickEddItemViaDispatch,
} from '../core/helpers.mjs';
import { clickElement } from '../core/click.mjs';
import { resolveRowIndexByFilter } from './click-cell.mjs';
import {
  pickFromSelectionForm, isTypeDialog, pickFromTypeDialog,
  fillReferenceField, selectValue,
} from '../forms/select-value.mjs';
import { pasteText } from '../core/clipboard.mjs';



async function fillChoiceCell(formNum, text, { type = null, fieldLabel = '' } = {}) {
  const norm = (s) => normYo((s || '').toLowerCase());
  const before = await page.evaluate(`document.activeElement?.value || ''`);

  if (before && norm(before).includes(norm(text))) {
    return { ok: true, method: 'skip', value: before };
  }








  await pasteText(text, { confirm: ['Control+a', 'Control+v'] });
  let after = before, changed = false, eddSeen = false;
  for (let i = 0; i < 6; i++) {
    await page.waitForTimeout(100);
    if (await isEddVisible()) { eddSeen = true; break; }
    after = await page.evaluate(`document.activeElement?.value || ''`);
    if (after !== before && after !== '') changed = true;
  }

  if (eddSeen) {





    const edd = await readEdd();
    const items = (edd.items || []).map(i => i.name)
      .filter(i => !/^Создать[\s:]/.test(i) && !/не найдено/i.test(i) && !/показать все/i.test(i));
    const tgt = norm(text);
    const pick = items.find(i => norm(i.replace(/\s*\([^)]*\)\s*$/, '')) === tgt)
              || items.find(i => norm(i).includes(tgt));
    if (pick) {
      await clickEddItemViaDispatch(pick);
      await waitForStable();
      return { ok: true, method: 'dropdown', value: pick.replace(/\s*\([^)]*\)\s*$/, '') };
    }

    await page.keyboard.press('Escape'); await page.waitForTimeout(200);
  } else if (changed) {

    return { ok: true, method: 'direct', value: after };
  }



  if (await isEddVisible()) { await page.keyboard.press('Escape'); await page.waitForTimeout(200); }
  await page.keyboard.press('F4');
  let choiceForm = null;
  for (let cw = 0; cw < 8; cw++) {
    await page.waitForTimeout(200);
    choiceForm = await helperDetectNewForm(formNum);
    if (choiceForm !== null) break;
  }
  if (choiceForm === null) {



    if (await findOpenPopup()) {
      await page.keyboard.press('Escape');
      for (let dw = 0; dw < 4; dw++) { await page.waitForTimeout(150); if (!(await findOpenPopup())) break; }
      const nowVal = await page.evaluate(`document.activeElement?.value || ''`);
      if (nowVal && nowVal !== before) return { ok: true, method: 'direct', value: nowVal };
    }
    return { ok: false, error: 'no_selection_form', message: `Cell "${fieldLabel || text}": F4 did not open a choice form` };
  }
  if (await isTypeDialog(choiceForm)) {
    try {
      await pickFromTypeDialog(choiceForm, type || text);
    } catch (e) {
      return { ok: false, error: 'not_found', message: e.message };
    }
    await waitForStable(formNum);

    const valForm = await helperDetectNewForm(formNum);
    if (valForm !== null) {
      await page.keyboard.press('Escape'); await page.waitForTimeout(300);
      return { ok: false, error: 'type_required', message: `Cell "${fieldLabel || text}" expects { value, type }` };
    }
    return { ok: true, method: 'choice', value: text };
  }
  const pr = await pickFromSelectionForm(choiceForm, fieldLabel || text, text, formNum);
  return pr.ok ? { ok: true, method: 'form' } : { ok: false, error: pr.error, message: pr.message };
}



export async function fillTableRow(fields, { tab, add, row, table, scroll } = {}) {
  ensureConnected();
  await dismissPendingErrors();
  const formNum = await page.evaluate(detectFormScript());
  if (formNum === null) throw new Error('fillTableRow: no form found');


  let gridSelector;
  if (table) {
    const resolved = await page.evaluate(resolveGridScript(formNum, table));
    if (resolved.error) throw new Error(`fillTableRow: table "${table}" not found. Available: ${resolved.available?.map(a => a.name).join(', ') || 'none'}`);
    gridSelector = resolved.gridSelector;
  }

  try {

  if (tab) {
    await clickElement(tab);
  }




  if (row != null && typeof row === 'object') {
    row = await resolveRowIndexByFilter({ formNum, gridSelector, filter: row, gridName: table, scroll });
  }


  let addedRowIdx = -1;
  if (add) {

    addedRowIdx = await page.evaluate(countGridRowsScript(gridSelector));
    await clickElement('Добавить', { table });

    for (let aw = 0; aw < 6; aw++) {
      await page.waitForTimeout(150);
      if (await isInputFocusedInGrid()) break;
    }
  }


  if (row != null) {

    const sortedKeys = await page.evaluate(
      sortFieldKeysByColindexScript(gridSelector, Object.keys(fields).map(k => k.toLowerCase())));
    if (sortedKeys) {

      const sortedFields = {};
      for (const kl of sortedKeys) {
        const origKey = Object.keys(fields).find(k => k.toLowerCase() === kl);
        if (origKey) sortedFields[origKey] = fields[origKey];
      }

      for (const k of Object.keys(fields)) {
        if (!(k in sortedFields)) sortedFields[k] = fields[k];
      }
      fields = sortedFields;
    }

    const cellCoords = await page.evaluate(
      findCellCoordsByFieldsScript(gridSelector, row, Object.keys(fields).map(k => k.toLowerCase())));

    if (cellCoords.error) throw new Error(`fillTableRow: ${cellCoords.error}${cellCoords.total ? ' (total rows: ' + cellCoords.total + ')' : ''}`);


    const firstKey0 = Object.keys(fields)[0];
    const rawFirstVal = fields[firstKey0];
    const firstVal0 = rawFirstVal === null || rawFirstVal === undefined || rawFirstVal === ''
      ? '' : (typeof rawFirstVal === 'object' ? rawFirstVal.value : String(rawFirstVal));
    let firstFieldSkipped = false;
    if (cellCoords.currentText && firstVal0 &&
        cellCoords.currentText.toLowerCase().includes(firstVal0.toLowerCase())) {
      firstFieldSkipped = true;
      if (Object.keys(fields).length === 1) {
        return returnFormState({ filled: [{ field: firstKey0, ok: true, method: 'skip', value: cellCoords.currentText }] });
      }
    }






    if (firstVal0 !== '') {
      const checkboxInfo = await page.evaluate(findCheckboxAtPointScript(cellCoords.x, cellCoords.y));
      if (checkboxInfo !== null) {
        const desired = ['true', 'да', '1', 'yes'].includes(String(firstVal0).toLowerCase().trim());
        if (checkboxInfo.checked !== desired) {
          await page.mouse.click(checkboxInfo.x, checkboxInfo.y);
          await page.waitForTimeout(300);
        }
        const results = [{ field: firstKey0, ok: true, method: 'toggle', value: desired }];
        await waitForStable(formNum);

        const remaining = { ...fields };
        delete remaining[firstKey0];
        if (Object.keys(remaining).length > 0) {
          const more = await fillTableRow(remaining, { row, table });
          results.push(...more.filled);
        }
        return returnFormState({ filled: results });
      }
    }



    await page.mouse.click(cellCoords.x, cellCoords.y);


    if (firstVal0 === '') {
      await page.waitForTimeout(500);

      let openedForm = await helperDetectNewForm(formNum);
      if (openedForm !== null) {
        await page.keyboard.press('Escape');
        await page.waitForTimeout(500);
      } else {

        await page.mouse.dblclick(cellCoords.x, cellCoords.y);
        await page.waitForTimeout(500);
        openedForm = await helperDetectNewForm(formNum);
        if (openedForm !== null) {
          await page.keyboard.press('Escape');
          await page.waitForTimeout(500);
        }
      }
      await page.keyboard.press('Shift+F4');
      await page.waitForTimeout(300);
      const results = [{ field: firstKey0, ok: true, method: 'clear', value: '' }];

      const remaining = { ...fields };
      delete remaining[firstKey0];
      if (Object.keys(remaining).length > 0) {
        const more = await fillTableRow(remaining, { row, table });
        results.push(...more.filled);
      }
      return returnFormState({ filled: results });
    }

    let inEdit = false;
    let directEditForm = null;
    for (let dw = 0; dw < 4; dw++) {
      await page.waitForTimeout(150);
      inEdit = await isInputFocused();
      if (inEdit) break;
      directEditForm = await helperDetectNewForm(formNum);
      if (directEditForm !== null) break;
    }

    if (!inEdit && directEditForm === null) {
      await page.mouse.dblclick(cellCoords.x, cellCoords.y);
      for (let dw = 0; dw < 4; dw++) {
        await page.waitForTimeout(150);
        inEdit = await isInputFocused();
        if (inEdit) break;
        directEditForm = await helperDetectNewForm(formNum);
        if (directEditForm !== null) break;
      }
    }

    if (!inEdit && directEditForm === null) {
      await page.keyboard.press('F4');
      for (let fw = 0; fw < 8; fw++) {
        await page.waitForTimeout(200);
        inEdit = await isInputFocused();
        if (inEdit) break;
        directEditForm = await helperDetectNewForm(formNum);
        if (directEditForm !== null) break;
      }
    }



    if (inEdit && directEditForm === null) {
      const isTreeGrid = await page.evaluate(isTreeGridScript(gridSelector));
      if (isTreeGrid) {
        await page.keyboard.press('F4');
        for (let fw = 0; fw < 8; fw++) {
          await page.waitForTimeout(200);
          directEditForm = await helperDetectNewForm(formNum);
          if (directEditForm !== null) break;
        }

      }
    }



    if (directEditForm !== null) {
      const pending = new Map();
      for (const [key, val] of Object.entries(fields)) {
        if (val && typeof val === 'object' && 'value' in val) {
          pending.set(key, { value: String(val.value), type: val.type || null, filled: false });
        } else {
          pending.set(key, { value: String(val), type: null, filled: false });
        }
      }
      const results = [];


      async function directEditPick(openedForm, key, info) {
        let selForm = openedForm;

        if (await isTypeDialog(selForm)) {
          if (info.type) {
            await pickFromTypeDialog(selForm, info.type);
            await waitForStable(selForm);

            selForm = await helperDetectNewForm(formNum);
            if (selForm === null) {
              return { field: key, ok: false, error: 'no_selection_after_type', message: `Type selected but no selection form opened for "${key}"` };
            }
          } else {



            try {
              await pickFromTypeDialog(selForm, info.value);
            } catch (e) {
              return { field: key, ok: false, error: 'not_found', message: e.message };
            }
            await waitForStable(formNum);
            const after = await helperDetectNewForm(formNum);
            if (after !== null) {
              await page.keyboard.press('Escape');
              await page.waitForTimeout(300);
              return { field: key, ok: false, error: 'type_required', message: `Cell "${key}" expects { value, type }` };
            }
            return { field: key, ok: true, method: 'choice' };
          }
        }
        const pr = await pickFromSelectionForm(selForm, key, info.value, formNum);
        return pr.ok ? { field: key, ok: true, method: 'form' } : { field: key, ok: false, error: pr.error, message: pr.message };
      }


      const firstKey = Object.keys(fields)[0];
      const firstInfo = pending.get(firstKey);
      if (firstFieldSkipped) {
        firstInfo.filled = true;
        results.push({ field: firstKey, ok: true, method: 'skip', value: cellCoords.currentText });

        await page.keyboard.press('Escape');
        await waitForStable(formNum);
      } else {
        const pickResult = await directEditPick(directEditForm, firstKey, firstInfo);
        firstInfo.filled = true;
        results.push(pickResult);
      }


      for (const [key, info] of pending) {
        if (info.filled) continue;

        const nextCoords = await page.evaluate(findNextCellCoordsByKeyScript(gridSelector, row, key));
        if (!nextCoords) {
          info.filled = true;
          results.push({ field: key, ok: false, error: 'column_not_found', message: `Column for "${key}" not found` });
          continue;
        }

        if (nextCoords.currentText && info.value &&
            nextCoords.currentText.toLowerCase().includes(info.value.toLowerCase())) {
          info.filled = true;
          results.push({ field: key, ok: true, method: 'skip', value: nextCoords.currentText });
          continue;
        }
        await page.mouse.dblclick(nextCoords.x, nextCoords.y);
        await page.waitForTimeout(300);

        const inInputAfterDblclick = await isInputFocusedInGrid();

        let selForm = await helperDetectNewForm(formNum);
        if (selForm === null && inInputAfterDblclick) {


          const activeCell = await page.evaluate(readActiveGridCellScript());
          if (activeCell.buttonKind === 'choice') {
            const r = await fillChoiceCell(formNum, info.value, { type: info.type, fieldLabel: key });
            info.filled = true;
            results.push(r.ok
              ? { field: key, ok: true, method: r.method, ...(r.value !== undefined ? { value: r.value } : {}) }
              : { field: key, ok: false, error: r.error, message: r.message });
            continue;
          }

          await pasteText(info.value, { confirm: ['Control+a', 'Control+v'] });
          await page.waitForTimeout(400);

          if (await isEddVisible()) {
            await page.keyboard.press('Escape');
            await page.waitForTimeout(200);
          }
          info.filled = true;
          results.push({ field: key, ok: true, method: 'paste' });
          continue;
        }

        if (selForm === null) {
          for (let attempt = 0; attempt < 2 && selForm === null; attempt++) {
            if (attempt === 1) await page.keyboard.press('F4');
            for (let sw = 0; sw < 6; sw++) {
              await page.waitForTimeout(200);
              selForm = await helperDetectNewForm(formNum);
              if (selForm !== null) break;
            }
          }
        }
        if (selForm === null) {
          info.filled = true;
          results.push({ field: key, ok: false, error: 'no_selection_form', message: `Dblclick on "${key}" did not open selection form` });
          continue;
        }
        const pr = await directEditPick(selForm, key, info);
        info.filled = true;
        results.push(pr);
      }


      const commitCoords = await page.evaluate(findRowCommitClickCoordsScript(gridSelector, row));
      if (commitCoords) {
        await page.mouse.click(commitCoords.x, commitCoords.y);
      } else {
        await page.keyboard.press('Escape');
      }
      await waitForStable(formNum);
      return returnFormState({ filled: results });
    }

    if (!inEdit) throw new Error(`fillTableRow: click on row ${row} did not enter edit mode`);
  } else {

    const editCheck = await page.evaluate(getGridEditCheckScript());

    if (!editCheck.inEdit) {
      throw new Error('fillTableRow: not in grid edit mode. Use add:true or click a cell first.');
    }
  }


  const pending = new Map();
  for (const [key, val] of Object.entries(fields)) {
    if (val === null || val === undefined || val === '') {
      pending.set(key, { value: '', type: null, filled: false });
    } else if (val && typeof val === 'object' && 'value' in val) {
      const innerVal = val.value;
      pending.set(key, {
        value: innerVal === null || innerVal === undefined || innerVal === '' ? '' : String(innerVal),
        type: val.type || null, filled: false
      });
    } else {
      pending.set(key, { value: String(val), type: null, filled: false });
    }
  }

  const results = [];
  const MAX_ITER = 40;
  let prevCellId = null;
  let nonInputCount = 0;
  let firstCellId = null;

  for (let iter = 0; iter < MAX_ITER; iter++) {





    if ([...pending.values()].every(p => p.filled)) break;

    const cell = await page.evaluate(readActiveGridCellScript());

    if (cell.tag !== 'INPUT' || !cell.fullName) {

      nonInputCount++;

      const onlyCheckboxLeft = [...pending.values()].every(p => p.filled ||
        ['true', 'false', 'да', 'нет', '1', '0', 'yes', 'no'].includes(p.value.toLowerCase().trim()));
      if (nonInputCount > 3 || onlyCheckboxLeft) break;
      await page.keyboard.press('Tab');
      await page.waitForTimeout(300);
      continue;
    }
    nonInputCount = 0;


    if (firstCellId === null) firstCellId = cell.id;
    else if (cell.id === firstCellId) break;


    if (cell.id === prevCellId) {
      await page.keyboard.press('Tab');
      await page.waitForTimeout(500);
      prevCellId = null;
      continue;
    }
    prevCellId = cell.id;


    const cellLower = cell.fullName.toLowerCase();
    let matchedKey = null;
    for (const [key, info] of pending) {
      if (info.filled) continue;
      const kl = key.toLowerCase();
      if (cellLower === kl || cellLower.endsWith(kl) || cellLower.includes(kl)) {
        matchedKey = key;
        break;
      }

      const klNoSpace = kl.replace(/[\s\-]+/g, '');
      if (klNoSpace && (cellLower.endsWith(klNoSpace) || cellLower.includes(klNoSpace))) {
        matchedKey = key;
        break;
      }
    }


    if (!matchedKey && cell.headerText) {
      const htLower = cell.headerText.toLowerCase();
      for (const [key, info] of pending) {
        if (info.filled) continue;
        const kl = key.toLowerCase();
        if (htLower === kl || htLower.endsWith(kl) || htLower.includes(kl)) {
          matchedKey = key;
          break;
        }
      }
    }

    if (!matchedKey) {

      await page.keyboard.press('Tab');
      await page.waitForTimeout(300);
      continue;
    }

    const info = pending.get(matchedKey);
    const text = info.value;


    if (text === '') {
      await page.keyboard.press('Shift+F4');
      await page.waitForTimeout(300);
      info.filled = true;
      results.push({ field: matchedKey, cell: cell.fullName, ok: true, method: 'clear', value: '' });
      if ([...pending.values()].every(p => p.filled)) break;
      await page.keyboard.press('Tab');
      await page.waitForTimeout(500);
      continue;
    }


    if (info.type) {
      await page.keyboard.press('Shift+F4');
      await page.waitForTimeout(300);
      await page.keyboard.press('F4');

      let typeForm = null;
      for (let tw = 0; tw < 6; tw++) {
        await page.waitForTimeout(200);
        typeForm = await helperDetectNewForm(formNum);
        if (typeForm !== null) break;
      }
      if (typeForm !== null && await isTypeDialog(typeForm)) {
        await pickFromTypeDialog(typeForm, info.type);
        await waitForStable(typeForm);

        const selForm = await helperDetectNewForm(formNum);
        if (selForm === null) {

          let hasPopup = null;
          for (let pw = 0; pw < 5; pw++) {
            await page.waitForTimeout(200);
            hasPopup = await findOpenPopup();
            if (hasPopup) break;
          }
          if (hasPopup) {
            await page.keyboard.press('Escape');

            for (let dw = 0; dw < 4; dw++) {
              await page.waitForTimeout(150);
              if (!(await findOpenPopup())) break;
            }
          }

          const inInput = await isInputFocused({ allowTextarea: true });
          if (!inInput) {
            const cellRect = await page.evaluate(getElementCenterCoordsByIdScript(cell.id));
            if (cellRect) {
              await page.mouse.dblclick(cellRect.x, cellRect.y);

              for (let fw = 0; fw < 4; fw++) {
                await page.waitForTimeout(150);
                if (await isInputFocused({ allowTextarea: true })) break;
              }
            }
          }
          await pasteText(text, { confirm: ['Control+a', 'Control+v'] });
          await page.waitForTimeout(400);
          await page.keyboard.press('Tab');
          await page.waitForTimeout(300);
          info.filled = true;
          results.push({ field: matchedKey, cell: cell.fullName, ok: true, method: 'type-direct', type: info.type });
          continue;
        }
        const pickResult = await pickFromSelectionForm(selForm, matchedKey, text, formNum);
        info.filled = true;
        results.push(pickResult.ok
          ? { field: matchedKey, cell: cell.fullName, ok: true, method: 'form', type: info.type }
          : { field: matchedKey, cell: cell.fullName, ok: false,
              error: pickResult.error, message: pickResult.message });
        continue;
      }

      if (typeForm !== null) {
        await page.keyboard.press('Escape');
        await page.waitForTimeout(300);
      }
      info.filled = true;
      results.push({ field: matchedKey, cell: cell.fullName, ok: false,
        error: 'type_dialog_failed',
        message: `Cell "${matchedKey}": F4 did not open type dialog for type "${info.type}"` });
      await page.keyboard.press('Tab');
      await page.waitForTimeout(500);
      continue;
    }




    if (cell.buttonKind === 'choice') {
      const r = await fillChoiceCell(formNum, text, { type: info.type, fieldLabel: matchedKey });
      info.filled = true;
      results.push(r.ok
        ? { field: matchedKey, cell: cell.fullName, ok: true, method: r.method, ...(r.value !== undefined ? { value: r.value } : {}) }
        : { field: matchedKey, cell: cell.fullName, ok: false, error: r.error, message: r.message });

      if ([...pending.values()].every(p => p.filled)) break;
      await page.keyboard.press('Tab'); await page.waitForTimeout(500);
      continue;
    }


    await page.keyboard.press('Control+A');
    await pasteText(text);
    await page.waitForTimeout(1500);


    const inputAfterPaste = await page.evaluate(`document.activeElement?.value || ''`);
    if (!inputAfterPaste && text) {

      info.filled = true;
      results.push({ field: matchedKey, cell: cell.fullName, ok: false,
        error: 'type_required',
        message: `Cell "${matchedKey}" rejected text input (composite-type). Use { value: '...', type: 'Тип' } syntax` });
      await page.keyboard.press('Tab');
      await page.waitForTimeout(500);
      continue;
    }


    const edd = await readEdd();
    const eddItems = edd.visible ? edd.items.map(i => i.name) : null;

    if (eddItems && eddItems.length > 0) {



      const realItems = eddItems.filter(i => !/^Создать[\s:]/.test(i));

      if (realItems.length > 0) {
        const tgt = normYo(text.toLowerCase());
        let pick = realItems.find(i =>
          normYo(i.replace(/\s*\([^)]*\)\s*$/, '').toLowerCase()) === tgt);
        if (!pick) pick = realItems.find(i => normYo(i.toLowerCase()).includes(tgt));

        if (pick) {

          await clickEddItemViaDispatch(pick);
          await waitForStable();
          info.filled = true;
          results.push({ field: matchedKey, cell: cell.fullName, ok: true,
            method: 'dropdown', value: pick.replace(/\s*\([^)]*\)\s*$/, '') });
        } else {




          await page.keyboard.press('Escape');
          await page.waitForTimeout(300);
          await page.keyboard.press('Control+A');
          await page.keyboard.press('Delete');
          await page.waitForTimeout(200);
          info.filled = true;
          results.push({ field: matchedKey, cell: cell.fullName, ok: false,
            error: 'not_found', message: `No match for "${text}" in autocomplete` });
        }
      } else {

        await page.keyboard.press('Escape');
        await page.waitForTimeout(300);
        info.filled = true;
        results.push({ field: matchedKey, cell: cell.fullName, ok: false,
          error: 'not_found', message: `No match for "${text}"` });
      }


      if ([...pending.values()].every(p => p.filled)) break;

      await page.keyboard.press('Tab');
      await page.waitForTimeout(500);
      continue;
    }


    await page.keyboard.press('Tab');
    await page.waitForTimeout(1000);


    const notInList = await page.evaluate(isNotInListCloudVisibleScript());

    if (notInList) {

      const clickedShowAll = await page.evaluate(clickShowAllInNotInListCloudScript());

      if (clickedShowAll) {
        await waitForStable(formNum);

        const selForm = await helperDetectNewForm(formNum, { strict: true });

        if (selForm !== null) {
          const pickResult = await pickFromSelectionForm(selForm, matchedKey, text, formNum);
          info.filled = true;
          if (pickResult.ok) {
            results.push({ field: matchedKey, cell: cell.fullName, ok: true, method: 'form' });
            continue;
          }

          results.push({ field: matchedKey, cell: cell.fullName, ok: false,
            error: pickResult.error, message: pickResult.message });
        } else {
          info.filled = true;
          results.push({ field: matchedKey, cell: cell.fullName, ok: false,
            error: 'not_found', message: `Value "${text}" not in list` });
        }
      } else {
        info.filled = true;
        results.push({ field: matchedKey, cell: cell.fullName, ok: false,
          error: 'not_found', message: `Value "${text}" not in list` });
      }




      await page.keyboard.press('Escape');
      await page.waitForTimeout(300);
      await page.keyboard.press('Control+A');
      await page.keyboard.press('Delete');
      await page.waitForTimeout(300);
      await page.keyboard.press('Tab');
      await page.waitForTimeout(500);
      continue;
    }


    const newForm = await helperDetectNewForm(formNum);

    if (newForm !== null) {
      if (await isTypeDialog(newForm)) {

        if (info.type) {
          await pickFromTypeDialog(newForm, info.type);
          await waitForStable(newForm);

          const selForm = await helperDetectNewForm(formNum);
          if (selForm === null) {

            let hasPopup = null;
            for (let pw = 0; pw < 5; pw++) {
              await page.waitForTimeout(200);
              hasPopup = await findOpenPopup();
              if (hasPopup) break;
            }
            if (hasPopup) {
              await page.keyboard.press('Escape');
              for (let dw = 0; dw < 4; dw++) {
                await page.waitForTimeout(150);
                if (!(await findOpenPopup())) break;
              }
            }
            const inInput = await isInputFocused({ allowTextarea: true });
            if (!inInput) {
              const cellRect = await page.evaluate(getElementCenterCoordsByIdScript(cell.id));
              if (cellRect) {
                await page.mouse.dblclick(cellRect.x, cellRect.y);
                for (let fw = 0; fw < 4; fw++) {
                  await page.waitForTimeout(150);
                  if (await isInputFocused({ allowTextarea: true })) break;
                }
              }
            }
            await pasteText(text, { confirm: ['Control+a', 'Control+v'] });
            await page.waitForTimeout(400);
            await page.keyboard.press('Tab');
            await page.waitForTimeout(300);
            info.filled = true;
            results.push({ field: matchedKey, cell: cell.fullName, ok: true, method: 'type-direct', type: info.type });
            continue;
          }
          const pickResult = await pickFromSelectionForm(selForm, matchedKey, text, formNum);
          info.filled = true;
          results.push(pickResult.ok
            ? { field: matchedKey, cell: cell.fullName, ok: true, method: 'form', type: info.type }
            : { field: matchedKey, cell: cell.fullName, ok: false,
                error: pickResult.error, message: pickResult.message });
          continue;
        } else {

          await page.keyboard.press('Escape');
          await page.waitForTimeout(300);
          await page.keyboard.press('Control+A');
          await page.keyboard.press('Delete');
          await page.waitForTimeout(300);
          await page.keyboard.press('Tab');
          await page.waitForTimeout(500);
          info.filled = true;
          results.push({ field: matchedKey, cell: cell.fullName, ok: false,
            error: 'type_required',
            message: `Cell "${matchedKey}" opened a type selection dialog. Use { value: '...', type: 'Тип' } syntax` });
          continue;
        }
      }

      const pickResult = await pickFromSelectionForm(newForm, matchedKey, text, formNum);
      info.filled = true;
      results.push(pickResult.ok
        ? { field: matchedKey, cell: cell.fullName, ok: true, method: 'form' }
        : { field: matchedKey, cell: cell.fullName, ok: false,
            error: pickResult.error, message: pickResult.message });
      continue;
    }


    info.filled = true;
    results.push({ field: matchedKey, cell: cell.fullName, ok: true, method: 'direct' });


    if ([...pending.values()].every(p => p.filled)) break;

  }





  const commitTarget = await page.evaluate(findGridHeadCenterCoordsScript(gridSelector));
  if (commitTarget) {
    await page.mouse.click(commitTarget.x, commitTarget.y);
    await page.waitForTimeout(500);
  } else {

    await page.keyboard.press('Tab');
    await page.waitForTimeout(500);
  }


  const err = await checkForErrors();
  if (err?.modal) {
    try {
      const btn = await page.$('a.press.pressDefault');
      if (btn) { await btn.click(); await page.waitForTimeout(500); }
    } catch {   }
  }

  const notFilled = [...pending].filter(([_, info]) => !info.filled).map(([key]) => key);


  if (notFilled.length > 0) {
    const checkboxFields = {};
    for (const key of notFilled) {
      const val = String(pending.get(key).value).toLowerCase().trim();
      if (['true', 'false', 'да', 'нет', '1', '0', 'yes', 'no'].includes(val)) {
        checkboxFields[key] = pending.get(key).value;
      }
    }
    if (Object.keys(checkboxFields).length > 0) {

      const currentRow = addedRowIdx >= 0 ? addedRowIdx : (row != null ? row : await page.evaluate(getSelectedOrLastRowIndexScript(gridSelector))
      );
      if (currentRow >= 0) {
        const more = await fillTableRow(checkboxFields, { row: currentRow, table });
        results.push(...more.filled);
        for (const key of Object.keys(checkboxFields)) {
          const idx = notFilled.indexOf(key);
          if (idx >= 0) notFilled.splice(idx, 1);
        }
      }
    }
  }

  const extras = { filled: results };
  if (notFilled.length > 0) extras.notFilled = notFilled;
  return returnFormState(extras);

  } catch (e) {
    if (e.message.startsWith('fillTableRow:')) throw e;
    throw new Error(`fillTableRow: ${e.message}`);
  }
}
