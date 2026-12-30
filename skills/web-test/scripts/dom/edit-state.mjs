export function isInputFocusedScript({ allowTextarea = false } = {}) {
  const cond = allowTextarea
    ? `f.tagName === 'INPUT' || f.tagName === 'TEXTAREA'`
    : `f.tagName === 'INPUT'`;
  return `(() => {
    const f = document.activeElement;
    return !!(f && (${cond}));
  })()`;
}



export function isInputFocusedInGridScript(gridSelector) {
  const sel = gridSelector ? JSON.stringify(gridSelector) : 'null';
  return `(() => {
    const f = document.activeElement;
    if (!f || (f.tagName !== 'INPUT' && f.tagName !== 'TEXTAREA')) return false;
    const sel = ${sel};
    if (sel) {
      const grid = document.querySelector(sel);
      return !!(grid && grid.contains(f));
    }
    let n = f;
    while (n) {
      if (n.classList?.contains('grid')) return true;
      n = n.parentElement;
    }
    return false;
  })()`;
}



export function findOpenPopupScript() {
  return `(() => {
    const calc = document.querySelector('.calculate');
    if (calc && calc.offsetWidth > 0) return 'calculator';
    const cal = document.querySelector('.frameCalendar');
    if (cal && cal.offsetWidth > 0) return 'calendar';
    return null;
  })()`;
}
