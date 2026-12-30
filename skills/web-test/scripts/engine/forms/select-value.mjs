import {
  page, ensureConnected, normYo, highlightMode, ACTION_WAIT,
} from '../core/state.mjs';
import {
  detectFormScript, findFieldButtonScript, resolveFieldsScript,
  readSubmenuScript, checkErrorsScript, readCloudDDScript,
  findSearchInputScript, findNamedButtonScript, findCompareTypeRadioScript, isFormVisibleScript,
  findPatternInputIdScript, isTypeDialogScript, isNotInListCloudVisibleScript,
  findChildFormByButtonScript, readTypeDialogVisibleRowsScript,
} from '../../dom.mjs';
import { scanGridRowsScript } from '../../dom/grid.mjs';
import { dismissPendingErrors, checkForErrors } from '../core/errors.mjs';
import { waitForStable, waitForCondition } from '../core/wait.mjs';
import { highlight, unhighlight } from '../recording/highlight.mjs';
import {
  safeClick, findFieldInputId, readEdd,
  detectNewForm as helperDetectNewForm,
  clickEddItemViaDispatch, clickShowAllInEdd, returnFormState,
} from '../core/helpers.mjs';
import { pasteText } from '../core/clipboard.mjs';
import { getFormState } from './state.mjs';
import { filterList, unfilterList } from '../table/filter.mjs';
import { clickElement } from '../core/click.mjs';
import { fillTableRow } from '../table/row-fill.mjs';
import { closeForm } from './close.mjs';
import { readTable } from '../table/grid.mjs';



async function scanGridRows(formNum, search) {
  return page.evaluate(scanGridRowsScript(formNum, search));
}



async function dblclickAndVerify(coords, selFormNum, fieldName) {



  await page.mouse.click(coords.x, coords.y);
  await page.waitForTimeout(200);
  await page.keyboard.press('Enter');
  await waitForStable(selFormNum);


  const stillOpen = await page.evaluate(isFormVisibleScript(selFormNum));
  if (stillOpen) {


    return { field: fieldName, ok: false, reason: 'still_open' };
  }


  const err = await page.evaluate(checkErrorsScript());
  if (err?.modal) {
    try {
      const btn = await page.$('a.press.pressDefault');
      if (btn) { await btn.click(); await page.waitForTimeout(500); }
    } catch {   }
  }
  return { field: fieldName, ok: true, method: 'form' };
}



async function advancedSearchInline(formNum, text) {
  try {

    await page.keyboard.press('Alt+f');
    await page.waitForTimeout(2000);

    const dialogForm = await page.evaluate(detectFormScript());
    if (dialogForm === formNum || dialogForm === null) return;


    const radioClicked = await page.evaluate(findCompareTypeRadioScript(dialogForm, 1));
    if (radioClicked && !radioClicked.already) {
      await page.mouse.click(radioClicked.x, radioClicked.y);
      await page.waitForTimeout(300);
    }


    const patternId = await page.evaluate(findPatternInputIdScript(dialogForm));
    if (!patternId) {
      await page.keyboard.press('Escape');
      await page.waitForTimeout(300);
      return;
    }
    await page.click(`[id="${patternId}"]`);
    await page.waitForTimeout(200);
    await page.keyboard.press('Control+A');
    await pasteText(text);
    await page.waitForTimeout(300);


    const findBtn = await page.evaluate(findNamedButtonScript('Найти'));
    if (findBtn) {
      await page.mouse.click(findBtn.x, findBtn.y);
      await page.waitForTimeout(2000);
    }


    for (let attempt = 0; attempt < 3; attempt++) {
      const dialogVisible = await page.evaluate(isFormVisibleScript(dialogForm));
      if (!dialogVisible) break;
      await page.keyboard.press('Escape');
      await page.waitForTimeout(500);
    }
    await waitForStable(formNum);
  } catch {   }
}



