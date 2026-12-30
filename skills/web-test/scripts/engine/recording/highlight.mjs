import {
  page, highlightMode, ensureConnected, normYo,
  setHighlightMode,
} from '../core/state.mjs';
import {
  readSubmenuScript, detectFormScript, resolveGridScript,
  findClickTargetScript, resolveFieldsScript,
} from '../../dom.mjs';



export async function highlight(text, opts = {}) {
  ensureConnected();
  const { color = '#e74c3c', padding = 4, table } = opts;


  await unhighlight();

  let elId = null;



  const popupItems = await page.evaluate(readSubmenuScript());
  if (Array.isArray(popupItems) && popupItems.length > 0) {
    const target = normYo(text.toLowerCase());
    let found = popupItems.find(i => normYo(i.name.toLowerCase()) === target);
    if (!found) found = popupItems.find(i => normYo(i.name.toLowerCase()).startsWith(target));
    if (!found) found = popupItems.find(i => normYo(i.name.toLowerCase()).includes(target));
    if (found) {


      await page.evaluate(({ x, y, color, padding }) => {
        const el = document.elementFromPoint(x, y);
        if (!el) return;
        const block = el.closest('.submenuBlock') || el.closest('a.press') || el;
        const r = block.getBoundingClientRect();
        let div = document.getElementById('__web_test_highlight');
        if (!div) {
          div = document.createElement('div');
          div.id = '__web_test_highlight';
          document.body.appendChild(div);
        }
        div.style.cssText = [
          'position:fixed', 'pointer-events:none', 'z-index:999998',
          `top:${r.y - padding}px`, `left:${r.x - padding}px`,
          `width:${r.width + padding * 2}px`, `height:${r.height + padding * 2}px`,
          `outline:3px solid ${color}`, 'border-radius:4px',
          `box-shadow:0 0 16px ${color}80`,
        ].join(';');
      }, { x: found.x, y: found.y, color, padding });
      return;
    }
  }





  if (!elId) {
    elId = await page.evaluate(`(() => {
      const norm = s => (s?.trim().replace(/\\u00a0/g, ' ') || '').replace(/ё/gi, 'е');
      const target = ${JSON.stringify(normYo(text.toLowerCase()))};
      const cmds = [...document.querySelectorAll('[id^="cmd_"][id$="_txt"]')].filter(e => e.offsetWidth > 0);
      if (cmds.length === 0) return null;
      let el = cmds.find(e => norm(e.innerText).toLowerCase() === target);
      if (!el) el = cmds.find(e => norm(e.innerText).toLowerCase().startsWith(target));
      if (!el) el = cmds.find(e => norm(e.innerText).toLowerCase().includes(target));
      return el ? el.id : null;
    })()`);
  }




  if (!elId) {
    const groupDone = await page.evaluate(({ target, color, padding }) => {
      const container = document.querySelector('#funcPanel_container');
      if (!container) return false;
      const norm = s => (s?.trim().replace(/\u00a0/g, ' ') || '').replace(/ё/gi, 'е').toLowerCase();
      const headers = [...container.querySelectorAll('.eAccentColor')].filter(e => e.offsetWidth > 0);
      if (!headers.length) return false;

      let headerEl = headers.find(h => norm(h.textContent) === target);
      if (!headerEl) headerEl = headers.find(h => norm(h.textContent).startsWith(target));
      if (!headerEl) headerEl = headers.find(h => norm(h.textContent).includes(target));
      if (!headerEl) return false;


      const parent = headerEl.parentElement;
      const children = [...parent.children];
      const startIdx = children.indexOf(headerEl);
      const groupEls = [headerEl];
      for (let i = startIdx + 1; i < children.length; i++) {
        const el = children[i];
        if (el.classList.contains('eAccentColor')) break;
        if (!el.id && !el.classList.contains('functionItem') && el.getBoundingClientRect().width < 10) break;
        groupEls.push(el);
      }


      let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
      for (const el of groupEls) {
        const r = el.getBoundingClientRect();
        if (r.width === 0 && r.height === 0) continue;
        minX = Math.min(minX, r.left);  minY = Math.min(minY, r.top);
        maxX = Math.max(maxX, r.right); maxY = Math.max(maxY, r.bottom);
      }
      if (minX === Infinity) return false;

      let div = document.getElementById('__web_test_highlight');
      if (!div) { div = document.createElement('div'); div.id = '__web_test_highlight'; document.body.appendChild(div); }
      div.style.cssText = [
        'position:fixed', 'pointer-events:none', 'z-index:999998',
        `top:${minY - padding}px`, `left:${minX - padding}px`,
        `width:${maxX - minX + padding * 2}px`, `height:${maxY - minY + padding * 2}px`,
        `outline:3px solid ${color}`, 'border-radius:4px',
        `box-shadow:0 0 16px ${color}80`,
      ].join(';');
      return true;
    }, { target: normYo(text.toLowerCase()), color, padding });
    if (groupDone) return;
  }





  if (!elId) {
    const formNum = await page.evaluate(detectFormScript());
    if (formNum !== null) {
      elId = await page.evaluate(`(() => {
        const norm = s => (s?.trim().replace(/\\u00a0/g, ' ') || '').replace(/ё/gi, 'е');
        const target = ${JSON.stringify(normYo(text.toLowerCase()))};
        const p = 'form' + ${formNum} + '_';
        // Group containers: _container or _div, but skip logicGroupContainer (invisible groups)
        const groups = [...document.querySelectorAll('[id^="' + p + '"][id$="_container"], [id^="' + p + '"][id$="_div"]')]
          .filter(el => el.offsetWidth > 0 && el.offsetHeight > 0 && !el.classList.contains('logicGroupContainer'));
        const items = groups.map(el => {
          const idName = el.id.replace(p, '').replace(/_(container|div)$/, '');
          const titleEl = document.getElementById(p + idName + '#title_text')
            || document.getElementById(p + idName + '_title_text');
          const label = norm(titleEl?.innerText || '').toLowerCase();
          const name = norm(idName).toLowerCase();
          const big = el.offsetWidth >= 100 && el.offsetHeight >= 50;
          return { id: el.id, name, label, big };
        });
        let found = items.find(i => i.label === target);
        if (!found) found = items.find(i => i.name === target);
        // Fuzzy match: only large groups (min 100x50) to avoid matching command bars
        if (!found) found = items.filter(i => i.big).find(i => i.label.startsWith(target) || i.name.startsWith(target));
        if (!found && target.length >= 4) found = items.filter(i => i.big).find(i => i.label.includes(target) || i.name.includes(target));
        return found ? found.id : null;
      })()`);
    }
  }


  if (!elId) {
    const formNum = await page.evaluate(detectFormScript());
    if (formNum !== null) {

      let gridSelector;
      if (table) {
        const resolved = await page.evaluate(resolveGridScript(formNum, table));
        if (!resolved.error) gridSelector = resolved.gridSelector;
      }
      const target = await page.evaluate(findClickTargetScript(formNum, text, table ? { tableName: table, gridSelector } : undefined));
      if (target && !target.error) {
        if (target.id) {
          elId = target.id;
        } else if (target.x && target.y) {

          elId = await page.evaluate(`(() => {
            const p = ${JSON.stringify(`form${formNum}_`)};
            const grid = document.querySelector('[id^="' + p + '"].grid');
            if (!grid) return null;
            const body = grid.querySelector('.gridBody');
            if (!body) return null;
            const norm = s => (s?.trim().replace(/\\u00a0/g, ' ') || '').replace(/ё/gi, 'е');
            const target = ${JSON.stringify(normYo(text.toLowerCase()))};
            for (const line of body.querySelectorAll('.gridLine')) {
              const cells = [...line.querySelectorAll('.gridBoxText')].filter(b => b.offsetWidth > 0);
              const rowText = cells.map(b => b.innerText?.trim() || '').join(' ').toLowerCase().replace(/ё/gi, 'е');
              if (rowText.includes(target)) {
                if (!line.id) line.id = '__wt_hl_tmp';
                return line.id;
              }
            }
            return null;
          })()`);
        }
      }


      if (!elId) {
        const dummyFields = { [text]: '' };
        const resolved = await page.evaluate(resolveFieldsScript(formNum, dummyFields));
        if (resolved?.length > 0 && !resolved[0].error && resolved[0].inputId) {
          elId = resolved[0].inputId;
        }
      }
    }
  }


  if (!elId) {
    elId = await page.evaluate(`(() => {
      const norm = s => (s?.trim().replace(/\\u00a0/g, ' ') || '').replace(/ё/gi, 'е');
      const target = ${JSON.stringify(normYo(text.toLowerCase()))};
      const secs = [...document.querySelectorAll('[id^="themesCell_theme_"]')];
      let el = secs.find(e => norm(e.innerText).toLowerCase() === target);
      if (!el) el = secs.find(e => norm(e.innerText).toLowerCase().startsWith(target));
      if (!el) el = secs.find(e => norm(e.innerText).toLowerCase().includes(target));
      return el ? el.id : null;
    })()`);
  }

  if (!elId) {

    const available = await page.evaluate(`(() => {
      const norm = s => (s?.trim().replace(/\\u00a0/g, ' ') || '').replace(/ё/gi, 'е');
      const result = {};
      // Commands
      const cmds = [...document.querySelectorAll('[id^="cmd_"][id$="_txt"]')].filter(e => e.offsetWidth > 0).map(e => norm(e.innerText));
      if (cmds.length) result.commands = cmds;
      // Command group headers
      const fp = document.querySelector('#funcPanel_container');
      if (fp) {
        const gh = [...fp.querySelectorAll('.eAccentColor')].filter(e => e.offsetWidth > 0).map(e => norm(e.textContent));
        if (gh.length) result.commandGroups = gh;
      }
      // Sections
      const secs = [...document.querySelectorAll('[id^="themesCell_theme_"]')].map(e => norm(e.innerText)).filter(Boolean);
      if (secs.length) result.sections = secs;
      // Form elements
      ${(() => {

        return `
        const forms = {};
        document.querySelectorAll('[id^="form"]').forEach(el => {
          const m = el.id.match(/^form(\\d+)_/);
          if (m) forms[m[1]] = (forms[m[1]] || 0) + 1;
        });
        let formNum = null, maxCount = 0;
        for (const [n, c] of Object.entries(forms)) {
          if (parseInt(n) > 0 && c > maxCount) { maxCount = c; formNum = n; }
        }
        if (formNum !== null) {
          const p = 'form' + formNum + '_';
          // Groups (_container or _div, skip logicGroupContainer, min 100x50)
          const groups = [...document.querySelectorAll('[id^="' + p + '"][id$="_container"], [id^="' + p + '"][id$="_div"]')]
            .filter(el => el.offsetWidth >= 100 && el.offsetHeight >= 50 && !el.classList.contains('logicGroupContainer'))
            .map(el => {
              const idName = el.id.replace(p, '').replace(/_(container|div)$/, '');
              const titleEl = document.getElementById(p + idName + '#title_text') || document.getElementById(p + idName + '_title_text');
              return norm(titleEl?.innerText || '') || idName;
            }).filter(Boolean);
          if (groups.length) result.groups = groups;
          // Buttons/links
          const btns = [...document.querySelectorAll('[id^="' + p + '"].btnText, [id^="' + p + '"] .btnText, [id^="' + p + '"].hplnk')]
            .filter(el => el.offsetWidth > 0).map(el => norm(el.innerText)).filter(Boolean);
          if (btns.length) result.buttons = [...new Set(btns)];
        }`;
      })()}
      return result;
    })()`);
    const parts = [];
    for (const [cat, items] of Object.entries(available)) {
      parts.push(`  ${cat}: ${items.join(', ')}`);
    }
    const hint = parts.length ? `\nAvailable:\n${parts.join('\n')}` : '';
    throw new Error(`highlight: "${text}" not found${hint}`);
  }


  await page.evaluate(({ elId, color, padding }) => {
    const target = document.getElementById(elId);
    if (!target) return;
    let div = document.getElementById('__web_test_highlight');
    if (!div) {
      div = document.createElement('div');
      div.id = '__web_test_highlight';
      document.body.appendChild(div);
    }
    function sync() {
      const r = target.getBoundingClientRect();
      div.style.cssText = [
        'position:fixed', 'pointer-events:none', 'z-index:999998',
        `top:${r.y - padding}px`, `left:${r.x - padding}px`,
        `width:${r.width + padding * 2}px`, `height:${r.height + padding * 2}px`,
        `outline:3px solid ${color}`, 'border-radius:4px',
        `box-shadow:0 0 16px ${color}80`,
      ].join(';');
    }
    sync();

    function tick() {
      if (!document.getElementById('__web_test_highlight')) return;
      sync();
      requestAnimationFrame(tick);
    }
    requestAnimationFrame(tick);
  }, { elId, color, padding });
}


export async function unhighlight() {
  ensureConnected();
  await page.evaluate(() => {
    const el = document.getElementById('__web_test_highlight');
    if (el) el.remove();

    const tmp = document.getElementById('__wt_hl_tmp');
    if (tmp) tmp.removeAttribute('id');
  });
}



export function setHighlight(on) {
  setHighlightMode(!!on);
}


export function isHighlightMode() {
  return highlightMode;
}