export async function pickFromSelectionForm(selFormNum, fieldName, search, origFormNum) {
  const isObj = !!search && typeof search === 'object';



  const searchText = typeof search === 'string'
    ? search : (isObj ? Object.values(search).join(' ') : '');
  const searchLower = normYo((searchText || '').toLowerCase());
  const hasSearch = isObj ? Object.keys(search).length > 0 : !!searchLower;




  let hadUnselectableMatch = false;
  let lastIsGroup = false;
  let lastSample = null;
  async function trySelect(row) {
    const r = await dblclickAndVerify(row, selFormNum, fieldName);
    if (r.ok) return r;
    hadUnselectableMatch = true;
    lastIsGroup = !!row.isGroup;
    return null;
  }

  async function scanAndTry(searchArg) {
    const row = await scanGridRows(selFormNum, searchArg);
    if (row?.visibleSample) lastSample = row.visibleSample;
    if (row?.x) return trySelect(row);
    return null;
  }


  if (hasSearch) {
    const r = await scanAndTry(search);
    if (r) return r;
  }


  if (isObj) {

    for (const [fld, val] of Object.entries(search)) {
      try {
        await filterList(String(val), { field: fld });
      } catch (e) {



        if (e instanceof ReferenceError || e instanceof TypeError) throw e;

      }
    }
  } else if (searchLower) {

    await advancedSearchInline(selFormNum, searchText);
  }
  if (hasSearch) {
    const r = await scanAndTry(search);
    if (r) return r;
  }


  if (typeof search === 'string' && searchLower) {
    const searchInputInfo = await page.evaluate(findSearchInputScript(selFormNum));
    if (searchInputInfo) {
      try {
        await page.click(`[id="${searchInputInfo.id}"]`);
        await page.waitForTimeout(200);
        await page.keyboard.press('Control+A');
        await pasteText(searchText);
        await page.waitForTimeout(300);
        await page.keyboard.press('Enter');
        await waitForStable(selFormNum);
      } catch {   }
      const r = await scanAndTry(search);
      if (r) return r;
    }
  }


  if (!hasSearch) {
    const r = await scanAndTry('');
    if (r) return r;
  }

  await page.keyboard.press('Escape');
  await waitForStable();
  const searchDesc = typeof search === 'string' ? '"' + search + '"' : JSON.stringify(search);
  const candidates = lastSample && lastSample.length ? ' Visible rows: ' + lastSample.join(', ') + '.' : '';
  if (hadUnselectableMatch) {
    if (lastIsGroup) {
      return { field: fieldName, error: 'not_selectable',
        message: 'Found ' + searchDesc + ' in selection form but it is a non-selectable group/folder row' };
    }


    return { field: fieldName, error: 'not_selectable',
      message: 'Matched ' + searchDesc + ' but the row could not be selected (not in the visible result — refine the search).' + candidates };
  }
  return { field: fieldName, error: 'not_found',
    message: 'No matches in selection form for ' + searchDesc + '.' + candidates };
}



export async function isTypeDialog(formNum) {
  return page.evaluate(isTypeDialogScript(formNum));
}



export async function pickFromTypeDialog(formNum, typeName) {












  const typeNorm = normYo(typeName.toLowerCase());


  async function readVisibleRows() {
    return page.evaluate(readTypeDialogVisibleRowsScript(formNum, typeNorm));
  }





  async function dismissTypeDialog() {
    for (let i = 0; i < 4; i++) {
      const stillOpen = await page.evaluate(
        `!!document.getElementById('form${formNum}_OK') || !!document.getElementById('form${formNum}_ValueList')`);
      if (!stillOpen) break;
      await page.keyboard.press('Escape');
      await page.waitForTimeout(300);
    }
  }





  function resolveExact(matches) {
    if (!matches || matches.length === 0) return null;
    if (matches.length === 1) return matches[0];
    const exact = matches.filter(m => normYo((m.text || '').toLowerCase()) === typeNorm);
    return exact.length === 1 ? exact[0] : null;
  }
  async function selectRowAndOk(row) {
    await page.mouse.click(row.x, row.y);
    await page.waitForTimeout(200);
    await page.click(`#form${formNum}_OK`, { force: true });
    await page.waitForTimeout(ACTION_WAIT);
  }

  async function focusGrid() {
    await page.evaluate(`(() => {
      const grid = document.getElementById('form${formNum}_ValueList');
      if (!grid) return;
      const body = grid.querySelector('.gridBody');
      if (body) body.focus(); else grid.focus();
    })()`);
  }


  const scan = await readVisibleRows();
  const scanPick = resolveExact(scan.matches);
  if (scanPick) { await selectRowAndOk(scanPick); return; }
  if (scan.matches.length > 1) {
    await dismissTypeDialog();
    await waitForStable();
    throw new Error(`selectValue: multiple types match "${typeName}": ${scan.matches.map(m => '"' + m.text + '"').join(', ')}. Specify a more precise type name`);
  }


  await focusGrid();
  await page.waitForTimeout(300);


  await page.keyboard.press('Control+f');
  await page.waitForTimeout(1000);


  await page.keyboard.press('Control+a');
  await pasteText(typeName);
  await page.waitForTimeout(300);


  const findFormNum = await page.evaluate(findChildFormByButtonScript(formNum, 'Find'));

  if (findFormNum === null) {
    await dismissTypeDialog();
    await waitForStable();
    throw new Error('selectValue: Ctrl+F did not open "Найти" dialog in type selection');
  }


  await page.click(`#form${findFormNum}_Find`, { force: true });




  let resolved = null, lastMatches = [], sawMatches = false;
  for (let pageStep = 0; pageStep <= 3; pageStep++) {
    if (pageStep > 0) { await focusGrid(); await page.keyboard.press('PageDown'); }
    let v = null;
    for (let w = 0; w < 5; w++) {
      await page.waitForTimeout(200);
      v = await readVisibleRows();
      if (v.matches.length) break;
    }
    if (v && v.matches.length) {
      sawMatches = true;
      lastMatches = v.matches;
      resolved = resolveExact(v.matches);
      if (resolved) break;

    } else if (sawMatches) {
      break;
    }
  }
  if (resolved) { await selectRowAndOk(resolved); return; }

  await dismissTypeDialog();
  await waitForStable();
  if (!sawMatches) {
    throw new Error(`selectValue: type "${typeName}" not found in type selection dialog` +
      `. Visible: ${(scan.visible || []).join(', ')}`);
  }
  throw new Error(`selectValue: multiple types match "${typeName}": ${lastMatches.map(m => '"' + m.text + '"').join(', ')}. Specify a more precise type name`);
}



export async function fillReferenceField(selector, fieldName, value, formNum) {
  const text = String(value);
  const escapedSel = selector.replace(/'/g, "\\'");



  const detectNewForm = () => helperDetectNewForm(formNum, { strict: true });


  async function clearField() {
    try {
      await page.click(selector, { timeout: 3000 });
      await page.keyboard.press('Shift+F4');
      await page.waitForTimeout(300);
      await page.keyboard.press('Tab');
      await page.waitForTimeout(300);
    } catch {   }
  }


  async function checkNotInListCloud() {
    return page.evaluate(isNotInListCloudVisibleScript());
  }


  await dismissPendingErrors();



  const inputId = selector.match(/\[id="(.+)"\]/)?.[1];

  const dlbId = inputId.replace(/_i\d+$/, '') + '_DLB';
  const dlbSelector = `[id="${dlbId}"]`;
  try {
    const dlbVisible = await page.evaluate(`document.querySelector('${dlbSelector.replace(/'/g, "\\'")}')?.offsetWidth > 0`);
    if (dlbVisible) {
      await page.click(dlbSelector);
      await page.waitForTimeout(1000);



      const openedForm = await detectNewForm();
      if (openedForm !== null) {
        const res = await dispatchMultiSurface(fieldName, [text], { formNum: openedForm, baseForm: formNum });
        const sel = res.selected || {};
        return { field: fieldName, ok: !sel.error, value: text, method: 'multi-select',
          ...(sel.notSelected ? { notSelected: sel.notSelected } : {}) };
      }
      const eddState = await readEdd();
      if (eddState.visible && eddState.items?.length > 0) {
        const target = normYo(text.toLowerCase());
        const candidates = eddState.items.filter(i => !i.name.startsWith('Создать'));
        let match = candidates.find(i => normYo(i.name.replace(/\s*\([^)]*\)\s*$/, '').toLowerCase()) === target);
        if (!match) match = candidates.find(i => normYo(i.name.toLowerCase()).includes(target));
        if (!match) match = candidates.find(i => {
          const name = normYo(i.name.replace(/\s*\([^)]*\)\s*$/, '').toLowerCase());
          return name.includes(target) || target.includes(name);
        });
        if (match) {
          await page.mouse.click(match.x, match.y);
          await waitForStable();
          await dismissPendingErrors();
          return { field: fieldName, ok: true, method: 'dropdown',
            value: match.name.replace(/\s*\([^)]*\)\s*$/, '') };
        }

        await page.keyboard.press('Escape');
        await page.waitForTimeout(300);
      } else if (eddState.visible) {

        await page.keyboard.press('Escape');
        await page.waitForTimeout(300);
      }
    }
  } catch {   }


  await safeClick(selector, { dismissErrors: true });



  const currentVal = await page.evaluate(`document.querySelector('${escapedSel}')?.value || ''`);
  if (currentVal) {
    await page.keyboard.press('Shift+F4');
    await page.waitForTimeout(500);
    await page.keyboard.press('Tab');
    await page.waitForTimeout(500);

    await page.click(selector);
  }


  await pasteText(text);
  await page.waitForTimeout(2000);


  const eddState = await readEdd();

  if (eddState.visible && eddState.items?.length > 0) {
    const target = normYo(text.toLowerCase());

    const candidates = eddState.items.filter(i => !i.name.startsWith('Создать'));

    if (candidates.length > 0) {

      let match = candidates.find(i => {
        const name = normYo(i.name.replace(/\s*\([^)]*\)\s*$/, '').toLowerCase());
        return name === target;
      });
      if (!match) match = candidates.find(i => normYo(i.name.toLowerCase()).includes(target));
      if (!match) match = candidates.find(i => {
        const name = normYo(i.name.replace(/\s*\([^)]*\)\s*$/, '').toLowerCase());
        return name.includes(target) || target.includes(name);
      });

      if (match) {
        await page.mouse.click(match.x, match.y);
        await waitForStable();
        await dismissPendingErrors();
        return { field: fieldName, ok: true, method: 'dropdown',
          value: match.name.replace(/\s*\([^)]*\)\s*$/, '') };
      }

      await page.keyboard.press('Escape');
      await page.waitForTimeout(300);
      await clearField();
      return { field: fieldName, error: 'not_matched',
        available: candidates.map(i => i.name.replace(/\s*\([^)]*\)\s*$/, '')) };
    }


    await page.keyboard.press('Escape');
    await page.waitForTimeout(300);
    await clearField();
    return { field: fieldName, error: 'not_found',
      message: 'No existing values match "' + text + '"' };
  }


  if (await checkNotInListCloud()) {
    await page.keyboard.press('Escape');
    await page.waitForTimeout(300);
    await clearField();
    return { field: fieldName, error: 'not_found',
      message: 'Value "' + text + '" not found (not in list)' };
  }


  await page.keyboard.press('Tab');
  await waitForStable();
  await dismissPendingErrors();


  if (await checkNotInListCloud()) {
    await page.keyboard.press('Escape');
    await page.waitForTimeout(300);
    await clearField();
    return { field: fieldName, error: 'not_found',
      message: 'Value "' + text + '" not found (not in list)' };
  }


  const newForm = await detectNewForm();
  if (newForm !== null) {
    await page.keyboard.press('Escape');
    await waitForStable();
    await clearField();
    return { field: fieldName, error: 'not_found',
      message: 'Value "' + text + '" not found' };
  }


  const popup = await page.evaluate(readSubmenuScript());
  if (Array.isArray(popup) && popup.length > 0) {
    const realItems = popup.filter(i => !i.name.startsWith('Создать'));
    await page.keyboard.press('Escape');
    await page.waitForTimeout(300);
    await clearField();
    if (realItems.length > 0) {
      return { field: fieldName, error: 'ambiguous',
        message: 'Multiple matches for "' + text + '"',
        available: realItems.map(i => i.name.replace(/\s*\([^)]*\)\s*$/, '')) };
    }
    return { field: fieldName, error: 'not_found',
      message: 'Value "' + text + '" not found' };
  }


  const finalVal = await page.evaluate(`document.querySelector('${escapedSel}')?.value || ''`);
  if (!finalVal) {

    try {
      await page.click(selector);
      await page.waitForTimeout(300);
    } catch {   }
    await page.keyboard.press('F4');
    await page.waitForTimeout(ACTION_WAIT);

    const selFormNum = await detectNewForm();
    if (selFormNum !== null) {
      const pickResult = await pickFromSelectionForm(selFormNum, fieldName, text, formNum);
      if (pickResult.ok) return pickResult;

    }

    return { field: fieldName, error: 'not_found',
      message: 'Value "' + text + '" not found (field is empty)' };
  }

  return { field: fieldName, ok: true, method: 'typeahead', value: finalVal };
}






const MULTI_BTN = {
  uncheckAll: 'СнятьФлажки',

  confirm:    'ОК',
  podbor:     'Подбор',
  choose:     'Выбрать',
  yes:        'Да',
};

const MULTI_SURFACE = {
  checkboxForm:    'checkbox-form',
  poolPodbor:      'pool-podbor',
  cloudDropdown:   'cloud-dropdown',
  catalogMultiRow: 'catalog-multirow',
};



async function selectValuesMulti(fieldName, values, { type } = {}) {
  ensureConnected();
  await dismissPendingErrors();
  const baseForm = await page.evaluate(detectFormScript());
  if (baseForm === null) throw new Error('selectValue(multi): no form found');


  let btn = await page.evaluate(findFieldButtonScript(baseForm, fieldName, 'DLB'));
  if (btn?.error === 'button_not_found') btn = await page.evaluate(findFieldButtonScript(baseForm, fieldName, 'CB'));
  if (btn?.error) {
    return returnFormState({ selected: { field: fieldName, values: [],
      error: 'field_not_found', notSelected: values.map(v => ({ value: String(v), reason: 'field_not_found' })) } });
  }
  if (btn.dcsCheckbox) {
    const cbSel = `[id="${btn.dcsCheckbox.inputId}"]`;
    const isChecked = await page.$eval(cbSel, el =>
      el.classList.contains('checked') || el.classList.contains('checkboxOn') || el.classList.contains('select')).catch(() => false);
    if (!isChecked) { await page.click(cbSel).catch(() => {}); await waitForStable(); }
  }






  await clickElement(fieldName).catch(() => {});
  let formNum = await helperDetectNewForm(baseForm);
  if (formNum === null) {
    await page.keyboard.press('F4');
    await page.waitForTimeout(ACTION_WAIT);
    await waitForStable(baseForm);
    formNum = await helperDetectNewForm(baseForm);
  }
  const isCloudDD = (formNum === null) && await cloudDDVisible();
  if (formNum === null && !isCloudDD) {
    return returnFormState({ selected: { field: fieldName, values: [],
      error: 'surface_unrecognized', notSelected: values.map(v => ({ value: String(v), reason: 'open_failed' })) } });
  }
  return dispatchMultiSurface(fieldName, values, { formNum, isCloudDD, baseForm });
}

const cloudDDVisible = () => page.evaluate(`!![...document.querySelectorAll('.cloudDD')].find(p => p.offsetWidth > 0 && p.offsetHeight > 0)`);



async function detectMultiSurface(formNum) {
  if (formNum === null) return null;
  const fs = await getFormState();
  const buttons = fs.buttons || [];
  const hasButton = (label) => buttons.some(b => (b.name || '').includes(label) || (b.tooltip || '').includes(label));
  if (hasButton(MULTI_BTN.podbor)) return MULTI_SURFACE.poolPodbor;
  if (hasButton(MULTI_BTN.choose) && !hasButton(MULTI_BTN.confirm)) return MULTI_SURFACE.catalogMultiRow;
  if (hasButton(MULTI_BTN.uncheckAll) || hasButton(MULTI_BTN.confirm)) return MULTI_SURFACE.checkboxForm;
  return null;
}



async function isValueListSurface(formNum) {
  if (formNum === null) return false;
  const fs = await getFormState();
  const buttons = fs.buttons || [];
  const hasButton = (label) => buttons.some(b => (b.name || '').includes(label) || (b.tooltip || '').includes(label));
  return hasButton(MULTI_BTN.podbor) || hasButton(MULTI_BTN.uncheckAll);
}



async function dispatchMultiSurface(fieldName, values, { formNum, isCloudDD, baseForm }) {
  const valStr = (el) => typeof el === 'string' ? el : String(Object.values(el)[0]);
  const targets = values.map(v => ({ raw: v, str: valStr(v) }));
  const selected = [], notSelected = [];
  const eqYo = (a, b) => normYo(String(a).toLowerCase()) === normYo(String(b).toLowerCase());
  const incYo = (hay, needle) => normYo(String(hay).toLowerCase()).includes(normYo(String(needle).toLowerCase()));

  const surface = isCloudDD ? MULTI_SURFACE.cloudDropdown : await detectMultiSurface(formNum);
  if (!surface) {
    return returnFormState({ selected: { field: fieldName, values: [],
      error: 'surface_unrecognized', notSelected: targets.map(t => ({ value: t.str, reason: 'open_failed' })) } });
  }


  const ok = (v) => selected.push(v);
  const fail = (v, reason) => notSelected.push({ value: v, reason });


  async function toggleByText(text, want) {
    let done = false;
    try {
      const r = await fillTableRow({ '(checkbox)': want ? 'true' : 'false' }, { row: { 'Колонка1': text } });
      done = !!r.filled?.[0]?.ok;
    } catch { done = false; }
    if (!done) {

      try { await filterList(text); } catch {}
      try {
        const r = await fillTableRow({ '(checkbox)': want ? 'true' : 'false' }, { row: { 'Колонка1': text } });
        done = !!r.filled?.[0]?.ok;
      } catch { done = false; }
      try { await unfilterList(); } catch {}
    }
    return done;
  }



  async function selectInCheckboxForm() {
    const t = await readTable({ maxRows: 200 });
    const listFullyVisible = !(t.hasMore && t.hasMore.below);
    if (listFullyVisible) {
      const checkedNow = new Set((t.rows || []).filter(r => r['(checkbox)'] === 'true').map(r => r['Колонка1']));
      const targetSet = new Set(targets.map(x => x.str));
      for (const v of checkedNow) if (!targetSet.has(v)) await toggleByText(v, false);
      for (const tg of targets) {
        if (checkedNow.has(tg.str)) { ok(tg.str); continue; }
        (await toggleByText(tg.str, true)) ? ok(tg.str) : fail(tg.str, 'not_in_list');
      }
    } else {

      await clickElement(MULTI_BTN.uncheckAll).catch(() => {});
      for (const tg of targets) (await toggleByText(tg.str, true)) ? ok(tg.str) : fail(tg.str, 'not_in_list');
    }
    await clickElement(MULTI_BTN.confirm);
  }




  async function selectViaPool() {
    await clearPool();
    const poolHasCheckbox = (t) => (t.columns || []).includes('(checkbox)');
    const isSelectedInPool = (t, v) => {
      const row = (t.rows || []).find(r => eqYo(r['Колонка1'], v));
      return !!row && (!poolHasCheckbox(t) || row['(checkbox)'] !== 'false');
    };
    let pool = await readTable({ maxRows: 200 });
    const needPodbor = [];
    for (const tg of targets) {
      const existing = (pool.rows || []).find(r => eqYo(r['Колонка1'], tg.str));
      if (existing) {
        if (poolHasCheckbox(pool) && existing['(checkbox)'] !== 'true') {
          (await toggleByText(tg.str, true)) ? ok(tg.str) : fail(tg.str, 'pool_mark_failed');
        } else ok(tg.str);
      } else needPodbor.push(tg);
    }

    if (needPodbor.length) {
      await clickElement(MULTI_BTN.podbor);
      await waitForStable(formNum);
      if (await helperDetectNewForm(formNum) !== null) {
        for (const tg of needPodbor) {
          try { await filterList(tg.str); } catch {}
          try { await clickElement(tg.str, { dblclick: true }); } catch {}
        }
        await closeForm({ save: false });
        pool = await readTable({ maxRows: 200 });
        for (const tg of needPodbor) isSelectedInPool(pool, tg.str) ? ok(tg.str) : fail(tg.str, 'not_found_in_catalog');
      } else {
        needPodbor.forEach(tg => fail(tg.str, 'podbor_not_opened'));
      }
    }
    await clickElement(MULTI_BTN.confirm);
  }


  async function clearPool() {
    let t = await readTable({ maxRows: 200 });
    if (!(t.rows || []).length) return;

    if ((t.columns || []).includes('(checkbox)')) {
      await clickElement(MULTI_BTN.uncheckAll).catch(() => {});
      return;
    }



    const colKey = t.columns?.[0] || 'Колонка1';
    try { await clickElement({ row: 0, column: colKey }); } catch {}
    await page.keyboard.press('Control+a');
    await page.waitForTimeout(150);
    await page.keyboard.press('Delete');
    await waitForStable(formNum);
    for (let guard = 0; guard < 100; guard++) {
      t = await readTable({ maxRows: 200 });
      if (!(t.rows || []).length) return;
      try { await clickElement({ row: 0, column: colKey }); } catch {}
      await page.keyboard.press('Delete');
      await waitForStable(formNum);
    }
  }



  async function selectInCloudDropdown() {
    const readItems = () => page.evaluate(readCloudDDScript());
    let items = await readItems();
    if (!Array.isArray(items)) { targets.forEach(t => fail(t.str, 'dropdown_unreadable')); return; }
    for (const it of items.filter(i => i.checked)) { await page.mouse.click(it.x, it.y); await page.waitForTimeout(150); }
    for (const tg of targets) {
      items = await readItems();
      const it = items.find(i => eqYo(i.text, tg.str)) || items.find(i => incYo(i.text, tg.str));
      if (!it) { fail(tg.str, 'not_in_list'); continue; }
      if (!it.checked) { await page.mouse.click(it.x, it.y); await page.waitForTimeout(200); }
      const after = (await readItems()).find(i => eqYo(i.text, tg.str));
      after?.checked ? ok(tg.str) : fail(tg.str, 'not_toggled');
    }
    await clickOutsideCloudDropdown();
  }

  async function clickOutsideCloudDropdown() {
    const rect = await page.evaluate(`(() => { const p = [...document.querySelectorAll('.cloudDD')].find(e => e.offsetWidth > 0); if (!p) return null; const r = p.getBoundingClientRect(); return { x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.width), h: Math.round(r.height), vw: window.innerWidth }; })()`);
    if (!rect) return;
    const outX = (rect.x + rect.w + 80 <= rect.vw) ? rect.x + rect.w + 80 : Math.max(10, rect.x - 40);
    await page.mouse.click(outX, rect.y + Math.round(rect.h / 2));
    await page.waitForTimeout(300);
  }


  async function selectInCatalogMultiRow() {
    for (let i = 0; i < targets.length; i++) {
      const tg = targets[i];
      try {
        await clickElement(tg.str, i === 0 ? {} : { modifier: 'ctrl' });
        ok(tg.str);
      } catch { fail(tg.str, 'row_not_found'); }
    }
    await clickElement(MULTI_BTN.choose);
    await waitForStable(baseForm);
    const fs = await getFormState();
    if (fs.confirmation) await clickElement(MULTI_BTN.yes).catch(() => {});
  }

  try {
    if (surface === MULTI_SURFACE.checkboxForm) await selectInCheckboxForm();
    else if (surface === MULTI_SURFACE.poolPodbor) await selectViaPool();
    else if (surface === MULTI_SURFACE.cloudDropdown) await selectInCloudDropdown();
    else if (surface === MULTI_SURFACE.catalogMultiRow) await selectInCatalogMultiRow();
  } catch (e) {

    const st = await getFormState();
    st.selected = { field: fieldName, values: selected, error: e.message,
      notSelected: [...notSelected, ...targets.filter(t => !selected.includes(t.str) && !notSelected.some(n => n.value === t.str)).map(t => ({ value: t.str, reason: 'aborted: ' + e.message }))] };
    const err = await checkForErrors();
    if (err) st.errors = err;
    return st;
  }

  await waitForStable(baseForm);
  const selres = { field: fieldName, values: selected };
  if (notSelected.length) selres.notSelected = notSelected;
  return returnFormState({ selected: selres });
}

export async function selectValue(fieldName, searchText, { type } = {}) {


  if (Array.isArray(searchText)) return selectValuesMulti(fieldName, searchText, arguments[2] || {});
  ensureConnected();
  await dismissPendingErrors();
  const formNum = await page.evaluate(detectFormScript());
  if (formNum === null) throw new Error(`selectValue: no form found`);




  const detectNewForm = () => helperDetectNewForm(formNum);


  let btn = await page.evaluate(findFieldButtonScript(formNum, fieldName, 'DLB'));
  if (btn?.error === 'button_not_found') {
    btn = await page.evaluate(findFieldButtonScript(formNum, fieldName, 'CB'));
  }
  if (btn?.error) return btn;


  if (btn?.disabled) throw new Error(`selectValue: field "${btn.fieldName || fieldName}" is disabled`);
  if (highlightMode) try { await highlight(fieldName); await page.waitForTimeout(500); await unhighlight(); } catch {}
  try {


  if (!searchText && searchText !== 0) {
    const inputId = await findFieldInputId(formNum, btn.fieldName);
    if (inputId) {
      await page.click(`[id="${inputId}"]`);
      await page.waitForTimeout(200);
      await page.keyboard.press('Shift+F4');
      await page.waitForTimeout(300);
      await page.keyboard.press('Tab');
      await waitForStable();
    }
    if (highlightMode) try { await unhighlight(); } catch {}
    return returnFormState({ selected: { field: fieldName, search: null, method: 'clear' } });
  }




  if (type) {

    const inputId = await findFieldInputId(formNum, btn.fieldName);
    if (!inputId) throw new Error(`selectValue: field "${btn.fieldName}" input not found`);


    await page.click(`[id="${inputId}"]`);
    await page.waitForTimeout(300);
    await page.keyboard.press('Shift+F4');
    await page.waitForTimeout(500);


    await page.click(`[id="${inputId}"]`);
    await page.waitForTimeout(300);
    await page.keyboard.press('F4');
    await page.waitForTimeout(ACTION_WAIT);
    await waitForStable(formNum);

    const newFormNum = await detectNewForm();
    if (newFormNum === null) {
      throw new Error(`selectValue: F4 for composite field "${btn.fieldName}" did not open type selection dialog`);
    }

    if (await isTypeDialog(newFormNum)) {

      await pickFromTypeDialog(newFormNum, type);
      await waitForStable(newFormNum);


      const selFormNum = await detectSelectionForm();
      if (selFormNum === null) {
        throw new Error(`selectValue: after selecting type "${type}", no selection form opened for "${btn.fieldName}"`);
      }

      const pickResult = await pickFromSelectionForm(selFormNum, btn.fieldName, searchText || '', formNum);
      const state = await getFormState();
      state.selected = { field: btn.fieldName, search: searchText || null, type, method: 'form' };
      if (pickResult.error) state.selected.error = pickResult.error;
      if (pickResult.message) state.selected.message = pickResult.message;
      const err = await checkForErrors();
      if (err) state.errors = err;
      return state;
    } else {

      const pickResult = await pickFromSelectionForm(newFormNum, btn.fieldName, searchText || '', formNum);
      const state = await getFormState();
      state.selected = { field: btn.fieldName, search: searchText || null, method: 'form' };
      if (pickResult.error) state.selected.error = pickResult.error;
      if (pickResult.message) state.selected.message = pickResult.message;
      const err = await checkForErrors();
      if (err) state.errors = err;
      return state;
    }
  }



  if (btn.dcsCheckbox) {
    const cbSel = `[id="${btn.dcsCheckbox.inputId}"]`;
    const isChecked = await page.$eval(cbSel, el =>
      el.classList.contains('checked') || el.classList.contains('checkboxOn') || el.classList.contains('select'));
    if (!isChecked) { await page.click(cbSel); await waitForStable(); }
  }


  async function detectSelectionForm() {
    return helperDetectNewForm(formNum, { strict: true });
  }




  async function openFormAndPick() {
    await waitForStable(formNum);
    const selFormNum = await detectSelectionForm();
    if (selFormNum !== null) {

      if (await isValueListSurface(selFormNum)) {
        return dispatchMultiSurface(btn.fieldName, [searchText], { formNum: selFormNum, baseForm: formNum });
      }
      const pickResult = await pickFromSelectionForm(selFormNum, btn.fieldName, searchText || '', formNum);
      const selected = { field: btn.fieldName, search: searchText || null, method: 'form' };
      if (pickResult.error) selected.error = pickResult.error;
      if (pickResult.message) selected.message = pickResult.message;
      return returnFormState({ selected });
    }
    return null;
  }


  const clickEddItem = clickEddItemViaDispatch;
  const clickShowAll = clickShowAllInEdd;


  const dlbSel = `[id="${btn.buttonId}"]`;
  await safeClick(dlbSel, { timeout: 5000 });
  await page.waitForTimeout(ACTION_WAIT);


  const popupItems = await page.evaluate(readSubmenuScript());
  if (Array.isArray(popupItems) && popupItems.length > 0) {
    const regularItems = popupItems.filter(i => i.kind !== 'showAll');
    const showAllItem = popupItems.find(i => i.kind === 'showAll');

    if (searchText && typeof searchText !== 'string') {



      await page.keyboard.press('Escape');
      await page.waitForTimeout(300);
      const inputId = await findFieldInputId(formNum, btn.fieldName);
      if (inputId) { await page.click(`[id="${inputId}"]`); await page.waitForTimeout(300); }
      await page.keyboard.press('F4');
      await page.waitForTimeout(ACTION_WAIT);
      const formResult = await openFormAndPick();
      if (formResult) return formResult;
      throw new Error(`selectValue: object search ${JSON.stringify(searchText)} for "${btn.fieldName}" did not open a selection form`);
    }

    if (searchText) {
      const target = normYo(searchText.toLowerCase());

      let match = regularItems.find(i => normYo(i.name.toLowerCase()) === target);
      if (!match) match = regularItems.find(i => normYo(i.name.toLowerCase()).includes(target));
      if (!match) match = regularItems.find(i => {
        const name = normYo(i.name.replace(/\s*\([^)]*\)\s*$/, '').toLowerCase());
        return name === target || name.includes(target) || target.includes(name);
      });

      if (match) {

        await clickEddItem(match.name);
        await waitForStable();
        return returnFormState({ selected: { field: btn.fieldName, search: searchText, method: 'dropdown' } });
      }


      if (showAllItem) {
        await clickShowAll();
        const formResult = await openFormAndPick();
        if (formResult) return formResult;
      }


      await page.keyboard.press('Escape');
      await page.waitForTimeout(500);


      const inputId = await findFieldInputId(formNum, btn.fieldName);
      if (inputId) {
        await page.click(`[id="${inputId}"]`);
        await page.waitForTimeout(300);
      }
      await page.keyboard.press('F4');
      await page.waitForTimeout(ACTION_WAIT);

      const formResult = await openFormAndPick();
      if (formResult) return formResult;


      throw new Error(`selectValue: "${searchText}" not found for field "${btn.fieldName}". Available: ${regularItems.map(i => i.name).join(', ') || 'none'}`);
    }


    if (regularItems.length > 0) {
      await clickEddItem(regularItems[0].name);
      await waitForStable();
      return returnFormState({ selected: { field: btn.fieldName, search: null, picked: regularItems[0].name, method: 'dropdown' } });
    }
  }


  const selFormNum = await detectNewForm();
  if (selFormNum !== null) {



    if (await isValueListSurface(selFormNum)) {
      return dispatchMultiSurface(btn.fieldName, [searchText], { formNum: selFormNum, baseForm: formNum });
    }

    if (await isTypeDialog(selFormNum)) {
      await page.keyboard.press('Escape');
      await waitForStable();
      throw new Error(`selectValue: field "${btn.fieldName}" opened a type selection dialog — this is a composite-type field. Specify the type: selectValue('${btn.fieldName}', '${searchText || ''}', { type: 'ИмяТипа' })`);
    }
    const pickResult = await pickFromSelectionForm(selFormNum, btn.fieldName, searchText || '', formNum);
    const selected = { field: btn.fieldName, search: searchText || null, method: 'form' };
    if (pickResult.error) selected.error = pickResult.error;
    if (pickResult.message) selected.message = pickResult.message;
    return returnFormState({ selected });
  }


  await page.keyboard.press('Escape');
  await page.waitForTimeout(300);

  const inputId = await findFieldInputId(formNum, btn.fieldName);
  if (inputId) {
    await page.click(`[id="${inputId}"]`);
    await page.waitForTimeout(300);
  }
  await page.keyboard.press('F4');
  await page.waitForTimeout(ACTION_WAIT);

  const formResult = await openFormAndPick();
  if (formResult) return formResult;

  throw new Error(`selectValue: DLB click for "${btn.fieldName}" did not open a popup or selection form`);

  } finally { if (highlightMode) try { await unhighlight(); } catch {} }
}
